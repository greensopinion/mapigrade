#!/usr/bin/env bash
# Puts the browser modules of the pinned MapLibre Native FFI build into
# packages/mapigrade/assets/web/<backend>/ (design D452 of the add-web-map
# change), for the backends webgpu and webgl. With a hosted pin, it downloads
# the browser archives maplibre-native-ffi-web-<backend>.tar.gz of
# MAPLIBRE_FFI_HOSTED_TAG into third_party/maplibre-native-ffi-release/<tag>/,
# checks them against the build's SHA256SUMS, and unpacks them. With a release
# pin, it downloads the release's npm packages from the npm registry into
# third_party/maplibre-native-ffi-release/<version>/, checks them against
# MAPLIBRE_FFI_NPM_INTEGRITY, and writes the same files from them (design D479
# and D481 of the adopt-ffi-0-202612-3 change). It runs neither an npm client
# nor code of the packages. With a hosted build without browser archives, it
# removes packages/mapigrade/assets/web/, and the package has no map on web.
#
#   scripts/fetch_web_ffi.sh
#   scripts/fetch_web_ffi.sh --from third_party/maplibre-native-ffi-hosted/<tag>/assets
#
# --from takes the archives and SHA256SUMS from a directory, such as the
# output of scripts/build_hosted_ffi.sh before its upload, in place of the
# download.
#
# FFI_NPM_REGISTRY replaces the URL of the npm registry, for tests of this
# script.
#
# The notice files of the browser modules go into assets/web/licenses/: a
# notice file that only one backend has, or that both have with the same bytes,
# as it is, and one whose versions differ, such as rust.md, whose crates Cargo
# resolves per backend, as their merge by scripts/merge_notices.py. An HTML
# notice, such as rust-std.html, goes in as its text in a .txt file, which
# scripts/html_notice_to_text.py writes. A web build of an application contains
# both backends.
#
# The script fails, and leaves assets/web/ unchanged, when an archive doesn't
# match its checksum, when the npm package of the binding imports a module of
# another package, or when the versions of a notice file don't merge.
# Git ignores assets/web/; flutter pub publish includes it. Flutter bundles an
# asset directory's files without its subdirectories, so the script writes one
# web-only asset entry per directory of assets/web/ between the BEGIN and END
# browser modules lines of packages/mapigrade/pubspec.yaml, and an empty list
# there when there are no browser modules, and writes whether there are any
# into packages/mapigrade/lib/src/texture/web/browser_modules.dart, which
# Mapigrade.isSupported reads. Commit both files with the pin.
#
# Requires: curl, shasum and python3.
set -euo pipefail

# Writes the asset entries for the directories under assets/web/ into the
# pubspec.
write_asset_entries() {
  python3 -I - "$repo_root/packages/mapigrade" <<'PY'
import os, re, sys
package = sys.argv[1]
web = os.path.join(package, "assets", "web")
dirs = []
for root, subdirs, files in os.walk(web):
    subdirs.sort()
    if files:
        dirs.append(os.path.relpath(root, package) + "/")
entries = "".join(f"    - path: {d}\n      platforms: [web]\n" for d in sorted(dirs))
path = os.path.join(package, "pubspec.yaml")
text = open(path).read()
pattern = re.compile(r"(    # BEGIN browser modules\n).*?(    # END browser modules\n)", re.S)
if not pattern.search(text):
    sys.exit(f"{path} has no BEGIN and END browser modules lines")
open(path, "w").write(pattern.sub(lambda m: m.group(1) + entries + m.group(2), text))
dart = os.path.join(package, "lib", "src", "texture", "web", "browser_modules.dart")
open(dart, "w").write(
    "// Written by scripts/fetch_web_ffi.sh with the asset entries of pubspec.yaml;\n"
    "// commit it with the pin.\n\n"
    "/// Whether the package has the browser modules of its pin.\n"
    f"const browserModulesBundled = {'true' if dirs else 'false'};\n")
PY
}

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../packages/mapigrade/maplibre_ffi.lock
source "$repo_root/packages/mapigrade/maplibre_ffi.lock"
web_dir="$repo_root/packages/mapigrade/assets/web"
backends=(webgpu webgl)

from=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --from) from="$(cd "$2" && pwd)"; shift 2 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done

stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

# Prints the SHA-512 hash of a file as the npm registry states it.
npm_integrity() {
  python3 -I -c 'import base64, hashlib, sys
digest = hashlib.sha512(open(sys.argv[1], "rb").read()).digest()
print("sha512-" + base64.b64encode(digest).decode())' "$1"
}

