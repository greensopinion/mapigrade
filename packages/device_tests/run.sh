#!/usr/bin/env bash
# Runs the device tests on a connected device, or on cloud devices. The design
# is in the add-device-tests change (D420, D424).
#
# The exit status is 0 when every device passed; 1 when a device failed or
# timed out; 2 when no device failed, but one has no result; and 64 when the
# arguments are wrong or select no device.
set -uo pipefail
caller_dir=$PWD
cd "$(dirname "$0")" || exit

package=com.greensopinion.mapigrade_device_tests
test_file=integration_test/device_test.dart
app_apk=build/app/outputs/apk/release/app-release.apk
test_apk=build/app/outputs/apk/androidTest/release/app-release-androidTest.apk
output=build/device-tests
test_limit=${TEST_LIMIT:-180}   # seconds, from the start of the tests
start_limit=900                 # seconds, for flutter drive to build and start the app

usage() {
  cat >&2 <<'USAGE'
Usage:
  run.sh local [-d <device id>] [--repeat <n>]
      Runs the device tests on a connected Android device, iPhone or iPad, or
      on an emulator or simulator. Without -d, on the only one.

  run.sh cloud (-d <cloud device id> | -f <file>) [--check-on <device id>]
      Runs the device tests on a connected Android device, the one that
      --check-on names or the only one. If they pass, runs the same build on
      one cloud device, or on those that the file lists, one per line. Cloud
      runs cost money.
USAGE
  exit 64
}

# Prints one line per connected device that can run the tests: ID, kind
# (android, ios or ios-simulator) and name, separated by tabs.
connected_devices() {
  flutter devices --machine --device-timeout 10 2> /dev/null | python3 -I -c '
import json, sys
text = sys.stdin.read()
for d in json.loads(text[text.index("["):]):
    platform = d["targetPlatform"]
    if platform.startswith("android"):
        kind = "android"
    elif platform == "ios":
        kind = "ios-simulator" if d["emulator"] else "ios"
    else:
        continue
    print(d["id"], kind, d["name"], sep="\t")
'
}

# Sets device and kind to the connected device with the ID $1, or the only one
# if $1 is empty. With $2, considers only devices of that kind.
select_device() {
  local all matching
  all=$(connected_devices)
  matching=$all
  if [[ -n ${2:-} ]]; then matching=$(awk -F '\t' -v k="$2" '$2 == k' <<< "$matching"); fi
  if [[ -n $1 ]]; then matching=$(awk -F '\t' -v d="$1" '$1 == d' <<< "$matching"); fi
  if [[ -z $matching || $(wc -l <<< "$matching") -ne 1 ]]; then
    if [[ -n $1 ]]; then
      echo "No connected ${2:-}${2:+ }device has the ID $1. Connected devices:" >&2
    else
      echo "Name one connected ${2:-}${2:+ }device. Connected devices:" >&2
    fi
    sed 's/^/  /' <<< "${all:-none}" >&2
    exit 64
  fi
  IFS=$'\t' read -r device kind _ <<< "$matching"
}

# Stops process $1 and its descendants.
kill_tree() {
  local child
  for child in $(pgrep -P "$1"); do kill_tree "$child"; done
  kill "$1" 2> /dev/null
}

# Waits for process $1, whose output is the file $2. Returns 124 after
# stopping it when the tests take longer than test_limit. The tests start when
# $2 has a line that matches $3; an empty $3 means that they have started.
wait_for_tests() {
  local started=0 waited=0
  while kill -0 "$1" 2> /dev/null; do
    if ((started == 0)) && { [[ -z $3 ]] || grep -q "$3" "$2"; }; then
      started=1
      waited=0
    fi
    if ((waited >= (started ? test_limit : start_limit))); then
      kill_tree "$1"
      wait "$1" 2> /dev/null
      return 124
    fi
    sleep 1
    waited=$((waited + 1))
  done
  wait "$1"
}

