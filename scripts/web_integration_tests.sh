#!/usr/bin/env bash
# Runs the test harness's integration tests in headless Chrome, locally and for
# the web job of integration-tests.yml. Run it in packages/test_harness, with
# a ChromeDriver for the installed Chrome on PATH or in CHROMEDRIVER.
#
#   scripts/web_integration_tests.sh [test-file]...
#
# Without arguments it runs every integration_test/*_test.dart except
# engines_test.dart: a web app has one Flutter engine, so every test of that file
# skips in Chrome, and a file that runs no test fails (design D532 of the
# run-skipped-web-tests change).
# integration_test_runs.sh describes SHARD, BUNDLE, REPEAT, CI_RUNNER, the
# limits, the second run and the evidence.
#
# Each file runs in its own flutter drive call (BUNDLE is false unless set):
# flutter drive prints no JSON events, so the script decides on each file from
# the exit status alone, and a bundle's failure would name no file.
# flutter drive -d web-server lets ChromeDriver start the installed Chrome.
# Chrome renders WebGL with SwiftShader where it has no GPU only when
# --enable-unsafe-swiftshader allows it. For a call with a failed file the
# script also saves ChromeDriver's log.
set -uo pipefail

# shellcheck source=scripts/integration_test_runs.sh
source "$(dirname "$0")/integration_test_runs.sh"

export BUNDLE=${BUNDLE:-false}
chromedriver_log=$(mktemp)

prepare_device() {
  if curl -sf http://localhost:4444/status > /dev/null; then
    return
  fi
  "${CHROMEDRIVER:-chromedriver}" --port=4444 > "$chromedriver_log" 2>&1 &
  chromedriver_pid=$!
  trap 'kill "$chromedriver_pid" 2> /dev/null' EXIT
  local waited
  for ((waited = 0; waited < 30; ++waited)); do
    curl -sf http://localhost:4444/status > /dev/null && return
    sleep 1
  done
  echo "ChromeDriver didn't start on port 4444" >&2
  cat "$chromedriver_log" >&2
  exit 1
}

start_file() {
  : > "$chromedriver_log"
}

test_file_command() {
  flutter drive -v -d web-server --browser-name=chrome --headless \
    --web-browser-flag=--enable-unsafe-swiftshader \
    --driver=test_driver/integration_test.dart --target="$1" \
    ${flutter_defines[@]+"${flutter_defines[@]}"}
}

writes_results() {
  false
}

save_platform_evidence() {
  cp "$chromedriver_log" "$evidence_dir/$1-chromedriver.txt"
}

if [[ $# -eq 0 ]]; then
  for test in integration_test/*_test.dart; do
    [[ $test == integration_test/engines_test.dart ]] || set -- "$@" "$test"
  done
fi
run_test_files "$@"
