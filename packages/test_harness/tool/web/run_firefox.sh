#!/usr/bin/env bash
# Runs the benchmark matrix in Firefox: each run starts Firefox with a fresh
# profile (firefox_profile.sh) whose window fills the Mac's built-in display,
# loads the URL, waits for its result line, and quits Firefox. Appends the
# pages' lines to <report file>. Selects as run_chrome.sh does.
#
#   tool/web/run_firefox.sh <report file> <profile directory>
set -uo pipefail
cd "$(dirname "$0")/../.."
report="$1"
profiles="$2"
firefox=/Applications/Firefox.app/Contents/MacOS/firefox
source tool/web/servers.sh
start_servers
query="hz=${HZ:-120}&seconds=${SECONDS_PER_PAN:-30}"

count() { grep -sE "^$1 (WEB_BENCHMARK_RESULT|web benchmark: failed)" "$report" | wc -l; }

run() {
  local port="$1" url="$2"
  local before
  before=$(count "$port")
  "$firefox" -no-remote -profile "$(tool/web/firefox_profile.sh "$profiles")" -new-window "$url" >/dev/null 2>&1 &
  local pid=$!
  # Firefox stops drawing a window that another window covers.
  sleep 3
  osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" >/dev/null 2>&1
  for _ in $(seq 1 300); do
    sleep 1
    [[ $(count "$port") -gt $before ]] && break
  done
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
  sleep 2
}

for port in $ports; do
  run "$port" "http://localhost:$port/?scenario=empty&$query"
  for backend in ${BACKENDS:-webgpu webgl}; do
    for scenario in ${SCENARIOS:-pitch0 pitch60 terrain globe}; do
      run "$port" "http://localhost:$port/?backend=$backend&scenario=$scenario&$query"
    done
  done
done
