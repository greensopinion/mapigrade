#!/usr/bin/env bash
# Switches packages/mapigrade/maplibre_ffi.lock to an upstream MapLibre Native
# FFI release or to a hosted build (design D269 and D273 of the
# hosted-ffi-builds change), and then writes the xcframework URL and checksum
# into Package.swift (scripts/update_ffi_pins.sh) and the notice files of the
# pinned build into packages/mapigrade/notices/ (scripts/fetch_ffi_release.sh
# and scripts/copy_ffi_notices.sh).
#
#   scripts/pin_ffi.sh release v0.202612.0
#   scripts/pin_ffi.sh hosted maplibre-native-ffi-abc1234
#
# The values come from the release's SHA256SUMS, and for a hosted build from
# its ffi-build.json; the download of every tarball and of the xcframework zip
# is checked against SHA256SUMS. A hosted build that exists already needs no FFI
# build. The script doesn't commit; it prints the files to commit. When a step
# fails, it restores the lock, Package.swift and notices/, names the asset, and
# exits with status 1.
#
# The script writes MAPLIBRE_FFI_PINNED_PRESETS, the presets whose libraries
# applications contain (design D269 of the hosted-ffi-builds change). For a
# hosted build, they are those of its ffi-build.json. For a release, they are
# the tarballs in SHA256SUMS of the presets whose names start with macos-,
# ios-, tvos-, visionos- or android-, and that have no backend suffix, or the
# suffix of the backend that the xcframework (-metal) or the runtime AAR (-egl)
# uses. MAPLIBRE_FFI_PRESETS and MAPLIBRE_FFI_ANDROID_PRESETS, the presets of
# local builds, stay as they are.
#
# PIN_FFI_ASSETS_URL replaces the URL of the hosted build's assets, to pin a
# hosted build from a local server before it's uploaded; don't commit a lock
# made with it.
#
# Requires: curl, shasum, python3, and gh (the mln-rs commit of a release).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
lock="$repo_root/packages/mapigrade/maplibre_ffi.lock"
package_swift="$repo_root/packages/mapigrade/darwin/mapigrade/Package.swift"
notices="$repo_root/packages/mapigrade/notices"

