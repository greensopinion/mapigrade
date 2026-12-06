#!/usr/bin/env bash
# Builds an application that depends on flutter_mapigrade, with
# flutter_mapigrade and mapigrade as their published archives contain them,
# outside this checkout (design D106 of the publish-readiness change, D233 of
# the split-mapigrade-package change). The workflow consumer-build.yml runs it.
#
#   scripts/consumer_build.sh <work-dir> <platform>...
#
# The platforms are android, ios, macos and web. The script:
#
# 1. Runs `flutter pub publish --dry-run` in packages/mapigrade and
#    packages/flutter_mapigrade, and copies the files that each lists, with
#    symlinks resolved, to <work-dir>/mapigrade and
#    <work-dir>/flutter_mapigrade. Flutter can't write the archive to a file.
# 2. Creates the application <work-dir>/consumer_app with `flutter create`, with
#    a path dependency on the copy of flutter_mapigrade, a dependency override
#    that resolves mapigrade from its copy, the example's other dependencies
#    and its lib/main.dart, and sets the minimum Android SDK and iOS and macOS versions that the package needs.
#    For web it creates a second application, <work-dir>/consumer_web_app,
#    whose lib/main.dart places MapigradeLayer only when
#    MapigradeLayer.isSupported is true, as the package's README shows.
# 3. Builds, per platform: android, a release APK; ios, a simulator build for
#    arm64 and a device build without code signing; macos, a release build and
#    an archive without code signing; web, a build compiled to JavaScript and a
#    build compiled to WebAssembly.
# 4. Checks that the APK's lib/ has libmaplibre-native-c.so and
#    libmapigrade.so for each ABI that the lock's pin provides (arm64-v8a,
#    armeabi-v7a and x86_64 for a release pin, those of the Android archives
#    for a hosted pin), or neither for a hosted pin without Android archives,
#    that the iOS and macOS applications contain MaplibreNativeC.framework and
#    mapigrade.framework, and that the mapigrade.framework of the archived
#    macOS application exports, for each of its architectures, every symbol
#    that the @Native declarations in lib/src/texture/bindings.dart name.
# 5. With a pin that provides Android libraries, checks that R8 shrank the
#    release APK, and that the APK's classes still have each method of
#    MapSurface that the native library looks up and each `external` function
#    that it implements, as android/src/main/cpp/map_texture_android.cpp of
#    the archive states them (design D404 of the fix-android-jni-keep-rules
#    change). A keep rule in the archive's consumer-rules.pro that no longer
#    keeps such a method fails this check.
#
# <work-dir> must be outside the checkout, so that a build that reads a file
# through a path outside the package fails. The script deletes and recreates
# <work-dir>/mapigrade, <work-dir>/flutter_mapigrade, <work-dir>/consumer_app
# and <work-dir>/consumer_web_app.
#
# Requires: flutter, python3, unzip; for android, dexdump of the Android SDK's
# build tools, found through ANDROID_HOME or ANDROID_SDK_ROOT; for ios and
# macos, Xcode.
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <work-dir> <platform>..." >&2
  exit 2
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
package_dir="$repo_root/packages/flutter_mapigrade"
mkdir -p "$1"
work_dir="$(cd "$1" && pwd -P)"
shift
platforms=("$@")

case "$work_dir/" in
  "$(cd "$repo_root" && pwd -P)/"*)
    echo "The work directory $work_dir is inside the checkout" >&2
    exit 2
    ;;
esac
for platform in "${platforms[@]}"; do
  case $platform in
    android | ios | macos | web) ;;
    *)
      echo "Unknown platform $platform; use android, ios, macos or web" >&2
      exit 2
      ;;
  esac
done

app_dir="$work_dir/consumer_app"
web_app_dir="$work_dir/consumer_web_app"
rm -rf "$work_dir/mapigrade" "$work_dir/flutter_mapigrade" "$app_dir" "$web_app_dir"

