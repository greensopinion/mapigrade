#!/usr/bin/env bash
# Records the Mac's built-in display during the next measured pan: waits
# until <log> gets a new "measured pan" line, then records <seconds> at
# logical resolution, lossless. DISPLAY_DEVICE is the avfoundation index of
# the display (`ffmpeg -f avfoundation -list_devices true -i ""`), 3 by
# default.
#
#   tool/web/record_pan.sh <log or report file> <out.mkv> <seconds> [frame rate]
set -euo pipefail
log="$1"
out="$2"
seconds="$3"
rate="${4:-60}"
device="${DISPLAY_DEVICE:-3}"
before=$(grep -s -c "measured pan" "$log" || true)
deadline=$((SECONDS + 300))
until [[ $(grep -s -c "measured pan" "$log" || true) -gt ${before:-0} ]]; do
  if ((SECONDS > deadline)); then
    echo "record_pan: no measured pan in $log" >&2
    exit 1
  fi
  sleep 0.05
done
ffmpeg -loglevel error -y -f avfoundation -capture_cursor 0 -pixel_format bgr0 \
  -framerate "$rate" -i "$device:none" -t "$seconds" \
  -vf "scale=1512:982:flags=area" -c:v libx264rgb -qp 0 -preset ultrafast "$out"
