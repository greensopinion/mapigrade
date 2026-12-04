#!/usr/bin/env bash
# Clones MapLibre Native FFI at the commit in
# packages/mapigrade/maplibre_ffi.lock, builds the presets listed in the
# lock file (or the ones given as arguments) with the FFI's own mise tasks, and
# installs each into third_party/maplibre-native-ffi/<preset>/. It combines the
# MaplibreNativeC.framework that the install of every Apple preset creates into
# third_party/maplibre-native-ffi/MaplibreNativeC.xcframework, which
# darwin/mapigrade/Package.swift uses, and deletes Swift Package
# Manager's manifest cache so that the next build does. Android builds use the
# install of each Android preset through the Gradle property mapigrade.ffiDir.
#
#   scripts/build_maplibre_ffi.sh                  # all presets
#   scripts/build_maplibre_ffi.sh ios-arm64        # one preset; the xcframework
#                                                  # keeps the other installed
#                                                  # slices
#   scripts/build_maplibre_ffi.sh android-arm64    # one Android preset; the
#                                                  # xcframework is unchanged
#   scripts/build_maplibre_ffi.sh --checkout-only  # check out the pinned commit
#                                                  # and install the FFI's tools;
#                                                  # scripts/build_hosted_ffi.sh
#                                                  # builds from there
#
# MAPLIBRE_FFI_REPO may be a fork, such as greensopinion/maplibre-native-ffi,
# whose commit no upstream branch contains: the script fetches the commit from
# that URL, whatever the checkout's origin is. Each install's BUILD_INFO states
# the FFI commit, the preset and the mln-rs commit that the build used (design
# D275 of the hosted-ffi-builds change). The script fails when that mln-rs
# commit differs from the one the FFI commit records, or from
# MAPLIBRE_MLN_RS_COMMIT when the lock sets it.
#
# Requires: git, Xcode with the macOS and iOS SDKs, and mise
# (https://mise.jdx.dev). The script trusts the FFI checkout's mise
# configuration and installs the tools it pins, including Rust, CMake and Ninja.
# Android presets also require the Android SDK (ANDROID_HOME, or
# ~/Library/Android/sdk); the FFI's build installs the NDK and CMake versions it
# pins into that SDK.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../packages/mapigrade/maplibre_ffi.lock
source "$repo_root/packages/mapigrade/maplibre_ffi.lock"

src_dir="$repo_root/third_party/maplibre-native-ffi-src"
out_dir="$repo_root/third_party/maplibre-native-ffi"
fw_name=MaplibreNativeC

checkout_only=false
if [[ ${1:-} == --checkout-only ]]; then
  checkout_only=true
  shift
fi

read -r -a all_presets <<< "$MAPLIBRE_FFI_PRESETS"
read -r -a android_presets <<< "$MAPLIBRE_FFI_ANDROID_PRESETS"
if [[ "$checkout_only" == true ]]; then
  presets=()
