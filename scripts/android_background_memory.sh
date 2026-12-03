#!/usr/bin/env bash
# Measures the test harness's memory on an Android device while its activity
# is stopped, with one full-screen map (task 1.3 of the sleep-maps-when-hidden
# change). Run it in packages/test_harness:
#
#   ../../scripts/android_background_memory.sh <device id> <output prefix>
#
# It runs integration_test/background_memory_measurement.dart in a profile
# build. When the map is idle, it saves `dumpsys meminfo` of the app to
# <prefix>-foreground.txt, presses the Home button, saves it again 12 s later
# to <prefix>-background.txt, and opens the app again, which ends the test.
set -euo pipefail

device=$1
prefix=$2
package=com.greensopinion.mapigrade_test_harness
log="$prefix-drive.log"

flutter drive --profile -d "$device" \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/background_memory_measurement.dart > "$log" 2>&1 &
drive=$!

until grep -q BACKGROUND_MEASUREMENT_READY "$log"; do
  if ! kill -0 "$drive" 2> /dev/null; then
    echo "flutter drive ended before the map was ready; see $log" >&2
    exit 1
  fi
  sleep 1
done

adb -s "$device" shell dumpsys meminfo "$package" > "$prefix-foreground.txt"
adb -s "$device" shell input keyevent KEYCODE_HOME
sleep 12
adb -s "$device" shell dumpsys meminfo "$package" > "$prefix-background.txt"
adb -s "$device" shell monkey -p "$package" -c android.intent.category.LAUNCHER 1 > /dev/null
wait "$drive"
grep -E "BACKGROUND_MEMORY_RESULT|All tests passed|Some tests failed" "$log" || true
for phase in foreground background; do
  echo "== $phase"
  grep -E "TOTAL PSS|Graphics:|EGL mtrack|GL mtrack|Native Heap:" "$prefix-$phase.txt" | head -6
done
