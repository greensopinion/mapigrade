#!/usr/bin/env bash
# Measures the test harness's memory on an Android device with one full-screen
# map, shown and while an opaque page covers it (task 2.2 of the
# light-sleep-when-covered change). Run it in packages/test_harness:
#
#   ../../scripts/android_covered_memory.sh <device id> <output prefix>
#
# It runs integration_test/covered_memory_measurement.dart in a profile build,
# and saves `dumpsys meminfo` of the app to <prefix>-shown.txt and
# <prefix>-covered.txt when the test's log says so.
set -euo pipefail

device=$1
prefix=$2
package=com.greensopinion.mapigrade_test_harness
log="$prefix-drive.log"

flutter drive --profile -d "$device" \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/covered_memory_measurement.dart > "$log" 2>&1 &
drive=$!

for phase in shown covered; do
  marker="COVERED_MEASUREMENT_$(echo "$phase" | tr '[:lower:]' '[:upper:]')"
  until grep -q "$marker" "$log"; do
    if ! kill -0 "$drive" 2> /dev/null; then
      echo "flutter drive ended before $marker; see $log" >&2
      exit 1
    fi
    sleep 1
  done
  adb -s "$device" shell dumpsys meminfo "$package" > "$prefix-$phase.txt"
done
wait "$drive"
adb -s "$device" shell am force-stop "$package"
grep -E "COVERED_MEMORY_RESULT|All tests passed|Some tests failed" "$log" || true
for phase in shown covered; do
  echo "== $phase"
  grep -E "TOTAL PSS|Graphics:|EGL mtrack|GL mtrack|Native Heap:" "$prefix-$phase.txt" | head -6
done
