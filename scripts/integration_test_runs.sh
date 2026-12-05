# shellcheck shell=bash
# Runs the test harness's integration test files, one flutter call per file,
# for the platform scripts emulator_integration_tests.sh,
# macos_integration_tests.sh and ios_simulator_integration_tests.sh (design
# D353 of the ci-apple-integration-tests change). Source it from a platform
# script, which defines these functions and then calls run_test_files with the
# test files as arguments:
#
#   prepare_device               waits until the device can run a test file
#   start_file                   is called before each run of a file
#   test_file_command <file> <results>
#                                runs flutter for <file>; writes JSON results
#                                to <results> if writes_results is true for it
#   writes_results <file>        whether the command of <file> writes JSON
#                                results and prints each test result as it
#                                finishes (flutter test does, flutter drive
#                                doesn't)
#   save_platform_evidence <prefix>
#                                saves the device's logs of a failed run in
#                                $evidence_dir with file names that start with
#                                <prefix>
#
# Without test files run_test_files runs every integration_test/*_test.dart.
# With REPEAT=<n> in the environment it runs the files n times. With
# CI_RUNNER=true in the environment, flutter_defines contains
# --dart-define=CI_RUNNER=true, which test_file_command passes to flutter (D355).
#
# A run that has reported no test result after 8 minutes, the first build
# included, is stopped, and so is a run after 25 minutes. A file in which no
# test finished, including one that failed to load, runs once more; a file in
# which a test failed doesn't, and neither does a file whose command writes no
# results. A build that fails because a dependency repository answered with
# HTTP 429 runs again after a wait, at most three times in the whole run. For
# a failed file the script saves the JSON results, the tool's verbose log and
# the device's logs in build/integration-test-evidence/. It runs every file
# and returns 1 if one of them failed.

evidence_dir=build/integration-test-evidence

flutter_defines=()
if [[ ${CI_RUNNER:-} == true ]]; then
  flutter_defines+=(--dart-define=CI_RUNNER=true)
fi

# Runs one test file, writes its results as JSON to $2 and the tool's verbose
# log to $3, and prints the test output without the verbose lines. Returns the
# exit status of flutter, or 1 if the run was stopped.
run_file() {
  start_file
  rm -f "$2"
  test_file_command "$1" "$2" > "$3" 2>&1 &
  local flutter_pid=$! waited=0 stopped=
  # The subshell's stderr is discarded, where it reports that tail was
  # stopped.
  (tail -n +1 -f "$3" | grep --line-buffered -vE '^\[[ +0-9]*( ms)?\]') \
    2> /dev/null &
  local tail_pid=$!
  while kill -0 "$flutter_pid" 2> /dev/null; do
    if ((waited >= 1500)); then
      echo "The run took 25 minutes; stopping it" >&2
      stopped=1
    elif ((waited >= 480)) && writes_results "$1" && ! reported_a_result "$3"; then
      echo "No test result in 8 minutes; stopping the run" >&2
      stopped=1
    fi
    if [[ -n $stopped ]]; then
      kill_tree "$flutter_pid"
      break
    fi
    sleep 5
    waited=$((waited + 5))
  done
  wait "$flutter_pid"
  local status=$?
  sleep 1
  kill_tree "$tail_pid"
  if [[ -n $stopped ]]; then return 1; fi
  return $status
}

# The waits, in minutes, before the runs that follow an HTTP 429 response. The
# script uses each wait once, so a rate limit adds at most 7 minutes to the
# whole run.
rate_limit_waits=(1 2 4)

