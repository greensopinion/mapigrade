#!/usr/bin/env bash
# Downloads the MapLibre Native FFI tarballs that the package uses, and their
# SHA256SUMS, from MAPLIBRE_FFI_ASSETS_URL in
# packages/mapigrade/maplibre_ffi.lock (design D106 of the publish-readiness
# change). For a release pin it writes them into
# third_party/maplibre-native-ffi-release/<MAPLIBRE_FFI_VERSION>/, and for a
# hosted pin into third_party/maplibre-native-ffi-release/<MAPLIBRE_FFI_HOSTED_TAG>/:
# a hosted build has the asset names of a release (design D270 of the
# hosted-ffi-builds change). It checks every tarball against SHA256SUMS, and
# skips a file that is already present and, for a tarball, matches SHA256SUMS.
#
#   scripts/fetch_ffi_release.sh
#   scripts/fetch_ffi_release.sh unstable-native-snapshot
#
# An upstream release tag as argument fetches that release into
# third_party/maplibre-native-ffi-release/<tag>/ in place of the pinned
# version. Stage 0 of the change uses it for unstable-native-snapshot, whose
# assets upstream replaces: delete the directory to fetch a newer snapshot.
#
# The tarballs are maplibre-native-c-<preset>.tar.gz for the presets in
# MAPLIBRE_FFI_PINNED_PRESETS. The script also
# downloads the release's MaplibreNativeC.xcframework.zip and unpacks it into
# MaplibreNativeC.xcframework/ next to the tarballs, for the native tests in
# packages/mapigrade/test/native/ (design D186 of the
# adopt-ffi-core-executor change). The script fails and names the file when one
# doesn't match SHA256SUMS; delete the file and run the script again to
# download it again.
#
# Release tags are v<version> since 0.202610.2; earlier ones were
# core/v<version>.
#
# Requires: curl, shasum and unzip.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../packages/mapigrade/maplibre_ffi.lock
source "$repo_root/packages/mapigrade/maplibre_ffi.lock"

if [[ $# -gt 0 ]]; then
  release_name=$1
  release_url="https://github.com/maplibre/maplibre-native-ffi/releases/download/$1"
elif [[ "$MAPLIBRE_FFI_PIN" == hosted ]]; then
  release_name=$MAPLIBRE_FFI_HOSTED_TAG
  release_url=$MAPLIBRE_FFI_ASSETS_URL
else
  release_name=$MAPLIBRE_FFI_VERSION
  release_url=$MAPLIBRE_FFI_ASSETS_URL
fi
release_dir="$repo_root/third_party/maplibre-native-ffi-release/$release_name"

read -r -a presets <<< "$MAPLIBRE_FFI_PINNED_PRESETS"

# Downloads a release asset to $release_dir/$1, through a temporary file, so
# that an interrupted download leaves no file behind.
download() {
  local name=$1
  echo "Downloading $name"
  curl --fail --silent --show-error --location --retry 3 \
    --output "$release_dir/$name.part" "$release_url/$name"
  mv "$release_dir/$name.part" "$release_dir/$name"
}

# Prints the SHA256SUMS entry for a file, or fails if there is none.
expected_sum() {
  local name=$1 sum
  sum=$(awk -v name="$name" '$2 == name || $2 == "*" name { print $1 }' "$release_dir/SHA256SUMS")
  if [[ -z "$sum" ]]; then
    echo "SHA256SUMS of $release_name has no entry for $name" >&2
    exit 1
  fi
  echo "$sum"
}

actual_sum() {
  shasum -a 256 "$release_dir/$1" | awk '{ print $1 }'
}

mkdir -p "$release_dir"
if [[ ! -f "$release_dir/SHA256SUMS" ]]; then
  download SHA256SUMS
fi

for preset in "${presets[@]}"; do
  name="maplibre-native-c-$preset.tar.gz"
  expected=$(expected_sum "$name")
  if [[ ! -f "$release_dir/$name" ]]; then
    download "$name"
  fi
  if [[ "$(actual_sum "$name")" != "$expected" ]]; then
    echo "$release_dir/$name doesn't match SHA256SUMS of $release_name" >&2
    exit 1
  fi
  echo "Checked $name"
done

# The release's framework, unpacked for the native tests.
name=MaplibreNativeC.xcframework.zip
expected=$(expected_sum "$name")
if [[ ! -f "$release_dir/$name" ]]; then
  download "$name"
fi
if [[ "$(actual_sum "$name")" != "$expected" ]]; then
  echo "$release_dir/$name doesn't match SHA256SUMS of $release_name" >&2
  exit 1
fi
echo "Checked $name"
rm -rf "$release_dir/MaplibreNativeC.xcframework"
unzip -q "$release_dir/$name" -d "$release_dir"
echo "Unpacked MaplibreNativeC.xcframework into $release_dir"