# 1. The archives. The dry run prints the file list as a tree: each entry is
# indented by four characters per level and ends with its size, and a
# directory has no size.
copy_archive() {
  local package=$1
  local source_dir="$repo_root/packages/$package"
  local archive_dir="$work_dir/$package"
  local dry_run_output="$work_dir/dry_run_$package.txt"
  local file_list="$work_dir/archive_files_$package.txt"
  echo "== Archive of $package"
  (cd "$source_dir" && flutter pub publish --dry-run) > "$dry_run_output" 2>&1 || {
    cat "$dry_run_output"
    echo "flutter pub publish --dry-run failed in packages/$package" >&2
    exit 1
  }
  python3 - "$dry_run_output" > "$file_list" <<'EOF'
import re
import sys

entry = re.compile(r"^((?:│   |    )*)[├└]── (.+?)(?: \((?:<1|\d+) [KMG]?B\))?$")
sized = re.compile(r" \((?:<1|\d+) [KMG]?B\)$")
path = []
for line in open(sys.argv[1], encoding="utf-8"):
    line = line.rstrip("\n")
    match = entry.match(line)
    if not match:
        continue
    depth = len(match.group(1)) // 4
    name = match.group(2)
    del path[depth:]
    path.append(name)
    if sized.search(line):
        print("/".join(path))
EOF
  if [[ ! -s "$file_list" ]]; then
    cat "$dry_run_output"
    echo "The dry run of $package listed no files" >&2
    exit 1
  fi
  while IFS= read -r file; do
    mkdir -p "$archive_dir/$(dirname "$file")"
    cp -L "$source_dir/$file" "$archive_dir/$file"
  done < "$file_list"
  echo "Copied $(wc -l < "$file_list" | tr -d ' ') files to $archive_dir"
  # The package is a member of this repository's workspace, which the copy is
  # not part of.
  sed -i.bak '/^resolution: workspace$/d' "$archive_dir/pubspec.yaml"
  rm "$archive_dir/pubspec.yaml.bak"
}
copy_archive mapigrade
copy_archive flutter_mapigrade

# 2. The application.
echo "== Application"
(cd "$work_dir" && flutter create --org com.example --platforms android,ios,macos consumer_app)
cp "$package_dir/example/lib/main.dart" "$app_dir/lib/main.dart"
rm -f "$app_dir/test/widget_test.dart"
(
  cd "$app_dir"
  flutter pub add 'flutter_mapigrade:{"path":"../flutter_mapigrade"}' \
    'override:mapigrade:{"path":"../mapigrade"}'
  flutter pub add flutter_map:8.3.2 latlong2:^0.10.1 url_launcher:^6.3.3
)
# The minimum versions of the package: iOS 15.0 and macOS 14.3. On Android the
# app keeps Flutter's default minSdk.
sed -i.bak 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*;/IPHONEOS_DEPLOYMENT_TARGET = 15.0;/' \
  "$app_dir/ios/Runner.xcodeproj/project.pbxproj"
sed -i.bak 's/MACOSX_DEPLOYMENT_TARGET = [0-9.]*;/MACOSX_DEPLOYMENT_TARGET = 14.3;/' \
  "$app_dir/macos/Runner.xcodeproj/project.pbxproj"
# The macOS application loads the style and tiles over the network.
for entitlements in DebugProfile Release; do
  /usr/libexec/PlistBuddy -c "Add :com.apple.security.network.client bool true" \
    "$app_dir/macos/Runner/$entitlements.entitlements" 2>/dev/null || true
done
find "$app_dir" -name '*.bak' -delete

if [[ " ${platforms[*]} " == *" web "* ]]; then
  echo "== Web application"
  (cd "$work_dir" && flutter create --org com.example --platforms web consumer_web_app)
  rm -f "$web_app_dir/test/widget_test.dart"
  (
    cd "$web_app_dir"
    flutter pub add 'flutter_mapigrade:{"path":"../flutter_mapigrade"}' \
      'override:mapigrade:{"path":"../mapigrade"}'
    flutter pub add flutter_map:8.3.2 latlong2:^0.10.1
  )
  cat > "$web_app_dir/lib/main.dart" <<'EOF'
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_mapigrade/flutter_mapigrade.dart';
import 'package:latlong2/latlong.dart';

