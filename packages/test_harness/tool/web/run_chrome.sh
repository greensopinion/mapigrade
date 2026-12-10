#!/usr/bin/env bash
# Runs the benchmark matrix in Chrome: for each server (servers.sh), an empty
# page for the display rate, then each backend and scenario. Appends the
# pages' lines to <report file>; tool/web/table.py makes a table of them.
# BACKENDS, SCENARIOS and PORTS select a part of the matrix, SECONDS_PER_PAN
# the length of the pans (30 s by default), and HZ the display rate (120 by
# default), for example SCENARIOS=pitch0 SECONDS_PER_PAN=5 PORTS=8080.
#
#   tool/web/run_chrome.sh <report file>
set -uo pipefail
cd "$(dirname "$0")/../.."
report="$1"
source tool/web/servers.sh
start_servers
query="hz=${HZ:-120}&seconds=${SECONDS_PER_PAN:-30}"
for port in $ports; do
  node tool/web/chrome_run.mjs "http://localhost:$port/?scenario=empty&$query" --timeout=60 >/dev/null
  for backend in ${BACKENDS:-webgpu webgl}; do
    for scenario in ${SCENARIOS:-pitch0 pitch60 terrain globe}; do
      node tool/web/chrome_run.mjs "http://localhost:$port/?backend=$backend&scenario=$scenario&$query" \
        --timeout=300 >/dev/null
    done
  done
done