build_android() {
  # Writes the Gradle wrapper and local.properties.
  flutter build apk --release --config-only "--target=$test_file" > /dev/null || return 1
  (cd android && ./gradlew -q :app:assembleRelease :app:assembleReleaseAndroidTest \
    "-Ptarget=$PWD/../$test_file")
}

# Wakes the Android device $1, and fails if its lock screen still shows after 10
# seconds. Behind the lock screen, Flutter crashes when a test reads the map.
unlock_android() {
  local i window
  adb -s "$1" shell input keyevent KEYCODE_WAKEUP
  for ((i = 0; i < 10; i++)); do
    adb -s "$1" shell wm dismiss-keyguard
    window=$(adb -s "$1" shell dumpsys window)
    [[ $window == *isKeyguardShowing=true* ]] || return 0
    sleep 1
  done
  echo "$1 is locked. Unlock it and run the tests again" >&2
  return 1
}

# Runs the built APKs on the Android device $1 and saves the evidence in $2.
run_android() {
  local files=/sdcard/Android/data/$package/files status
  unlock_android "$1" || return 1
  adb -s "$1" install -r "$app_apk" > "$2/install.txt" 2>&1 \
    && adb -s "$1" install -r "$test_apk" >> "$2/install.txt" 2>&1 \
    || { cat "$2/install.txt" >&2; return 1; }
  adb -s "$1" shell "rm -f $files/*.png"
  adb -s "$1" logcat -c
  adb -s "$1" shell am instrument -w \
    "$package.test/androidx.test.runner.AndroidJUnitRunner" < /dev/null > "$2/output.txt" 2>&1 &
  wait_for_tests $! "$2/output.txt" ""
  status=$?
  adb -s "$1" shell am force-stop "$package"
  adb -s "$1" logcat -d > "$2/log.txt"
  adb -s "$1" pull "$files/." "$2" > /dev/null 2>&1
  grep -ohE 'GPU [^|]+ \| .*|Using the Impeller.*|DEVICE_TEST failed .*' "$2/log.txt"
  ((status == 124)) && return 124
  # am instrument exits with 0 when a test fails.
  grep -qE '^OK \([1-9]' "$2/output.txt"
}

