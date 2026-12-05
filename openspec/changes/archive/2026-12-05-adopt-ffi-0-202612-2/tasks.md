## 1. Pin the release

- [x] 1.1 Run `scripts/pin_ffi.sh release v0.202612.2`; verify that the lock has `MAPLIBRE_FFI_PIN=release`, `MAPLIBRE_FFI_VERSION=0.202612.2`, `MAPLIBRE_FFI_COMMIT=94468d5ad5f7e7481e0190f885ea7a83cbd98611` and `MAPLIBRE_MLN_RS_COMMIT=91a4796e0ae848fae752d2f274bbd17a883a47ee`, and that `Package.swift` has the release's xcframework URL and checksum. If the script fails on the release's assets, fix its release case only (D349)
- [x] 1.2 Review the diff of `packages/mapigrade/notices/`: for each added or removed notice, state what it covers; verify that `flutter test test/notices` passes in `packages/mapigrade`
- [x] 1.3 Read the runtime AAR `maplibre-native-ffi-runtime-android:0.202612.2`: list its Prefab modules and its `jni/` ABIs, and record them in `docs/packaging.md` (D348)
- [x] 1.4 Change the release-mode dependency in `packages/mapigrade/android/build.gradle.kts` to `maplibre-native-ffi-runtime-android`, and the file's comments and the CMake `find_package` call if 1.3 shows a different module; verify that the hosted mode's code is unchanged in the diff
- [x] 1.5 Run `flutter test` in `packages/mapigrade` and `packages/flutter_mapigrade`; verify that all tests pass, including `the package can be released with its FFI pin` and the hosted cases of `ffi_pins_test.dart`

## 2. Build

- [x] 2.1 Build the native tests against the release's framework and run them; verify that they pass and that `coverage_thresholds.txt` needs no lowering
- [x] 2.2 Build the test harness for macOS without a local FFI build (`flutter build macos`); verify that the build succeeds and the app contains `MaplibreNativeC.framework` of the release
- [x] 2.3 Build the test harness's release APK with `mapigrade.ffiDir` removed for that build only; verify that the build output names FFI 0.202612.2 from Maven Central, and that the APK's `lib/` has `libmaplibre-native-c.so` and `libmapigrade.so` for `arm64-v8a`, `armeabi-v7a` and `x86_64` and nothing for `x86`
- [x] 2.4 From a clean clone of the branch, build the test harness for iOS in release mode and install it on the iPhone 13; verify that it installs, starts and shows the map with a style and tiles. If the installation fails, stop and report (design, Risks)

## 3. Behavior

- [x] 3.1 Run the integration tests on macOS (with `caffeinate`, the test window on top); for each failure decide from the FFI and mln-rs source whether the new behavior is intended (D350), then change the test or stop and report. Verify that every test passes
- [x] 3.2 Run the integration tests on the iPhone 13 with `flutter drive`; same procedure; verify that every test passes, and close the app afterwards
- [x] 3.3 Run the integration tests on an Android emulator and on the Pixel, in parallel, with the release pin's libraries (no `mapigrade.ffiDir`); same procedure; verify that every test passes, and close the app afterwards
- [ ] 3.4 Check the gesture changes by hand in the demo on one touch device: a two-finger press that doesn't move doesn't change the camera, a pinch, a twist and a two-finger tilt work after the slop, a second finger added during a drag keeps panning, and a map in a scrollable still gives a one-finger vertical drag to the scrollable
  - 2026-12-05: skipped by the user. The gesture integration tests, which send synthetic pointers, pass on macOS, the iPhone 13 and the Pixel 4a (5G).
- [x] 3.5 Check `asset://`: a style from a package's asset key and a `pmtiles://asset://` source load on macOS and Android; verify with the existing tests or the demo, and name which
- [x] 3.6 If 3.1 to 3.5 changed a behavior that a requirement states, add the delta spec, remove `skip_specs: true`, and verify with `openspec validate adopt-ffi-0-202612-2 --strict`

## 4. Documents

- [x] 4.1 Update `docs/packaging.md` (the AAR's name, the release pin as the current state, a dated Android release build check from 2.3), `docs/limitations.md` and `docs/releasing.md` where they name `maplibre-native-ffi-runtime-opengl-android` or state the hosted pin as current; verify with `grep -rn "runtime-opengl-android" --exclude-dir=archive .` that only dated history remains
- [x] 4.2 Remove the statement that the prerelease uses a build of the FFI that MapLibre didn't publish from "Supported platforms" in both READMEs; verify that neither README names a hosted build as current
- [x] 4.3 Add the changes that an app observes to `## Unreleased` in both CHANGELOGs, following the changelog rule: the FFI release, each behavior change that 3.1 to 3.5 confirmed, and the source of the Android and Apple libraries
- [x] 4.4 Update item 3 of `docs-local/open-gaps.md`: the release pin is done, and the hosted build script is unverified at commits after `f466a5b` (D349)

## 5. Finish

- [x] 5.1 Run `scripts/consumer_build.sh` locally, or verify after the push that the `consumer-build` workflow passes with the release pin
- [x] 5.2 Run `flutter analyze` and `flutter test` for all four packages and `openspec validate adopt-ffi-0-202612-2 --strict`; verify that all pass
