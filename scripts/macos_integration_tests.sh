#!/usr/bin/env bash
# Runs the test harness's integration tests on macOS, locally and for the macos
# job of integration-tests.yml. Run it in packages/test_harness.
#
#   scripts/macos_integration_tests.sh [test-file]...
#
# Without arguments it runs every integration_test/*_test.dart.
# integration_test_runs.sh describes SHARD, BUNDLE, REPEAT, CI_RUNNER, the
# bundle, the limits, the second run and the evidence.
#
# The script passes one test file to each flutter call, a bundle or a single
# file. In one flutter test call with several files, the tool starts the app
# of the first file only: its log reader for desktop apps closes when that app
# exits, and the next start fails with "The log reader stopped unexpectedly, or
# never started".
#
# engines_test.dart runs with flutter drive. Under flutter test the root
# library is a generated bootstrap, in which a second engine on macOS finds no
# entry point. flutter drive prints no JSON events, so the script decides on
# that file from the exit status alone. For a call with a failed file the
# script also saves the app's unified log and crash reports since the call
# started.
set -uo pipefail

# shellcheck source=scripts/integration_test_runs.sh
source "$(dirname "$0")/integration_test_runs.sh"

prepare_device() {
  :
}

file_started=
start_marker=$(mktemp)
start_file() {
  file_started=$(date '+%Y-%m-%d %H:%M:%S')
  touch "$start_marker"
}

test_file_command() {
  if writes_results "$1"; then
    flutter test -v "$1" -d macos --reporter json \
      ${flutter_defines[@]+"${flutter_defines[@]}"}
  else
    flutter drive -v -d macos --driver=test_driver/integration_test.dart \
      --target="$1" ${flutter_defines[@]+"${flutter_defines[@]}"}
  fi
}

writes_results() {
  [[ "$(basename "$1")" != engines_test.dart ]]
}

save_platform_evidence() {
  log show --style compact --start "$file_started" \
    --predicate 'process == "test_harness"' > "$evidence_dir/$1-system.txt" 2>&1
  local reports=$HOME/Library/Logs/DiagnosticReports report waited
  # The system writes a crash report some seconds after the crash.
  for ((waited = 0; waited < 20; waited += 2)); do
    [[ -n $(find "$reports" -name 'test_harness*.ips' -newer "$start_marker" 2> /dev/null) ]] && break
    sleep 2
  done
  find "$reports" -name 'test_harness*.ips' -newer "$start_marker" 2> /dev/null |
    while IFS= read -r report; do
      cp "$report" "$evidence_dir/$1-$(basename "$report")"
    done
}

run_test_files "$@"
