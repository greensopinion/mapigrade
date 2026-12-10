# shellcheck shell=bash
# Runs the test harness's integration test files for the platform scripts
# emulator_integration_tests.sh, macos_integration_tests.sh,
# ios_simulator_integration_tests.sh and web_integration_tests.sh (design D353 of the
# ci-apple-integration-tests change, D360 to D364 of the faster-ci-runs
# change). Source it from a platform script, which defines these functions and
# then calls run_test_files with the test files as arguments:
#
#   prepare_device               waits until the device can run a test file
#   start_file                   is called before each flutter call
#   test_file_command <file>     runs flutter for <file>; if writes_results is
#                                true for it, with the JSON reporter on
#                                standard output
#   writes_results <file>        whether the command of <file> prints JSON
#                                events (flutter test does, flutter drive
#                                doesn't)
#   save_platform_evidence <prefix>
#                                saves the device's logs of a call in
#                                $evidence_dir with file names that start with
#                                <prefix>
#
# Without test files run_test_files runs every integration_test/*_test.dart.
# SHARD=<k>/<n> in the environment runs shard k of n: every n-th test file of
# the files sorted by path, starting with the k-th, so that CI divides the
# files among n jobs without naming them. With REPEAT=<n> it runs the files n
# times. With
# CI_RUNNER=true, flutter_defines contains --dart-define=CI_RUNNER=true, which
# test_file_command passes to flutter (D355).
#
# The files run in one flutter call, as a bundle: the script writes
# integration_test/bundle.g.dart, which runs each file's tests in a group named
# after the file, so the app builds and starts once (D360). engines_test.dart
# runs in its own call, and so does each file with BUNDLE=false.
#
# A call in which no test has finished for 8 minutes since its build finished
# or its last test finished is stopped, and so is a call after 45 minutes
# (D361 of the faster-ci-runs change, D368 of the
# ci-ios-simulator-integration-tests change). A call in which flutter hasn't
# connected to the app 3 minutes after the build finished is stopped too. A
# bundle's call that failed before a test started runs again, once. After a call
# that failed, a file with a failed test, or with a test that hadn't finished
# while another test of the file had passed, failed. A file in which no test
# passed or failed, as after a crash of the app in an earlier file, runs again
# in its own call, once; a file whose command prints no JSON events doesn't. A build that fails because a dependency repository
# answered with HTTP 429 runs again after a wait, at most three times in the
# whole run.
#
# The output of each call is in build/integration-test-runs/. For a call with a
# failed file or a file that runs again, the script saves that output, its
# JSON events and the device's logs in build/integration-test-evidence/
# (D364). It runs every file and returns 1 if one of them failed.

runs_dir=build/integration-test-runs
evidence_dir=build/integration-test-evidence
bundle_file=integration_test/bundle.g.dart
results_tool="$(dirname "${BASH_SOURCE[0]}")/integration_test_results.py"

flutter_defines=()
if [[ ${CI_RUNNER:-} == true ]]; then
  flutter_defines+=(--dart-define=CI_RUNNER=true)
fi

# Runs one flutter call for $1, writes its output to $2, and prints the output
# as people read it. Returns the exit status of flutter, or 1 if the call was
# stopped.
run_file() {
  start_file
  test_file_command "$1" > "$2" 2>&1 &
  local flutter_pid=$! waited=0 idle=0 finished=0 count limit stopped=
  # The subshell's stderr is discarded, where it reports that tail was
  # stopped.
  (tail -n +1 -f "$2" | python3 -I -u "$results_tool" show) 2> /dev/null &
  local tail_pid=$!
  while kill -0 "$flutter_pid" 2> /dev/null; do
    if writes_results "$1"; then
      count=$(progress_lines "$2")
      if ((count > finished)); then
        finished=$count
        idle=0
      fi
    fi
    limit=480
    if awaiting_app "$2"; then limit=180; fi
    if ((waited >= 2700)); then
      echo "The call took 45 minutes; stopping it" >&2
      stopped=1
    elif ((idle >= limit)) && writes_results "$1"; then
      if ((limit == 180)); then
        echo "flutter didn't connect to the app in 3 minutes after the build; stopping the call" >&2
      else
        echo "No test finished in 8 minutes after the build or the last test; stopping the call" >&2
      fi
      stopped=1
    fi
    if [[ -n $stopped ]]; then
      kill_tree "$flutter_pid"
      break
    fi
    sleep 5
    waited=$((waited + 5))
    idle=$((idle + 5))
  done
  wait "$flutter_pid"
  local status=$?
  sleep 1
  kill_tree "$tail_pid"
  if [[ -n $stopped ]]; then return 1; fi
  return $status
}

