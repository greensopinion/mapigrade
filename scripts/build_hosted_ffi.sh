#!/usr/bin/env bash
# Makes a hosted build of the MapLibre Native FFI (design D270 and D271 of the
# hosted-ffi-builds change): the artifacts that an upstream release at the same
# commit has for the platforms that mapigrade uses, built at MAPLIBRE_FFI_REPO
# and MAPLIBRE_FFI_COMMIT of packages/mapigrade/maplibre_ffi.lock with the
# FFI's own preset lists and tasks, checked with scripts/check_ffi_artifacts.sh,
# and written as the assets of a GitHub prerelease of greensopinion/mapigrade:
#
#   <out>/assets/MaplibreNativeC.xcframework.zip
#   <out>/assets/maplibre-native-c-<preset>.tar.gz   one per preset
#   <out>/assets/maplibre-native-ffi-web-<backend>.tar.gz   webgpu and webgl
#   <out>/assets/SHA256SUMS
#   <out>/assets/ffi-build.json
#   <out>/release-notes.md
#
#   scripts/build_hosted_ffi.sh
#   scripts/build_hosted_ffi.sh --tag maplibre-native-ffi-0023712-2
#
# The presets are those that the FFI's release combines into its xcframework
# and its Android runtime: `python3 -m tools.ci.plan --package-inputs
# apple-xcframework` and `--package-inputs android-multi` at the pinned commit.
# Each is built and archived with `mise run package-native <preset>`, and the
# xcframework zip is `mise run package-xcframework`. The script then signs each
# framework of the xcframework ad hoc, because an iPhone refuses to install an
# application that embeds a framework whose signature's identifier isn't the
# bundle identifier; upstream signs with its Apple certificate instead.
#
# The browser archives (design D452 of the add-web-map change) contain, for
# the presets web-wasm32-webgpu and web-wasm32-webgl built with `mise -E web
# run //bindings/typescript:build <preset>`, the files of the preset's npm
# runtime package (bindings/typescript/scripts/pack.ts), its licenses/, and
# binding.js, the binding's browser entry bundled into one ES module with
# `deno bundle`. Upstream releases have these files in npm packages instead
# (scripts/fetch_web_ffi.sh).
#
# We haven't run this script for an FFI commit with the API of 0.202612.3 or
# later.
#
# The tag is maplibre-native-ffi-<short commit> unless --tag names another, as
# for a rebuild of a commit whose tag exists. <out> is
# third_party/maplibre-native-ffi-hosted/<tag>/, and the script writes nothing
# there unless every check passes. Upload the files in <out>/assets/ to the
# prerelease <tag>, and then run scripts/pin_ffi.sh hosted <tag>.
#
# Requires: what scripts/build_maplibre_ffi.sh and
# scripts/check_ffi_artifacts.sh require, Xcode with the macOS, iOS, tvOS and
# visionOS SDKs, gh (to refuse a tag that exists), and LLVM's own clang and
# llvm-ar for the browser presets, which Apple's clang can't build: the script
# uses Homebrew's llvm unless CC_wasm32_unknown_unknown and
# AR_wasm32_unknown_unknown name others.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../packages/mapigrade/maplibre_ffi.lock
source "$repo_root/packages/mapigrade/maplibre_ffi.lock"
hosted_repo=greensopinion/mapigrade
src_dir="$repo_root/third_party/maplibre-native-ffi-src"
dist_dir="$src_dir/build/packages/native/dist"

tag="maplibre-native-ffi-${MAPLIBRE_FFI_COMMIT:0:7}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --tag) tag="$2"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

if gh release view "$tag" --repo "$hosted_repo" >/dev/null 2>&1; then
  echo "$hosted_repo already has the release $tag, whose assets must not be replaced; pass --tag $tag-2 (or the next free suffix)" >&2
  exit 1
fi
out_dir="$repo_root/third_party/maplibre-native-ffi-hosted/$tag"