void main() => runApp(
  MaterialApp(
    home: Scaffold(
      body: FlutterMap(
        options: const MapOptions(initialCenter: LatLng(49.25, -123.1)),
        children: [
          if (MapigradeLayer.isSupported)
            MapigradeLayer(style: StyleSource.url('https://tiles.openfreemap.org/styles/liberty'))
          else
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.consumer_web_app',
            ),
        ],
      ),
    ),
  ),
);
EOF
fi

# 3 and 4. The builds and their checks.
failures=()
fail() {
  echo "FAIL: $1" >&2
  failures+=("$1")
}

check_frameworks() {
  local frameworks=$1 app=$2 framework
  for framework in MaplibreNativeC mapigrade; do
    [[ -d "$frameworks/$framework.framework" ]] || fail "$app has no $framework.framework"
  done
}

bindings="$work_dir/mapigrade/lib/src/texture/bindings.dart"
check_exports() {
  local binary=$1 arch symbol exports
  local symbols=()
  read -r -a symbols <<< "$(sed -n "s/.*symbol: '\([A-Za-z0-9_]*\)'.*/\1/p" "$bindings" | tr '\n' ' ')"
  if [[ ${#symbols[@]} -eq 0 || ${#symbols[@]} -ne $(grep -c '@Native' "$bindings") ]]; then
    fail "can't read a symbol name for every @Native declaration in $bindings"
    return
  fi
  if [[ ! -f "$binary" ]]; then
    fail "$binary doesn't exist"
    return
  fi
  local missing=0
  for arch in $(lipo -archs "$binary"); do
    exports=$(nm -gUj -arch "$arch" "$binary")
    for symbol in "${symbols[@]}"; do
      if ! grep -qx "_$symbol" <<< "$exports"; then
        fail "$binary ($arch) doesn't export $symbol"
        missing=$((missing + 1))
      fi
    done
  done
  if [[ $missing -eq 0 ]]; then
    echo "$binary exports the ${#symbols[@]} symbols of the @Native declarations for $(lipo -archs "$binary")"
  fi
}

# R8 can't see the methods that the native library and the Kotlin classes
# agree on by name, so a keep rule that matches nothing removes one without a
# build failure.
check_jni_methods() {
  local apk=$1 mapping=$2 dex_dir="$work_dir/apk-dex" sdk dexdump dex
  if [[ ! -s "$mapping" ]]; then
    fail "R8 did not shrink the APK: $mapping is missing or empty"
    return
  fi
  sdk=${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}
  dexdump=$(find "$sdk/build-tools" -name dexdump -type f 2>/dev/null | sort -V | tail -1)
  if [[ -z "$dexdump" ]]; then
    fail "can't find dexdump: install the Android SDK's build tools and set ANDROID_HOME"
    return
  fi
  rm -rf "$dex_dir"
  mkdir -p "$dex_dir"
  unzip -q "$apk" 'classes*.dex' -d "$dex_dir"
  for dex in "$dex_dir"/classes*.dex; do
    "$dexdump" "$dex"
  done > "$dex_dir/dexdump.txt"
  python3 "$repo_root/scripts/check_jni_methods.py" \
    "$work_dir/mapigrade/android/src/main/cpp/map_texture_android.cpp" \
    "$dex_dir/dexdump.txt" \
    || fail "the APK's classes lack a method that the native library uses, or the check can't read the native source"
}

for platform in "${platforms[@]}"; do
  case $platform in
    android)
      echo "== Android"
      (cd "$app_dir" && flutter build apk --release)
      apk="$app_dir/build/app/outputs/flutter-apk/app-release.apk"
      apk_files=$(unzip -Z1 "$apk")
      # The ABIs that the pin provides (design D274 of the hosted-ffi-builds
      # change): the release AAR's three, the hosted build's Android presets,
      # or none for a hosted build without Android archives, whose package
      # declares no Android plugin.
      (
        # shellcheck source=../packages/mapigrade/maplibre_ffi.lock
        source "$work_dir/mapigrade/maplibre_ffi.lock"
        if [[ "$MAPLIBRE_FFI_PIN" == release ]]; then
          echo arm64-v8a armeabi-v7a x86_64
        else
          for entry in $MAPLIBRE_FFI_ANDROID_CHECKSUMS; do
            case "${entry%%:*}" in
              android-arm64) echo arm64-v8a ;;
              android-arm) echo armeabi-v7a ;;
              android-x64) echo x86_64 ;;
              # Flutter builds no release app for x86, so the APK has no
              # x86 libraries, as with a release pin.
            esac
          done
        fi
      ) > "$work_dir/expected-abis"
      read -r -a expected_abis <<< "$(tr '\n' ' ' < "$work_dir/expected-abis")"
      if [[ ${#expected_abis[@]} -eq 0 ]]; then
        for library in libmaplibre-native-c.so libmapigrade.so; do
          ! grep -q "/$library\$" <<< "$apk_files" \
            || fail "the APK of a hosted pin without Android archives has $library"
        done
      else
        for abi in "${expected_abis[@]}"; do
          for library in libmaplibre-native-c.so libmapigrade.so; do
            grep -qx "lib/$abi/$library" <<< "$apk_files" \
              || fail "the APK has no lib/$abi/$library"
          done
        done
        check_jni_methods "$apk" "$app_dir/build/app/outputs/mapping/release/mapping.txt"
      fi
      ;;
    ios)
      echo "== iOS"
      # The FFI has no x86_64 simulator slice, and no application setting
      # reaches the plugin's package targets, so `flutter build ios --simulator`
      # fails. ARCHS on xcodebuild's command line applies to every target.
      (cd "$app_dir" && flutter build ios --simulator --debug --config-only)
      xcodebuild build -workspace "$app_dir/ios/Runner.xcworkspace" -scheme Runner \
        -configuration Debug -destination 'generic/platform=iOS Simulator' \
        -derivedDataPath "$app_dir/build/ios/simulator-derived-data" ARCHS=arm64
      simulator_app="$app_dir/build/ios/simulator-derived-data/Build/Products/Debug-iphonesimulator/Runner.app"
      check_frameworks "$simulator_app/Frameworks" "the iOS simulator app"
      (cd "$app_dir" && flutter build ios --release --no-codesign)
      check_frameworks "$app_dir/build/ios/iphoneos/Runner.app/Frameworks" "the iOS device app"
      ;;
    macos)
      echo "== macOS"
      (cd "$app_dir" && flutter build macos --release)
      check_frameworks "$app_dir/build/macos/Build/Products/Release/consumer_app.app/Contents/Frameworks" \
        "the macOS app"
      # Archiving strips the application executable, so Dart finds the
      # plugin's functions only if the plugin's framework exports them.
      archive="$app_dir/build/macos/consumer_app.xcarchive"
      xcodebuild archive -workspace "$app_dir/macos/Runner.xcworkspace" -scheme Runner \
        -configuration Release -archivePath "$archive" CODE_SIGNING_ALLOWED=NO
      archived_frameworks="$archive/Products/Applications/consumer_app.app/Contents/Frameworks"
      check_frameworks "$archived_frameworks" "the archived macOS app"
      exports_binary="$archived_frameworks/mapigrade.framework/mapigrade"
      # Without the framework, the plugin's code is in the executable.
      if [[ ! -f "$exports_binary" ]]; then
        exports_binary="$archive/Products/Applications/consumer_app.app/Contents/MacOS/consumer_app"
      fi
      check_exports "$exports_binary"
      ;;
    web)
      echo "== Web"
      (cd "$web_app_dir" && flutter build web)
      (cd "$web_app_dir" && flutter build web --wasm)
      ;;
  esac
done

if [[ ${#failures[@]} -gt 0 ]]; then
  echo "The consumer build failed ${#failures[@]} check(s)" >&2
  exit 1
fi
echo "The consumer build passed for ${platforms[*]}"
