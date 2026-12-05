#!/usr/bin/env bash
# Runs the test harness's integration tests on an Android emulator, for the
# x86_64 job of consumer-build.yml (design D106 of the publish-readiness
# change). Run it in packages/test_harness.
#
#   scripts/emulator_integration_tests.sh [test-file]...
#
# Without arguments it runs every integration_test/*_test.dart. DEVICE=<id>
# selects another device than emulator-5554. integration_test_runs.sh describes
# REPEAT, CI_RUNNER, the limits, the second run and the evidence.
#
# The script first waits until the device shows no lock screen. Each test file
# runs in its own flutter test call, which installs the test harness's APK.
# For a failed file the script also saves the logcat, and the lock screen and
# power state.
set -uo pipefail

# shellcheck source=scripts/integration_test_runs.sh
source "$(dirname "$0")/integration_test_runs.sh"

device=${DEVICE:-emulator-5554}
# The tests lay out widgets at least 400 logical pixels wide, and the default
# emulator screen is 320 wide. A density of 160 makes one logical pixel one
# physical pixel, which keeps software rendering cheap.
adb -s "$device" shell wm size 800x1280
adb -s "$device" shell wm density 160
# The settings persist on the device, so the script restores them.
trap 'adb -s "$device" shell wm size reset; adb -s "$device" shell wm density reset' EXIT

# Waits until the device has booted and shows no lock screen. Behind the lock
# screen the activity gets no frames, and a test never starts.
prepare_device() {
  adb -s "$device" wait-for-device
  until [[ "$(adb -s "$device" shell getprop sys.boot_completed | tr -d '\r')" == 1 ]]; do
    sleep 2
  done
  adb -s "$device" shell input keyevent KEYCODE_WAKEUP
  adb -s "$device" shell svc power stayon true
  for _ in $(seq 1 30); do
    adb -s "$device" shell wm dismiss-keyguard
    if adb -s "$device" shell dumpsys window | grep -q "isKeyguardShowing=false"; then
      return 0
    fi
    sleep 2
  done
  echo "The lock screen is still showing on $device" >&2
}

start_file() {
  adb -s "$device" logcat -c
}

test_file_command() {
  flutter test -v "$1" -d "$device" --file-reporter "json:$2" \
    ${flutter_defines[@]+"${flutter_defines[@]}"}
}

writes_results() {
  return 0
}

save_platform_evidence() {
  adb -s "$device" logcat -d > "$evidence_dir/$1.txt"
  adb -s "$device" shell dumpsys window | grep -E "isKeyguardShowing|mCurrentFocus|mDreamingLockscreen" > "$evidence_dir/$1-window.txt"
  adb -s "$device" shell dumpsys power | grep -E "mWakefulness=" >> "$evidence_dir/$1-window.txt"
}

run_test_files "$@"
