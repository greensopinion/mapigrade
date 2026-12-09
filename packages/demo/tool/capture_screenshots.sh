#!/usr/bin/env bash
# Makes the screenshots that the READMEs of mapigrade and flutter_mapigrade
# show: runs each scene of the demo's screenshot mode on macOS and writes one
# JPEG per scene into the package that shows it. It needs no input while it
# runs and no Screen Recording permission.
#
#   packages/demo/tool/capture_screenshots.sh                 every scene
#   packages/demo/tool/capture_screenshots.sh terrain inspect  those scenes
#
# Design: openspec/changes/readme-screenshots/design.md, D375 to D381.
set -euo pipefail

readonly WIDTH=780
readonly HEIGHT=1688
readonly JPEG_QUALITY=80
# Every pub get of an application downloads the files.
readonly MAX_BYTES=600000
# How long one scene may take, in seconds; the demo gives up after 30 s
# without the map at rest.
readonly SCENE_TIMEOUT=60

# Each scene and the package whose README shows it.
readonly SCENES=(
  "pitch-and-markers mapigrade"
  "terrain mapigrade"
  "polylines mapigrade"
  "globe mapigrade"
  "flyover flutter_mapigrade"
  "layer-polylines flutter_mapigrade"
  "inspect flutter_mapigrade"
)

TOOL_DIR=$(cd "$(dirname "$0")" && pwd)
readonly TOOL_DIR
DEMO_DIR=$(cd "$TOOL_DIR/.." && pwd)
readonly DEMO_DIR
REPO_DIR=$(cd "$TOOL_DIR/../../.." && pwd)
readonly REPO_DIR
readonly DEMO_BINARY="$DEMO_DIR/build/macos/Build/Products/Release/mapigrade_demo.app/Contents/MacOS/mapigrade_demo"

work=""

fail() {
  echo "capture_screenshots: $*" >&2
  exit 1
}

cleanup() {
  if [[ -n "$work" ]]; then rm -rf "$work"; fi
}

package_of() {
  local entry
  for entry in "${SCENES[@]}"; do
    if [[ "${entry%% *}" == "$1" ]]; then
      echo "${entry##* }"
      return
    fi
  done
  return 1
}

# Runs the demo for the scene $1 and writes the path of its PNG to stdout.
run_scene() {
  local scene=$1 log="$work/$1.log" pid waited=0
  MAPIGRADE_DEMO_SCREENSHOT="$scene" "$DEMO_BINARY" >"$log" 2>"$work/$scene.err" &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if ((waited >= SCENE_TIMEOUT * 10)); then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      echo "capture_screenshots: $scene: no screenshot within $SCENE_TIMEOUT s" >&2
      return 1
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  if ! wait "$pid"; then
    echo "capture_screenshots: $scene: the demo failed:" >&2
    cat "$work/$scene.err" >&2
    return 1
  fi
  sed -n 's/^screenshot //p' "$log" | tail -1
}

# Converts the PNG $2 of the scene $1 and moves it into its package.
write_scene() {
  local scene=$1 png=$2 package jpeg target width height bytes
  package=$(package_of "$scene")
  jpeg="$work/$scene.jpg"
  target="$REPO_DIR/packages/$package/screenshots/$scene.jpg"
  sips -s format jpeg -s formatOptions "$JPEG_QUALITY" "$png" --out "$jpeg" >/dev/null
  width=$(sips -g pixelWidth "$jpeg" | awk '/pixelWidth/ {print $2}')
  height=$(sips -g pixelHeight "$jpeg" | awk '/pixelHeight/ {print $2}')
  if [[ "$width" != "$WIDTH" || "$height" != "$HEIGHT" ]]; then
    echo "capture_screenshots: $scene: the image is $width x $height, not $WIDTH x $HEIGHT" >&2
    return 1
  fi
  bytes=$(stat -f %z "$jpeg")
  if ((bytes > MAX_BYTES)); then
    echo "capture_screenshots: $scene: the image has $bytes bytes, more than $MAX_BYTES" >&2
    return 1
  fi
  mkdir -p "$(dirname "$target")"
  mv "$jpeg" "$target"
  echo "capture_screenshots: wrote ${target#"$REPO_DIR"/} ($bytes bytes)"
}

main() {
  local scenes=() scene png failed=()
  if (($# > 0)); then
    for scene in "$@"; do
      package_of "$scene" >/dev/null || fail "$scene isn't a scene; the scenes are$(printf ' %s' "${SCENES[@]%% *}")"
      scenes+=("$scene")
    done
  else
    scenes=("${SCENES[@]%% *}")
  fi
  command -v flutter >/dev/null || fail "flutter is missing: install Flutter as CONTRIBUTING.md describes"
  command -v sips >/dev/null || fail "sips is missing: the script runs on macOS"

  work=$(mktemp -d)
  trap cleanup EXIT

  (cd "$DEMO_DIR" && flutter build macos --release)
  [[ -x "$DEMO_BINARY" ]] || fail "the build didn't write $DEMO_BINARY"

  for scene in "${scenes[@]}"; do
    if png=$(run_scene "$scene") && [[ -n "$png" && -f "$png" ]] && write_scene "$scene" "$png"; then
      rm -f "$png"
    else
      failed+=("$scene")
    fi
  done
  if ((${#failed[@]})); then
    fail "these scenes failed, and their files are unchanged:$(printf ' %s' "${failed[@]}")"
  fi
}

main "$@"
