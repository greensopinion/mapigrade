#!/usr/bin/env bash
# Runs one aligned pan (align=1) in Chrome, Safari or Firefox, records the
# Mac's display while it runs (record_pan.sh), and appends the page's lines
# and an ALIGN_RESULT line from align.py to <report file>. Needs ffmpeg and
# Python with numpy (PYTHON). The pan lasts 10 s.
#
#   tool/web/align.sh chrome|safari|firefox <report file> <port> [<query>] <work directory>
set -uo pipefail
cd "$(dirname "$0")/../.."
browser="$1"
report="$2"
PORTS="$3"
query="$4"
work="$5"
python="${PYTHON:-python3}"
mkdir -p "$work"
video="$work/align.mkv"
source tool/web/servers.sh
start_servers
nonce="$RANDOM$RANDOM"
url="http://localhost:$PORTS/?$query&align=1&seconds=10&hz=${HZ:-120}&nonce=$nonce"

count() { grep -sE "^$PORTS (WEB_BENCHMARK_RESULT|web benchmark: failed)" "$report" | wc -l; }
before=$(count)
tool/web/record_pan.sh "$report" "$video" 10 &
recorder=$!
case "$browser" in
  chrome)
    node tool/web/chrome_run.mjs "$url" --timeout=300 >/dev/null &
    pid=$!
    ;;
  safari)
    open -a Safari "$url"
    ;;
  firefox)
    /Applications/Firefox.app/Contents/MacOS/firefox -no-remote \
      -profile "$(tool/web/firefox_profile.sh "$work/profiles")" -new-window "$url" >/dev/null 2>&1 &
    pid=$!
    # Firefox stops drawing a window that another window covers.
    sleep 3
    osascript -e "tell application \"System Events\" to set frontmost of (first process whose unix id is $pid) to true" >/dev/null 2>&1
    ;;
esac
for _ in $(seq 1 300); do
  sleep 1
  [[ $(count) -gt $before ]] && break
done
sleep 1
if [[ "$browser" == chrome ]]; then
  # chrome_run.mjs quits Chrome after the result line.
  wait "$pid"
elif [[ "$browser" == safari ]]; then
  osascript -e 'with timeout of 20 seconds' \
    -e "tell application \"Safari\" to close (every tab of every window whose URL contains \"nonce=$nonce\")" \
    -e 'end timeout' >/dev/null 2>&1
else
  kill "$pid" 2>/dev/null
  wait "$pid" 2>/dev/null
fi
wait "$recorder"
if [[ -f "$video" ]]; then
  "$python" -I tool/web/align.py "$video" | while IFS= read -r line; do
    printf '%s %s %s %s\n' "$PORTS" "$browser" "$query" "$line"
  done >>"$report"
  rm -f "$video"
fi