# Runs run_file with the same arguments. While the build fails because a
# dependency repository such as Maven Central answered with HTTP 429 (Too Many
# Requests), and a wait in rate_limit_waits is left, it waits and runs run_file
# again. Gradle doesn't retry a 429.
run_file_retrying_rate_limit() {
  local status
  while true; do
    run_file "$@" && return 0
    status=$?
    if ((${#rate_limit_waits[@]} == 0)) || ! rate_limited "$3"; then
      return $status
    fi
    echo "A dependency repository answered with HTTP 429; running $1 again in ${rate_limit_waits[0]} min" >&2
    sleep $((rate_limit_waits[0] * 60))
    rate_limit_waits=("${rate_limit_waits[@]:1}")
  done
}

# Whether the verbose log $1 reports an HTTP 429 response to a download.
rate_limited() {
  grep -q 'Received status code 429' "$1" 2> /dev/null
}

# Stops process $1 and its descendants.
kill_tree() {
  local child
  for child in $(pgrep -P "$1"); do kill_tree "$child"; done
  kill "$1" 2> /dev/null
}

# Whether the verbose log $1 reports a test result, in the GitHub Actions
# format or the compact one. The tool prints each result as the app reports
# it, but writes the JSON results only when the run ends.
reported_a_result() {
  grep -qE '^(::group::|[0-9]+:[0-9]+ \+[0-9]+)' "$1" 2> /dev/null
}

# Whether the JSON results in $1 report a finished test. The test runner
# reports a file that it failed to load as a failed "loading <file>" test,
# which doesn't count.
ran_a_test() {
  [[ -f $1 ]] || return 1
  awk '
    /"type":"testStart"/ && /"name":"loading / {
      match($0, /"test":[{]"id":[0-9]+/)
      loading[substr($0, RSTART + 13, RLENGTH - 13)] = 1
    }
    /"type":"testDone"/ && /"hidden":false/ {
      match($0, /"testID":[0-9]+/)
      if (!(substr($0, RSTART + 9, RLENGTH - 9) in loading)) found = 1
    }
    END { exit !found }
  ' "$1"
}

# Saves the JSON results ($2), the tool's verbose log ($3) and the device's
# logs of a failed run in $evidence_dir with the prefix $1.
save_evidence() {
  cp "$2" "$evidence_dir/$1.json" 2> /dev/null
  cp "$3" "$evidence_dir/$1-flutter.txt" 2> /dev/null
  save_platform_evidence "$1"
}

run_test_files() {
  local tests
  if [[ $# -gt 0 ]]; then
    tests=("$@")
  else
    tests=(integration_test/*_test.dart)
  fi
  prepare_device
  mkdir -p "$evidence_dir"
  local status=0 failures=0 failed=() run test name results verbose
  for run in $(seq 1 "${REPEAT:-1}"); do
    for test in "${tests[@]}"; do
      name="$(basename "$test" .dart)-$run"
      results="$evidence_dir/$name-results.json"
      verbose="$evidence_dir/$name-verbose.txt"
      echo "== $test, run $run"
      if run_file_retrying_rate_limit "$test" "$results" "$verbose"; then
        continue
      fi
      # A run in which no test finished never reached the tests: the tool
      # didn't connect to the app, or the app didn't start them. It runs once
      # more. A run in which a test failed doesn't.
      if writes_results "$test" && ! ran_a_test "$results"; then
        echo "NO TESTS RAN: $test, run $run; running it again" >&2
        save_evidence "$name-no-tests" "$results" "$verbose"
        prepare_device
        if run_file_retrying_rate_limit "$test" "$results" "$verbose"; then
          continue
        fi
      fi
      echo "FAIL: $test, run $run" >&2
      save_evidence "$name" "$results" "$verbose"
      status=1
      failures=$((failures + 1))
      failed+=("$test, run $run")
    done
  done
  echo "$failures of $((${REPEAT:-1} * ${#tests[@]})) test file runs failed"
  if ((failures > 0)); then
    printf '  %s\n' "${failed[@]}"
    if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
      {
        echo "Failed test files:"
        printf -- '- %s\n' "${failed[@]}"
      } >> "$GITHUB_STEP_SUMMARY"
    fi
  fi
  return $status
}
