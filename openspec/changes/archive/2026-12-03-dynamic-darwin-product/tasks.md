## 1. Swift package

- [x] 1.1 In `packages/mapigrade/darwin/mapigrade/Package.swift`, declare the product as `.dynamic` and link Foundation, CoreFoundation, IOSurface, AppKit (macOS), UIKit (iOS), `FlutterMacOS` (macOS) and `Flutter` (iOS) (D303, D304); verify that `flutter build macos --release` and `flutter build ios --release --no-codesign` of `packages/mapigrade/example` succeed after 2.1, and that each app's `Frameworks/` contains `mapigrade.framework` with `otool -hv` reporting `DYLIB`

## 2. Repository applications

- [x] 2.1 Remove `ARCHS = arm64` from the macOS `AppInfo.xcconfig` and `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64` from the iOS `Debug.xcconfig` and `Release.xcconfig` of `packages/mapigrade/example`, `packages/flutter_mapigrade/example`, `packages/test_harness` and `packages/demo` (D305); verify with `grep` that none of the four sets either setting, and that each builds with `flutter build macos --release`
- [x] 2.2 Build `RunnerTests` of each of the four applications for macOS with `xcodebuild build-for-testing`; verify that each succeeds, and set the deployment target on the project wherever a test target fails on the platform version
- [x] 2.3 Run the test harness with `flutter run` and its integration tests with `flutter test integration_test -d <simulator id>` on an iOS simulator; verify that both build for arm64 only (`lipo -archs` on the built `mapigrade.framework`) and that the integration tests pass

## 3. Local FFI build

- [x] 3.1 Add the FFI's `macos-x64` preset to `MAPLIBRE_FFI_PRESETS`, and make `scripts/build_maplibre_ffi.sh` combine the `macos-arm64` and `macos-x64` frameworks with `lipo` into one macOS slice before `xcodebuild -create-xcframework` (D306); verify that a local build has a `macos-arm64_x86_64` slice, and that `flutter build macos --release` of the test harness succeeds with it
- [x] 3.2 Check that the pin tests and `scripts/pin_ffi.sh` accept the new preset list; verify that `flutter test` in `packages/mapigrade` passes

## 4. CI consumer build

- [x] 4.1 In `scripts/consumer_build.sh`, remove `ARCHS = arm64` and `EXCLUDED_ARCHS`, and build the iOS simulator app with `flutter build ios --simulator --debug --config-only` and `xcodebuild` with `ARCHS=arm64` (D305); verify that the script passes locally for `ios` and `macos` and that both apps contain `mapigrade.framework`
- [x] 4.2 Add a macOS archive without code signing to the script, and fail unless the archived `mapigrade.framework` exports every symbol that the `@Native` declarations in `packages/mapigrade/lib/src/texture/bindings.dart` name (D307); verify that the check passes, and that it fails and names the symbol after temporarily reverting the product type to static
- [x] 4.3 Update the comments in `.github/workflows/consumer-build.yml` that describe the builds; verify by reading them against the script

## 5. Verification on devices

- [x] 5.1 Launch the archived macOS consumer application or test harness from its archive; verify that the map appears with the style and tiles loaded
- [x] 5.2 Archive the test harness for iOS with code signing, install it from the archive on the iPhone 13, and terminate it afterwards; verify that the app starts and the map appears
- [x] 5.3 Run the integration tests on macOS and on the iPhone 13 with the dynamic product; verify that they pass

## 6. Documentation

- [x] 6.1 Rewrite "Application settings" in `packages/flutter_mapigrade/README.md`, and add the same section to `packages/mapigrade/README.md`: the macOS deployment target 14.3 on the project, the network client entitlement, and that simulator builds cover the active architecture only; verify that neither README mentions `ARCHS`, `EXCLUDED_ARCHS` or `STRIP_STYLE`
- [x] 6.2 Add CHANGELOG entries to both packages: archived builds no longer need `STRIP_STYLE`; **BREAKING**: remove `ARCHS = arm64`, with the migration; `flutter build ios --simulator` fails, use `flutter run` or `flutter test`; verify each entry against `~/.claude/rules/changelog-entries.md`
- [x] 6.3 Update `docs/packaging.md` (the dynamic framework, the strip paragraph), `docs/limitations.md` (the archived-build section and the arm64 limitation) and `CONTRIBUTING.md` (the local FFI presets and slices); verify that no document still says that applications must set `STRIP_STYLE` or `ARCHS = arm64`