# Runs the tests on the iOS device or simulator $1 and saves the evidence in
# $2. $3 is the build mode.
run_ios() {
  local status started='Connected to Flutter application'
  rm -rf "$output/images"
  flutter drive "--$3" -d "$1" --driver=test_driver/device_test.dart \
    "--target=$test_file" < /dev/null > "$2/output.txt" 2>&1 &
  wait_for_tests $! "$2/output.txt" "$started"
  status=$?
  if [[ -d $output/images ]]; then mv "$output"/images/*.png "$2"; fi
  # The log and the driver both print a failure.
  grep -ohE 'DEVICE_TEST failed .*' "$2/output.txt" | sort -u
  if ((status != 0)) && ! grep -q "$started" "$2/output.txt"; then
    echo "The tests didn't start:"
    tail -5 "$2/output.txt"
  fi
  return $status
}

# Runs the tests $1 times on the selected device.
run_local() {
  local run dir started status failed=0
  if [[ $kind == android ]]; then
    build_android || { echo "The build failed" >&2; return 1; }
  fi
  rm -rf "${output:?}/local/$device"
  for ((run = 1; run <= $1; run++)); do
    dir="$output/local/$device/$run"
    mkdir -p "$dir"
    started=$SECONDS
    case $kind in
      android) run_android "$device" "$dir" ;;
      ios) run_ios "$device" "$dir" profile ;;
      ios-simulator) run_ios "$device" "$dir" debug ;;
    esac
    status=$?
    case $status in
      0) echo "PASSED on $device, run $run of $1 ($((SECONDS - started)) s): $PWD/$dir" ;;
      124) echo "TIMED OUT on $device, run $run of $1: $PWD/$dir" ;;
      *) echo "FAILED on $device, run $run of $1: $PWD/$dir" ;;
    esac
    ((status == 0)) || { failed=1; break; }
  done
  return $failed
}

# The only function that calls Device Run to start the tests. Prints the
# session's ID for the devices $@.
submit_session() {
  local ids log
  ids=$(IFS=,; echo "$*")
  log=$(gcloud beta device-run sessions submit instrumentation \
    "--project=$project" "--bucket-name=$bucket" "--device=$ids" \
    "--apps=$app_apk" "--test=$test_apk" --instrumentation-timeout=3m \
    "--paths-to-pull=/sdcard/Android/data/$package/files" --async 2>&1)
  echo "$log" >&2
  grep -oE 'session-[A-Za-z0-9-]+' <<< "$log" | head -1
}

# Runs the built APKs on the cloud devices $@.
run_cloud() {
  local session dir status
  echo "Cloud devices: $*"
  session=$(submit_session "$@")
  if [[ -z $session ]]; then
    echo "Device Run started no session" >&2
    return 2
  fi
  echo "To cancel: gcloud beta device-run sessions cancel $session --project=$project"
  gcloud beta device-run sessions wait "$session" "--project=$project"
  dir="$output/cloud/$session"
  mkdir -p "$dir"
  gcloud beta device-run sessions describe "$session" "--project=$project" \
    --full --format=json > "$dir/session.json" || return 2
  gcloud storage cp -r "gs://$bucket/automation/sessions/$session/*" "$dir" \
    > "$dir/download.txt" 2>&1 || echo "Not all of the evidence was downloaded: $PWD/$dir/download.txt" >&2
  grep -roE 'GPU [^|]+ \| .*|Using the Impeller.*|DEVICE_TEST failed .*' "$dir" --include='logcat*'
  python3 -I session_results.py "$@" < "$dir/session.json"
  status=$?
  echo "Evidence: $PWD/$dir"
  return $status
}

[[ $# -gt 0 ]] || usage
command=$1
shift
device_id=
device_file=
check_on=
repeat=1
while [[ $# -gt 0 ]]; do
  [[ $# -gt 1 ]] || usage
  case $command,$1 in
    local,-d | cloud,-d) device_id=$2 ;;
    cloud,-f) device_file=$2 ;;
    cloud,--check-on) check_on=$2 ;;
    local,--repeat) repeat=$2 ;;
    *) usage ;;
  esac
  shift 2
done
[[ $repeat =~ ^[1-9][0-9]*$ ]] || usage

case $command in
  local)
    select_device "$device_id"
    run_local "$repeat"
    ;;
  cloud)
    if [[ -n $device_id && -z $device_file ]]; then
      cloud_devices=("$device_id")
    elif [[ -z $device_id && -n $device_file ]]; then
      [[ $device_file == /* ]] || device_file="$caller_dir/$device_file"
      [[ -f $device_file ]] || { echo "$device_file doesn't exist" >&2; exit 64; }
      cloud_devices=()
      while read -r line; do cloud_devices+=("$line"); done \
        < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "$device_file")
      if ((${#cloud_devices[@]} == 0)); then
        echo "$device_file lists no device" >&2
        exit 64
      fi
    else
      usage
    fi
    # Without state, `terraform output -raw` prints a warning as the value and
    # exits with 0, so this reads the JSON.
    IFS=$'\t' read -r project bucket < <(terraform -chdir=infra output -json 2> /dev/null \
      | python3 -I -c 'import json, sys
o = json.load(sys.stdin)
print(o["project_id"]["value"], o["bucket"]["value"], sep="\t")' 2> /dev/null)
    if [[ -z ${project:-} || -z ${bucket:-} ]]; then
      echo "The cloud resources don't exist. CONTRIBUTING.md describes the setup" >&2
      exit 64
    fi
    select_device "$check_on" android
    if ! run_local 1; then
      echo "The tests failed locally, so they don't run on cloud devices" >&2
      exit 1
    fi
    run_cloud "${cloud_devices[@]}"
    ;;
  *) usage ;;
esac