# The number of lines in the output $1 that report a finished build or a
# finished test, set-up and loading included. flutter prints "Xcode build
# done." after an iOS build, and "✓ Built <path>" after an Android or macOS
# build.
progress_lines() {
  grep -cE '"type":"testDone"|Xcode build done\.|✓ Built ' "$1" 2> /dev/null
}

# Whether the output $1 reports a finished build, but not that flutter has
# connected to the app. The first testDone event, of loading the test file,
# reports the connection.
awaiting_app() {
  grep -qE 'Xcode build done\.|✓ Built ' "$1" 2> /dev/null \
    && ! grep -q '"type":"testDone"' "$1"
}

# Whether the output $1 reports that a test started, loading the test file
# excluded.
test_started() {
  # Not grep -q: with pipefail, the first grep's SIGPIPE would fail the pipeline.
  [[ -n $(grep '"type":"testStart"' "$1" 2> /dev/null | grep -v '"name":"loading ') ]]
}

# The waits, in minutes, before the calls that follow an HTTP 429 response. The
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
    if ((${#rate_limit_waits[@]} == 0)) || ! rate_limited "$2"; then
      return $status
    fi
    echo "A dependency repository answered with HTTP 429; running $1 again in ${rate_limit_waits[0]} min" >&2
    sleep $((rate_limit_waits[0] * 60))
    rate_limit_waits=("${rate_limit_waits[@]:1}")
  done
}

# Whether the output $1 reports an HTTP 429 response to a download.
rate_limited() {
  grep -q 'Received status code 429' "$1" 2> /dev/null
}

# Stops process $1 and its descendants.
kill_tree() {
  local child
  for child in $(pgrep -P "$1"); do kill_tree "$child"; done
  kill "$1" 2> /dev/null
}

# Saves the output ($2) of a call, its JSON events and the device's logs in
# $evidence_dir with the prefix $1.
save_evidence() {
  cp "$2" "$evidence_dir/$1-flutter.txt" 2> /dev/null
  grep '^{' "$2" > "$evidence_dir/$1.json" 2> /dev/null
  save_platform_evidence "$1"
}

# Writes $bundle_file, which runs the tests of each test file in $@ in a group
# named after the file.
write_bundle() {
  local file index=0
  {
    echo "// Generated by scripts/integration_test_runs.sh for one flutter call."
    echo "import 'package:flutter_test/flutter_test.dart';"
    echo
    for file in "$@"; do
      echo "import '$(basename "$file")' as file$index;"
      index=$((index + 1))
    done
    echo
    echo "void main() {"
    index=0
    for file in "$@"; do
      echo "  group('$(basename "$file")', file$index.main);"
      index=$((index + 1))
    done
    echo "}"
  } > "$bundle_file"
}

failures=0
failed=()

# Records that test file $1 failed in run $2.
record_failure() {
  echo "FAIL: $1, run $2" >&2
  failures=$((failures + 1))
  failed+=("$1, run $2")
}

# Runs test file $1 in its own call, for run $2. A call in which no test
# passed or failed runs once more, unless $3 is "second", which marks the second call.
run_single() {
  local test=$1 run=$2 name output
  name="$(basename "$test" .dart)-$run${3:+-second}"
  output="$runs_dir/$name.txt"
  echo "== $test, run $run${3:+ (second run)}"
  run_file_retrying_rate_limit "$test" "$output" && return 0
  if [[ -z ${3:-} ]] && writes_results "$test" \
    && [[ "$(python3 -I "$results_tool" sort "$output" "$test")" == rerun* ]]; then
    echo "NO TEST PASSED OR FAILED: $test, run $run; running it again" >&2
    save_evidence "$name-no-tests" "$output"
    prepare_device
    run_single "$test" "$run" second
    return
  fi
  save_evidence "$name" "$output"
  record_failure "$test" "$run"
}

# Runs the test files $2... as a bundle in one call, for run $1. A call that
# failed before a test started runs once more: one call per file would build the
# app for each file. Sorts the files of a failed call by their outcome (D361).
run_bundle() {
  local run=$1
  shift
  local name="bundle-$run" output outcome test sorted status
  output="$runs_dir/$name.txt"
  echo "== bundle of $# files, run $run:" "$@"
  write_bundle "$@"
  run_file_retrying_rate_limit "$bundle_file" "$output"
  status=$?
  if ((status != 0)) && ! test_started "$output"; then
    echo "NO TEST STARTED: the bundle, run $run; running it again" >&2
    save_evidence "$name-no-tests" "$output"
    prepare_device
    name="$name-second"
    output="$runs_dir/$name.txt"
    echo "== bundle of $# files, run $run (second run)"
    run_file_retrying_rate_limit "$bundle_file" "$output"
    status=$?
  fi
  rm -f "$bundle_file"
  ((status == 0)) && return 0
  save_evidence "$name" "$output"
  sorted=$(python3 -I "$results_tool" sort "$output" "$@")
  if ! grep -qvE '^passed ' <<< "$sorted"; then
    echo "The bundle's call failed, but no test file in it failed" >&2
    record_failure "the bundle" "$run"
    return
  fi
  while read -r outcome test; do
    case $outcome in
      failed) record_failure "$test" "$run" ;;
      rerun)
        echo "NO TEST PASSED OR FAILED: $test in the bundle, run $run; running it on its own" >&2
        prepare_device
        run_single "$test" "$run" second
        ;;
    esac
  done <<< "$sorted"
}