# Writes the modules and notices of a release pin into $stage/<backend>/.
stage_npm_packages() {
  local registry="${FFI_NPM_REGISTRY:-https://registry.npmjs.org}"
  local binding=@maplibre/native-ffi
  local dir="$repo_root/third_party/maplibre-native-ffi-release/$MAPLIBRE_FFI_VERSION"
  local unpacked="$stage/npm" package base archive expected entry backend
  mkdir -p "$dir" "$unpacked"
  for package in "$binding" "${backends[@]/#/$binding-runtime-}"; do
    expected=""
    for entry in $MAPLIBRE_FFI_NPM_INTEGRITY; do
      if [[ "${entry%%:*}" == "$package" ]]; then expected="${entry#*:}"; fi
    done
    if [[ -z "$expected" ]]; then
      echo "MAPLIBRE_FFI_NPM_INTEGRITY in maplibre_ffi.lock has no hash for $package" >&2
      exit 1
    fi
    base="${package#*/}"
    archive="$dir/$base-$MAPLIBRE_FFI_VERSION.tgz"
    if [[ ! -f "$archive" ]]; then
      echo "Downloading $package $MAPLIBRE_FFI_VERSION"
      curl --fail --silent --show-error --location --retry 3 --output "$archive.part" \
        "$registry/$package/-/$base-$MAPLIBRE_FFI_VERSION.tgz"
      mv "$archive.part" "$archive"
    fi
    if [[ "$(npm_integrity "$archive")" != "$expected" ]]; then
      echo "$package: $archive doesn't match its hash in maplibre_ffi.lock; delete it and run again" >&2
      exit 1
    fi
    mkdir "$unpacked/$base"
    tar -xzf "$archive" -C "$unpacked/$base" --strip-components 1
  done
  for backend in "${backends[@]}"; do
    mkdir "$stage/$backend"
    for entry in maplibre_native_ffi.js maplibre_native_ffi_bg.wasm snippets \
        mln_web_shaper.js mln_web_shaper_bg.wasm licenses; do
      mv "$unpacked/native-ffi-runtime-$backend/$entry" "$stage/$backend/"
    done
    if ! python3 -I "$repo_root/scripts/unpack_npm_binding.py" "$unpacked/native-ffi" "$stage/$backend"; then
      echo "can't take the binding from $binding" >&2
      exit 1
    fi
  done
  rm -rf "$unpacked"
  if [[ -n "$(find "$stage" -name '*.mjs')" ]]; then
    echo "a runtime package of $binding has modules with the extension .mjs" >&2
    exit 1
  fi
}

# Writes the modules and notices of a hosted build into $stage/<backend>/.
stage_browser_archives() {
  local backend name expected
  for backend in "${backends[@]}"; do
    name="maplibre-native-ffi-web-$backend.tar.gz"
    expected="$(expected_sum "$name")"
    if [[ -z "$expected" ]]; then
      echo "SHA256SUMS has no entry for $name" >&2
      exit 1
    fi
    if [[ ! -f "$source_dir/$name" ]]; then
      echo "Downloading $name"
      curl --fail --silent --show-error --location --retry 3 \
        --output "$source_dir/$name.part" "$MAPLIBRE_FFI_ASSETS_URL/$name"
      mv "$source_dir/$name.part" "$source_dir/$name"
    fi
    if [[ "$(shasum -a 256 "$source_dir/$name" | awk '{ print $1 }')" != "$expected" ]]; then
      echo "$source_dir/$name doesn't match SHA256SUMS; delete it and run again" >&2
      exit 1
    fi
    tar -xzf "$source_dir/$name" -C "$stage"
    mv "$stage/maplibre-native-ffi-web-$backend" "$stage/$backend"
  done
}

expected_sum() {
  awk -v name="$1" '$2 == name || $2 == "*" name { print $1 }' "$source_dir/SHA256SUMS"
}

if [[ -n "$from" ]]; then
  source_dir="$from"
elif [[ "$MAPLIBRE_FFI_PIN" == hosted ]]; then
  source_dir="$repo_root/third_party/maplibre-native-ffi-release/$MAPLIBRE_FFI_HOSTED_TAG"
  mkdir -p "$source_dir"
  if [[ ! -f "$source_dir/SHA256SUMS" ]]; then
    curl --fail --silent --show-error --location --retry 3 \
      --output "$source_dir/SHA256SUMS.part" "$MAPLIBRE_FFI_ASSETS_URL/SHA256SUMS"
    mv "$source_dir/SHA256SUMS.part" "$source_dir/SHA256SUMS"
  fi
fi

if [[ "$MAPLIBRE_FFI_PIN" == release && -z "$from" ]]; then
  stage_npm_packages
elif [[ -n "$(expected_sum maplibre-native-ffi-web-webgpu.tar.gz)" ]]; then
  stage_browser_archives
else
  rm -rf "$web_dir"
  write_asset_entries
  echo "The pinned build has no browser archives; removed $web_dir"
  exit 0
fi

mkdir -p "$stage/licenses"
while read -r name; do
  gpu="$stage/webgpu/licenses/$name"
  gl="$stage/webgl/licenses/$name"
  if [[ ! -e "$gl" ]] || { [[ -e "$gpu" ]] && cmp -s "$gpu" "$gl"; }; then
    cp "$gpu" "$stage/licenses/$name"
  elif [[ ! -e "$gpu" ]]; then
    cp "$gl" "$stage/licenses/$name"
  elif ! python3 -I "$repo_root/scripts/merge_notices.py" "web-wasm32-webgpu=$gpu" \
      "web-wasm32-webgl=$gl" > "$stage/licenses/$name"; then
    echo "the versions of the notice file $name of webgpu and webgl don't merge" >&2
    exit 1
  fi
done < <( (cd "$stage/webgpu/licenses" && ls; cd "$stage/webgl/licenses" && ls) | sort -u)
rm -rf "$stage/webgpu/licenses" "$stage/webgl/licenses"
# The license page shows an HTML notice as its text (design D248).
for html in "$stage/licenses"/*.html; do
  [[ -e "$html" ]] || continue
  python3 -I "$repo_root/scripts/html_notice_to_text.py" "$html" > "${html%.html}.txt"
  rm "$html"
done

rm -rf "$web_dir"
mkdir -p "$(dirname "$web_dir")"
mv "$stage" "$web_dir"
trap - EXIT
chmod 755 "$web_dir"
write_asset_entries
# The Chrome unit tests serve the modules from the test directory. Git and pub
# ignore the links, so that flutter pub publish doesn't follow them.
ln -sfn ../../assets/web "$repo_root/packages/mapigrade/test/web/modules"
ln -sfn ../../../mapigrade/assets/web "$repo_root/packages/flutter_mapigrade/test/web/modules"
echo "Unpacked the browser modules into $web_dir"
