# Sourced by the run and align scripts: starts the benchmark's servers, one
# per renderer, that append the pages' reports to $report, and stops them on
# exit. 8080 serves CanvasKit, 8081 skwasm, and 8082 skwasm on a cross-origin
# isolated page. PORTS selects some of them, for example PORTS=8080.
ports="${PORTS:-8080 8081 8082}"
server_pids=()
start_servers() {
  local port dir args
  for port in $ports; do
    case "$port" in
      8080) dir=build/web-canvaskit; args=() ;;
      8081) dir=build/web-skwasm; args=() ;;
      8082) dir=build/web-skwasm; args=(--isolated) ;;
      *) echo "unknown port $port" >&2; exit 1 ;;
    esac
    python3 -I tool/web/serve.py "$dir" "$port" ${args[@]+"${args[@]}"} "--report=$report" >/dev/null 2>&1 &
    server_pids+=($!)
  done
  trap 'kill "${server_pids[@]}" 2>/dev/null' EXIT
  sleep 1
}