run_test_files() {
  local tests=() bundled=() separate=() test run index=0 shard=1 shards=1
  if [[ $# -gt 0 ]]; then
    tests=("$@")
  else
    tests=(integration_test/*_test.dart)
  fi
  if [[ -n ${SHARD:-} ]]; then
    if [[ ! $SHARD =~ ^([0-9]+)/([0-9]+)$ ]] || ((BASH_REMATCH[1] < 1 || BASH_REMATCH[1] > BASH_REMATCH[2])); then
      echo "SHARD must be <k>/<n> with 1 <= k <= n, not $SHARD" >&2
      return 2
    fi
    shard=${BASH_REMATCH[1]}
    shards=${BASH_REMATCH[2]}
  fi
  while IFS= read -r test; do
    index=$((index + 1))
    if (((index - 1) % shards != shard - 1)); then
      continue
    fi
    if [[ ${BUNDLE:-true} == false || "$(basename "$test")" == engines_test.dart ]]; then
      separate+=("$test")
    else
      bundled+=("$test")
    fi
  done < <(printf '%s\n' "${tests[@]}" | sort)
  if ((${#bundled[@]} == 1)); then
    separate=("${bundled[@]}" ${separate[@]+"${separate[@]}"})
    bundled=()
  fi
  local total=$((${#bundled[@]} + ${#separate[@]}))
  if ((total == 0)); then
    echo "No test files to run" >&2
    return 1
  fi
  prepare_device
  rm -rf "$runs_dir" "$evidence_dir"
  mkdir -p "$runs_dir" "$evidence_dir"
  for run in $(seq 1 "${REPEAT:-1}"); do
    if ((${#bundled[@]} > 0)); then
      run_bundle "$run" "${bundled[@]}"
    fi
    for test in ${separate[@]+"${separate[@]}"}; do
      run_single "$test" "$run"
    done
  done
  echo "$failures of $((${REPEAT:-1} * total)) test file runs failed"
  if ((failures > 0)); then
    printf '  %s\n' "${failed[@]}"
    if [[ -n ${GITHUB_STEP_SUMMARY:-} ]]; then
      {
        echo "Failed test files:"
        printf -- '- %s\n' "${failed[@]}"
      } >> "$GITHUB_STEP_SUMMARY"
    fi
    return 1
  fi
  return 0
}
