#!/usr/bin/env bash
# Runs the test harness's integration tests on an iOS simulator, locally and
# for the ios-simulator job of integration-tests.yml. Run it in
# packages/test_harness.
#
#   DEVICE=<simulator id> scripts/ios_simulator_integration_tests.sh [test-file]...
#
# Without test files it runs every integration_test/*_test.dart.
# integration_test_runs.sh describes REPEAT, CI_RUNNER, the limits, the second
# run and the evidence.
#
# The script boots the simulator if it isn't booted, and waits until it has
# booted. Each test file runs in its own flutter test call, which installs the
# test harness. For a failed file the script also saves the app's unified log
# on the simulator since the file started.
set -uo pipefail

# shellcheck source=scripts/integration_test_runs.sh
source "$(dirname "$0")/integration_test_runs.sh"

if [[ -z ${DEVICE:-} ]]; then
  echo "Set DEVICE to the id of an iOS simulator; xcrun simctl list devices lists them" >&2
  exit 2
fi
device=$DEVICE

prepare_device() {
  xcrun simctl bootstatus "$device" -b > /dev/null
}

file_started=
start_file() {
  file_started=$(date '+%Y-%m-%d %H:%M:%S')
}

test_file_command() {
  flutter test -v "$1" -d "$device" --file-reporter "json:$2" \
    ${flutter_defines[@]+"${flutter_defines[@]}"}
}

writes_results() {
  return 0
}

save_platform_evidence() {
  xcrun simctl spawn "$device" log show --style compact --start "$file_started" \
    --predicate 'process == "Runner"' > "$evidence_dir/$1-system.txt" 2>&1
}

run_test_files "$@"