"$repo_root/scripts/build_maplibre_ffi.sh" --checkout-only
cd "$src_dir"
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"

# The FFI's package check runs readelf on the Android libraries, which macOS
# doesn't have; the NDK's llvm-readelf takes the same options.
tools_dir="$(mktemp -d)"
llvm_bin="$(ls -d "$ANDROID_HOME"/ndk/*/toolchains/llvm/prebuilt/*/bin 2>/dev/null | sort -V | tail -1)"
if [[ -z "$llvm_bin" ]]; then
  echo "no Android NDK under $ANDROID_HOME/ndk" >&2
  exit 1
fi
ln -s "$llvm_bin/llvm-readelf" "$tools_dir/readelf"
export PATH="$tools_dir:$PATH"

# The FFI's .config/mise.web.toml leaves the C compiler and archiver for
# wasm32-unknown-unknown to the developer on macOS. With Apple's ranlib, the
# browser module's archive has no symbol index, and its link fails.
if [[ -z "${CC_wasm32_unknown_unknown:-}" || -z "${AR_wasm32_unknown_unknown:-}" ]]; then
  llvm_prefix="$(brew --prefix llvm 2>/dev/null || true)"
  if [[ ! -x "$llvm_prefix/bin/clang" || ! -x "$llvm_prefix/bin/llvm-ar" ]]; then
    echo "the browser presets need LLVM's clang and llvm-ar: install Homebrew's llvm, or set CC_wasm32_unknown_unknown and AR_wasm32_unknown_unknown" >&2
    exit 1
  fi
  export CC_wasm32_unknown_unknown="${CC_wasm32_unknown_unknown:-$llvm_prefix/bin/clang}"
  export AR_wasm32_unknown_unknown="${AR_wasm32_unknown_unknown:-$llvm_prefix/bin/llvm-ar}"
fi

apple_presets="$(python3 -m tools.ci.plan --package-inputs apple-xcframework | tr '\n' ' ' | sed 's/ $//')"
android_presets="$(python3 -m tools.ci.plan --package-inputs android-multi | tr '\n' ' ' | sed 's/ $//')"
read -r -a presets <<< "$apple_presets $android_presets"
echo "Presets: ${presets[*]}"

rm -rf "$dist_dir"
for preset in "${presets[@]}"; do
  start=$(date +%s)
  if [[ "$preset" == android-* ]]; then
    mise -E android run package-native "$preset"
  else
    mise run package-native "$preset"
  fi
  echo "Packaged $preset in $(( $(date +%s) - start )) s"
done

# The build checks out the submodule; a stale or edited checkout would build
# another mln-rs than the FFI commit records.
mln_rs_commit="$(git -C "$src_dir" ls-tree "$MAPLIBRE_FFI_COMMIT" third_party/mln-rs | awk '{print $3}')"
built_mln_rs="$(git -C "$src_dir/third_party/mln-rs" rev-parse HEAD)"
if [[ "$built_mln_rs" != "$mln_rs_commit" ]]; then
  echo "the build used mln-rs $built_mln_rs, but $MAPLIBRE_FFI_COMMIT records mln-rs $mln_rs_commit" >&2
  exit 1
fi

mise run package-xcframework "$dist_dir"

web_backends=(webgpu webgl)
web_dir="$(mktemp -d)"
for backend in "${web_backends[@]}"; do
  preset="web-wasm32-$backend"
  start=$(date +%s)
  mise -E web run //bindings/typescript:build "$preset"
  install="$src_dir/bindings/typescript/native/build/$preset/install"
  package="$web_dir/maplibre-native-ffi-web-$backend"
  mkdir -p "$package"
  for file in maplibre_native_ffi.js maplibre_native_ffi_bg.wasm snippets \
      mln_web_shaper.js mln_web_shaper_bg.wasm licenses; do
    if [[ ! -e "$install/$file" ]]; then
      echo "the build of $preset wrote no $install/$file" >&2
      exit 1
    fi
    cp -R "$install/$file" "$package/"
  done
  (cd "$src_dir/bindings/typescript" && mise exec -- deno bundle --quiet --platform browser \
    --format esm -o "$package/binding.js" src/browser.ts)
  echo "Packaged $preset in $(( $(date +%s) - start )) s"