elif [[ $# -gt 0 ]]; then
  presets=("$@")
else
  presets=("${all_presets[@]}" "${android_presets[@]}")
fi
build_apple=false
build_android=false
for preset in ${presets[@]+"${presets[@]}"}; do
  if [[ " ${all_presets[*]} " == *" $preset "* ]]; then
    build_apple=true
  elif [[ " ${android_presets[*]} " == *" $preset "* ]]; then
    build_android=true
  else
    echo "unknown preset: $preset (expected one of: ${all_presets[*]} ${android_presets[*]})" >&2
    exit 1
  fi
done

if [[ ! -d "$src_dir/.git" ]]; then
  git clone "$MAPLIBRE_FFI_REPO" "$src_dir"
fi
if ! git -C "$src_dir" cat-file -e "$MAPLIBRE_FFI_COMMIT^{commit}" 2>/dev/null; then
  if ! git -C "$src_dir" fetch --quiet "$MAPLIBRE_FFI_REPO" "$MAPLIBRE_FFI_COMMIT"; then
    echo "can't fetch $MAPLIBRE_FFI_COMMIT from $MAPLIBRE_FFI_REPO" >&2
    exit 1
  fi
fi
git -C "$src_dir" checkout --quiet --detach "$MAPLIBRE_FFI_COMMIT"
recorded_mln_rs="$(git -C "$src_dir" ls-tree "$MAPLIBRE_FFI_COMMIT" third_party/mln-rs | awk '{print $3}')"
if [[ -n "${MAPLIBRE_MLN_RS_COMMIT:-}" && "$MAPLIBRE_MLN_RS_COMMIT" != "$recorded_mln_rs" ]]; then
  echo "the lock's MAPLIBRE_MLN_RS_COMMIT is $MAPLIBRE_MLN_RS_COMMIT, but $MAPLIBRE_FFI_COMMIT records mln-rs $recorded_mln_rs" >&2
  exit 1
fi

# The FFI's tasks sync its submodules (mln-rs and the headers it needs) and
# apply its patches to them before each build. Its bootstrap also installs
# Homebrew packages for bindings that this build doesn't use, so only the tools
# are installed.
cd "$src_dir"
mise trust --quiet "$src_dir/.config/mise.toml"
mise bootstrap --yes --only tools
if [[ "$checkout_only" == true ]]; then
  echo "Checked out $MAPLIBRE_FFI_COMMIT in $src_dir"
  exit 0
fi
if [[ "$build_android" == true ]]; then
  export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
fi

for preset in "${presets[@]}"; do
  start=$(date +%s)
  if [[ "$preset" == android-* ]]; then
    mise -E android run build "$preset"
  else
    mise run build "$preset"
  fi
  end=$(date +%s)

  # The build checks out the submodule; a stale or edited checkout would build
  # another mln-rs than the FFI commit records.
  built_mln_rs="$(git -C "$src_dir/third_party/mln-rs" rev-parse HEAD)"
  if [[ "$built_mln_rs" != "$recorded_mln_rs" ]]; then
    echo "$preset built mln-rs $built_mln_rs, but $MAPLIBRE_FFI_COMMIT records mln-rs $recorded_mln_rs" >&2
    exit 1
  fi

  rm -rf "${out_dir:?}/$preset"
  mkdir -p "$out_dir/$preset"
  cp -R "$src_dir/build/$preset/install/." "$out_dir/$preset/"
  # The FFI's build signs only the framework's binary, so the signature's
  # identifier isn't the bundle identifier, and an iPhone refuses to install
  # an app that embeds it. Signing the bundle gives it the bundle identifier.
  if [[ -d "$out_dir/$preset/Frameworks/$fw_name.framework" ]]; then
    codesign --force --sign - "$out_dir/$preset/Frameworks/$fw_name.framework"
  fi
  printf '%s %s %s\n' "$MAPLIBRE_FFI_COMMIT" "$preset" "$built_mln_rs" > "$out_dir/$preset/BUILD_INFO"
  echo "Built $preset at $MAPLIBRE_FFI_COMMIT in $((end - start)) s"
  for lib in "$out_dir/$preset"/lib/libmaplibre-native-c.{dylib,so}; do
    if [[ -e "$lib" ]]; then
      ls -l "$lib"
    fi
  done
done

if [[ "$build_apple" != true ]]; then
  exit 0
fi

built_at_pin() {
  [[ "$(cut -d' ' -f1,2 "$out_dir/$1/BUILD_INFO" 2>/dev/null)" == "$MAPLIBRE_FFI_COMMIT $1" ]]
}

# An xcframework has one slice per platform, so the two macOS frameworks are
# combined into one universal framework, as the FFI's package-xcframework task
# does for a release.
universal_macos="$out_dir/macos-arm64_x86_64/Frameworks/$fw_name.framework"
rm -rf "$out_dir/macos-arm64_x86_64"
if built_at_pin macos-arm64 && built_at_pin macos-x64; then
  mkdir -p "${universal_macos%/*}"
  cp -R "$out_dir/macos-arm64/Frameworks/$fw_name.framework" "$universal_macos"
  lipo -create "$out_dir/macos-arm64/Frameworks/$fw_name.framework/$fw_name" \
    "$out_dir/macos-x64/Frameworks/$fw_name.framework/$fw_name" \
    -output "$universal_macos/Versions/A/$fw_name"
  codesign --force --sign - "$universal_macos"
fi

# Combines the framework of every installed preset of the pinned commit into
# the xcframework.
fw_args=()
for preset in "${all_presets[@]}"; do
  if ! built_at_pin "$preset"; then
    echo "Not in the xcframework (not built at the pinned commit): $preset" >&2
  elif [[ "$preset" == macos-* && -d "$universal_macos" ]]; then
    if [[ "$preset" == macos-arm64 ]]; then
      fw_args+=(-framework "$universal_macos")
    fi
  else
    fw_args+=(-framework "$out_dir/$preset/Frameworks/$fw_name.framework")
  fi
done
rm -rf "$out_dir/$fw_name.xcframework"
xcodebuild -create-xcframework "${fw_args[@]}" -output "$out_dir/$fw_name.xcframework" >/dev/null
echo "Created $out_dir/$fw_name.xcframework with $(( ${#fw_args[@]} / 2 )) slices"

# Swift Package Manager caches the result of evaluating Package.swift by the
# manifest's contents. Deleting the cache makes the next build evaluate it again
# and find the local build.
rm -f "$HOME"/Library/Caches/org.swift.swiftpm/manifests/manifest.db*
echo "Deleted the Swift Package Manager manifest cache"
