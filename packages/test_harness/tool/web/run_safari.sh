#!/usr/bin/env bash
# Runs the benchmark matrix in Safari: opens each URL in a new tab, waits for
# its result line, and closes the tab. Appends the pages' lines to <report
# file>. Selects as run_chrome.sh does. Keep Safari's window in front.
#
#   tool/web/run_safari.sh <report file>
set -uo pipefail
cd "$(dirname "$0")/../.."
report="$1"
source tool/web/servers.sh
start_servers
query="hz=${HZ:-120}&seconds=${SECONDS_PER_PAN:-30}"

count() { grep -sE "WEB_BENCHMARK_RESULT|web benchmark: failed" "$report" | wc -l; }

run() {
  local url="$1&nonce=$RANDOM$RANDOM"
  local before
  before=$(count)
  open -a Safari "$url"
  for _ in $(seq 1 300); do
    sleep 1
    [[ $(count) -gt $before ]] && break
  done
  osascript -e 'with timeout of 20 seconds' \
    -e "tell application \"Safari\" to close (every tab of every window whose URL contains \"${url##*nonce=}\")" \
    -e 'end timeout' >/dev/null 2>&1
  sleep 2
}

for port in $ports; do
  run "http://localhost:$port/?scenario=empty&$query"
  for backend in ${BACKENDS:-webgpu webgl}; do
    for scenario in ${SCENARIOS:-pitch0 pitch60 terrain globe}; do
      run "http://localhost:$port/?backend=$backend&scenario=$scenario&$query"
    done
  done
done