done

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/assets" "$stage/unpacked"

failed=false
for preset in "${presets[@]}"; do
  tarball="$dist_dir/maplibre-native-c-$preset.tar.gz"
  if [[ ! -f "$tarball" ]]; then
    echo "the FFI's packaging wrote no $tarball" >&2
    exit 1
  fi
  tar -xzf "$tarball" -C "$stage/unpacked"
  if ! "$repo_root/scripts/check_ffi_artifacts.sh" "$stage/unpacked/maplibre-native-c-$preset"; then
    failed=true
  fi
  cp "$tarball" "$stage/assets/"
done
if [[ "$failed" == true ]]; then
  echo "A check failed; no asset was written" >&2
  exit 1
fi

# Signs every framework of the xcframework ad hoc, and zips it as
# package-xcframework does, with MaplibreNativeC.xcframework/ at the top level
# and without extended attributes.
mkdir -p "$stage/xcframework"
ditto -x -k "$dist_dir/MaplibreNativeC.xcframework.zip" "$stage/xcframework"
for framework in "$stage"/xcframework/MaplibreNativeC.xcframework/*/MaplibreNativeC.framework; do
  codesign --force --sign - "$framework"
done
ditto -c -k --norsrc --noextattr --noacl --keepParent \
  "$stage/xcframework/MaplibreNativeC.xcframework" "$stage/assets/MaplibreNativeC.xcframework.zip"

for backend in "${web_backends[@]}"; do
  COPYFILE_DISABLE=1 tar -czf "$stage/assets/maplibre-native-ffi-web-$backend.tar.gz" \
    -C "$web_dir" "maplibre-native-ffi-web-$backend"
done
rm -rf "$web_dir"

repository="${MAPLIBRE_FFI_REPO%.git}"
built_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 -I - "$stage/assets/ffi-build.json" "$tag" "$repository" "$MAPLIBRE_FFI_COMMIT" \
  "$mln_rs_commit" "$built_at" "$apple_presets" "$android_presets" "${web_backends[*]}" <<'EOF'
import json, sys
path, tag, repository, commit, mln_rs, built_at, apple, android, web = sys.argv[1:]
json.dump({
    "tag": tag,
    "repository": repository,
    "commit": commit,
    "mlnRsCommit": mln_rs,
    "applePresets": apple.split(),
    "androidPresets": android.split(),
    "webBackends": web.split(),
    "builtAt": built_at,
}, open(path, "w"), indent=2)
open(path, "a").write("\n")
EOF

(cd "$stage/assets" && shasum -a 256 MaplibreNativeC.xcframework.zip maplibre-native-c-*.tar.gz \
  maplibre-native-ffi-web-*.tar.gz ffi-build.json > SHA256SUMS)

cat > "$stage/release-notes.md" <<EOF
MapLibre Native FFI built from [\`${MAPLIBRE_FFI_COMMIT:0:7}\`]($repository/commit/$MAPLIBRE_FFI_COMMIT) of $repository, with mln-rs [\`${mln_rs_commit:0:7}\`](https://github.com/maplibre/mln-rs/commit/$mln_rs_commit).

This is not an official MapLibre release.
EOF

rm -rf "$stage/unpacked" "$stage/xcframework"
rm -rf "$out_dir"
mkdir -p "$(dirname "$out_dir")"
mv "$stage" "$out_dir"
trap - EXIT
chmod 755 "$out_dir"

echo "Wrote the hosted build $tag into $out_dir:"
cat "$out_dir/assets/SHA256SUMS"
echo
echo "Create the prerelease $tag of $hosted_repo with the notes in $out_dir/release-notes.md,"
echo "upload the files in $out_dir/assets/, and run scripts/pin_ffi.sh hosted $tag"
