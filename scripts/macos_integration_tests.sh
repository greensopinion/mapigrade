#!/usr/bin/env bash
# Runs the test harness's integration tests on macOS. Run it in
# packages/test_harness.
#
#   scripts/macos_integration_tests.sh [test-file]...
#
# Without arguments it runs every integration_test/*_test.dart.
#
# Each test file runs in its own flutter call. In one flutter test call with
# several files, the tool starts the app of the first file only: its log
# reader for desktop apps closes when that app exits, and the next start
# fails with "The log reader stopped unexpectedly, or never started".
#
# engines_test.dart runs with flutter drive. Under flutter test the root
# library is a generated bootstrap, in which a second engine on macOS finds no
# entry point.
#
# The script runs every file and fails if one of them failed.
set -uo pipefail

if [[ $# -gt 0 ]]; then
  tests=("$@")
else
  tests=(integration_test/*_test.dart)
fi

failed=()
for test in "${tests[@]}"; do
  echo "== $test"
  if [[ "$(basename "$test")" == engines_test.dart ]]; then
    flutter drive -d macos --driver=test_driver/integration_test.dart \
      --target="$test"
  else
    flutter test "$test" -d macos
  fi || failed+=("$test")
done

echo "${#failed[@]} of ${#tests[@]} test files failed"
if [[ ${#failed[@]} -gt 0 ]]; then
  printf '  %s\n' "${failed[@]}"
  exit 1
fi
