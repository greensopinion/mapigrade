#!/usr/bin/env bash
# Checks the install of one MapLibre Native FFI preset, as
# scripts/build_maplibre_ffi.sh writes it into third_party/maplibre-native-ffi/,
# before scripts/build_hosted_ffi.sh packages it (design D271 of the
# hosted-ffi-builds change). A hosted asset can't be replaced once something
# references it, so a defect has to be found before the upload.
#
#   scripts/check_ffi_artifacts.sh third_party/maplibre-native-ffi/android-arm64
#   scripts/check_ffi_artifacts.sh third_party/maplibre-native-ffi/ios-arm64
#
# The checks:
# - every function that the FFI's public headers declare is a defined, exported
#   symbol of the library, and the umbrella header includes every header;
# - an Android library depends only on NDK system libraries and is stripped,
#   and a 64-bit one has LOAD segments aligned to at least 16 KB, which Google
#   Play requires; 32-bit Android runs with 4 KB pages only;
# - an Apple framework links only system frameworks and libraries, and imports
#   nothing from libicucore, which App Store Connect refuses (mln-rs #1179).
#
# It prints every failure, naming the library and the symbol, library or
# segment, and exits with status 1 when there is one.
#
# Requires: clang and nm (Xcode), python3, and for Android presets the Android
# NDK (ANDROID_HOME, or ~/Library/Android/sdk).
set -euo pipefail

if [[ $# -ne 1 || ! -d "$1" ]]; then
  echo "usage: $0 <preset install directory>" >&2
  exit 2
fi
install_dir="$(cd "$1" && pwd)"
include_dir="$install_dir/include"
umbrella="$include_dir/maplibre_native_c.h"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

failures=0
fail() {
  echo "FAIL $install_dir: $*" >&2
  failures=$((failures + 1))
}

android_lib="$install_dir/lib/libmaplibre-native-c.so"
apple_fw="$install_dir/Frameworks/MaplibreNativeC.framework"
if [[ -f "$android_lib" ]]; then
  kind=android
  library="$android_lib"
  sdk="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
  llvm_bin="$(ls -d "$sdk"/ndk/*/toolchains/llvm/prebuilt/*/bin 2>/dev/null | sort -V | tail -1)"
  if [[ -z "$llvm_bin" ]]; then
    echo "no Android NDK under $sdk/ndk" >&2
    exit 2
  fi
elif [[ -d "$apple_fw" ]]; then
  kind=apple
  # The binary is at the framework's top level on iOS, and under
  # Versions/Current on macOS, with a symbolic link at the top level.
  library="$(cd "$apple_fw" && pwd -P)/MaplibreNativeC"
  library="$(python3 -I -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$library")"
else
  echo "$install_dir has neither lib/libmaplibre-native-c.so nor Frameworks/MaplibreNativeC.framework" >&2
  exit 2
fi

# --- Exports -----------------------------------------------------------------

# Every header of the public API must be reachable from the umbrella header, so
# that parsing the umbrella header finds every declaration.
clang -x c -M "$umbrella" -I"$include_dir" 2>/dev/null |
  tr ' \\' '\n\n' | sed '/^$/d' |
  python3 -I -c 'import os,sys; [print(os.path.realpath(l.strip())) for l in sys.stdin if l.strip().endswith(".h")]' |
  sort -u > "$work/reached"
find "$include_dir/maplibre_native_c" -name '*.h' -exec python3 -I -c \
  'import os,sys; [print(os.path.realpath(p)) for p in sys.argv[1:]]' {} + |
  sort -u > "$work/headers"
while read -r header; do
  fail "the umbrella header doesn't include ${header#"$include_dir"/}"
done < <(comm -23 "$work/headers" "$work/reached")

clang -Xclang -ast-dump=json -fsyntax-only -x c -I"$include_dir" "$umbrella" > "$work/ast.json"
python3 -I - "$work/ast.json" "$include_dir" > "$work/declared" <<'EOF'
import json, os, sys

ast = json.load(open(sys.argv[1]))
include_dir = os.path.realpath(sys.argv[2]) + os.sep
names = set()
current = None
# Clang states a declaration's file only when it differs from the previous
# declaration's, so the file is tracked across the top-level declarations.
for decl in ast["inner"]:
    loc = decl.get("loc", {})
    file = (loc.get("file") or loc.get("expansionLoc", {}).get("file")
            or loc.get("spellingLoc", {}).get("file"))
    if file:
        current = os.path.realpath(file)
    if (decl.get("kind") == "FunctionDecl" and current
            and current.startswith(include_dir)
            and decl.get("storageClass") != "static"):
        names.add(decl["name"])
print("\n".join(sorted(names)))
EOF
if [[ ! -s "$work/declared" ]]; then
  fail "found no function declarations in $umbrella"
fi

if [[ "$kind" == android ]]; then
  "$llvm_bin/llvm-nm" -D --defined-only "$library" |
    awk '$2 ~ /^[TWi]$/ {print $3}' | sort -u > "$work/exported"
else
  nm -gU "$library" | awk '$2 ~ /^[TW]$/ {sub(/^_/, "", $3); print $3}' | sort -u > "$work/exported"
fi
while read -r name; do
  fail "${library#"$install_dir"/} doesn't export $name, which the headers declare"
done < <(comm -23 "$work/declared" "$work/exported")

# --- Dependencies and layout -------------------------------------------------

if [[ "$kind" == android ]]; then
  # The libraries of the NDK's system: an APK never has to contain them.
  allowed=" libc.so libm.so libdl.so liblog.so libandroid.so libEGL.so libGLESv2.so libGLESv3.so libvulkan.so "
  while read -r needed; do
    if [[ "$allowed" != *" $needed "* ]]; then
      fail "${library#"$install_dir"/} depends on $needed, which isn't an NDK system library"
    fi
  done < <("$llvm_bin/llvm-readelf" -d "$library" | sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p')

  sections="$("$llvm_bin/llvm-readelf" -SW "$library")"
  if [[ "$sections" == *" .symtab "* ]]; then
    fail "${library#"$install_dir"/} isn't stripped (it has a .symtab section)"
  fi
  elf_class="$("$llvm_bin/llvm-readelf" -h "$library" | awk '$1 == "Class:" {print $2}')"
  while read -r align; do
    if [[ "$elf_class" == ELF64 ]] && (( align < 0x4000 )); then
      fail "${library#"$install_dir"/} has a LOAD segment aligned to $(printf '0x%x' "$align"), less than 16 KB"
    fi
  done < <("$llvm_bin/llvm-readelf" -lW "$library" | awk '$1 == "LOAD" {print $NF}')
else
  own_id="$(otool -D "$library" | sed -n 2p)"
  while read -r dep; do
    case "$dep" in
      "$own_id") ;;
      */libicucore*) fail "${library#"$install_dir"/} links $dep" ;;
      /System/Library/*|/usr/lib/*) ;;
      *) fail "${library#"$install_dir"/} links $dep, which isn't a system framework or library" ;;
    esac
  done < <(otool -L "$library" | tail -n +2 | awk '{print $1}')
  while read -r symbol; do
    fail "${library#"$install_dir"/} imports $symbol from libicucore"
  done < <(nm -um "$library" | awk '/\(from libicucore\)/ {print $3}')
fi

if (( failures > 0 )); then
  echo "$failures check(s) failed for $install_dir" >&2
  exit 1
fi
echo "OK $install_dir ($kind): $(wc -l < "$work/declared" | tr -d ' ') declared functions exported"