if [[ $# -ne 2 || ( "$1" != release && "$1" != hosted ) ]]; then
  echo "usage: $0 release <tag> | hosted <tag>" >&2
  exit 2
fi
kind=$1
tag=$2
if [[ "$kind" == release ]]; then
  assets_url="https://github.com/maplibre/maplibre-native-ffi/releases/download/$tag"
else
  assets_url="${PIN_FFI_ASSETS_URL:-https://github.com/greensopinion/mapigrade/releases/download/$tag}"
fi

work="$(mktemp -d)"
cp "$lock" "$work/lock.orig"
cp "$package_swift" "$work/Package.swift.orig"
cp -R "$notices" "$work/notices.orig"
restore() {
  cp "$work/lock.orig" "$lock"
  cp "$work/Package.swift.orig" "$package_swift"
  rm -rf "$notices"
  cp -R "$work/notices.orig" "$notices"
}
done=false
cleanup() {
  if [[ "$done" != true ]]; then
    restore
    echo "pin_ffi.sh failed; the lock, Package.swift and notices/ are unchanged" >&2
  fi
  rm -rf "$work"
}
trap cleanup EXIT

download() {
  if ! curl --fail --silent --show-error --location --retry 3 --output "$work/$1" "$assets_url/$1"; then
    echo "can't download $1 of $tag from $assets_url" >&2
    exit 1
  fi
}

sum_of() {
  local sum
  sum=$(awk -v name="$1" '$2 == name || $2 == "*" name { print $1 }' "$work/SHA256SUMS")
  if [[ -z "$sum" ]]; then
    echo "SHA256SUMS of $tag has no entry for $1" >&2
    exit 1
  fi
  echo "$sum"
}

download SHA256SUMS

# shellcheck source=../packages/mapigrade/maplibre_ffi.lock
source "$lock"

if [[ "$kind" == hosted ]]; then
  download ffi-build.json
  if [[ "$(shasum -a 256 "$work/ffi-build.json" | cut -d' ' -f1)" != "$(sum_of ffi-build.json)" ]]; then
    echo "ffi-build.json of $tag doesn't match SHA256SUMS" >&2
    exit 1
  fi
  eval "$(python3 -I - "$work/ffi-build.json" <<'EOF'
import json, shlex, sys
build = json.load(open(sys.argv[1]))
for key, value in [
    ("repo", build["repository"] + ".git"),
    ("commit", build["commit"]),
    ("mln_rs", build["mlnRsCommit"]),
    ("apple_presets", " ".join(build["applePresets"])),
    ("android_presets", " ".join(build["androidPresets"])),
]:
    print(f"{key}={shlex.quote(value)}")
EOF
)"
  pinned_presets="$apple_presets${android_presets:+ $android_presets}"
  version=""
  hosted_tag=$tag
  android_checksums=""
  for preset in $android_presets; do
    android_checksums+="${android_checksums:+ }$preset:$(sum_of "maplibre-native-c-$preset.tar.gz")"
  done
else
  pinned_presets=$(python3 -I - "$work/SHA256SUMS" <<'EOF'
import re, sys
names = [line.split()[-1].lstrip("*") for line in open(sys.argv[1]) if line.strip()]
presets = []
for name in names:
    match = re.fullmatch(r"maplibre-native-c-(.+)\.tar\.gz", name)
    if not match:
        continue
    preset = match[1]
    apple = re.match(r"(macos|ios|tvos|visionos)-", preset)
    if not (apple or preset.startswith("android-")):
        continue
    backend = re.search(r"-(metal|egl|vulkan)$", preset)
    if backend and backend[1] != ("metal" if apple else "egl"):
        continue
    presets.append(preset)
print(" ".join(sorted(presets, key=lambda p: (p.startswith("android-"), p))))
EOF
)
  if [[ -z "$pinned_presets" ]]; then
    echo "SHA256SUMS of $tag lists no Apple or Android tarball" >&2
    exit 1
  fi
  version=${tag#v}
  hosted_tag=""
  android_checksums=""
  repo=https://github.com/maplibre/maplibre-native-ffi.git
  commit=""   # from the release's artifact.json (commit, or gitSha before 0.202611.0), after the download
  mln_rs=""
fi

xcframework_url="$assets_url/MaplibreNativeC.xcframework.zip"
xcframework_checksum=$(sum_of MaplibreNativeC.xcframework.zip)

write_lock() {
  python3 -I - "$lock" "$@" <<'EOF'
import re, sys
path, *pairs = sys.argv[1:]
text = open(path).read()
for pair in pairs:
    key, value = pair.split("=", 1)
    # The lists are in double quotes; every other value is a single word or
    # empty, written bare, because Gradle and the tests read the lines as text.
    if key.endswith("PRESETS") or key.endswith("CHECKSUMS"):
        quoted = '"' + value + '"'
    elif re.fullmatch(r"[A-Za-z0-9._:/@+-]*", value):
        quoted = value
    else:
        sys.exit(f"unexpected value for {key}: {value!r}")
    text, count = re.subn(rf"^{key}=.*$", f"{key}={quoted}".replace("\\", "\\\\"),
                          text, flags=re.M)
    if count != 1:
        sys.exit(f"the lock has {count} lines for {key}, not one")
open(path, "w").write(text)
EOF
}

write_lock \
  "MAPLIBRE_FFI_PIN=$kind" \
  "MAPLIBRE_FFI_VERSION=$version" \
  "MAPLIBRE_FFI_HOSTED_TAG=$hosted_tag" \
  "MAPLIBRE_FFI_ASSETS_URL=$assets_url" \
  "MAPLIBRE_FFI_XCFRAMEWORK_URL=$xcframework_url" \
  "MAPLIBRE_FFI_XCFRAMEWORK_CHECKSUM=$xcframework_checksum" \
  "MAPLIBRE_FFI_ANDROID_CHECKSUMS=$android_checksums" \
  "MAPLIBRE_FFI_REPO=$repo" \
  "MAPLIBRE_FFI_COMMIT=$commit" \
  "MAPLIBRE_MLN_RS_COMMIT=$mln_rs" \
  "MAPLIBRE_FFI_PINNED_PRESETS=$pinned_presets"

# The cached SHA256SUMS of an earlier fetch must equal the one just read.
release_dir="$repo_root/third_party/maplibre-native-ffi-release/${version:-$hosted_tag}"
if [[ -f "$release_dir/SHA256SUMS" ]] && ! cmp -s "$release_dir/SHA256SUMS" "$work/SHA256SUMS"; then
  echo "$release_dir/SHA256SUMS differs from the SHA256SUMS of $tag; delete $release_dir and run again" >&2
  exit 1
fi
"$repo_root/scripts/fetch_ffi_release.sh"

if [[ "$kind" == release ]]; then
  first_preset=${pinned_presets%% *}
  commit=$(tar -xzOf "$release_dir/maplibre-native-c-$first_preset.tar.gz" \
    "maplibre-native-c-$first_preset/share/maplibre-native-c/artifact.json" |
    python3 -I -c 'import json,sys; a = json.load(sys.stdin); print(a.get("commit") or a["gitSha"])')
  # A release from before the mln-rs port has no mln-rs submodule.
  if ! mln_rs=$(gh api "repos/maplibre/maplibre-native-ffi/contents/third_party/mln-rs?ref=$commit" --jq .sha 2>/dev/null); then
    mln_rs=""
  fi
  write_lock "MAPLIBRE_FFI_COMMIT=$commit" "MAPLIBRE_MLN_RS_COMMIT=$mln_rs"
fi

"$repo_root/scripts/update_ffi_pins.sh" >/dev/null
"$repo_root/scripts/copy_ffi_notices.sh" >/dev/null
"$repo_root/scripts/fetch_web_ffi.sh"

done=true
echo "Pinned the MapLibre Native FFI $kind $tag (commit ${commit:0:7}${mln_rs:+, mln-rs ${mln_rs:0:7}})."
echo "Commit these files together:"
(cd "$repo_root" && git status --short -- packages/mapigrade/maplibre_ffi.lock \
  packages/mapigrade/darwin/mapigrade/Package.swift packages/mapigrade/notices)
