## 1. Pin the release

- [x] 1.1 Create a branch from `origin/main` for this change; verify that `git log origin/main..HEAD` is empty before the first commit
- [x] 1.2 Run `scripts/pin_ffi.sh release v0.202612.5 --accept-npm-age 0.202612.5` (D555, D556); verify that the lock has FFI commit `6df17f1feba0f988db0e3be499d3851315bdd057` and mln-rs commit `7c072e8ce2137bcd3f74143bd044ee8569207009`, and that the three hashes equal those that we checked on 2026-12-16
- [x] 1.3 Review the diff of `packages/mapigrade/notices/` and of `assets/web/licenses/` against 0.202612.3, and state what each added or removed notice covers (at least `hashlink`); verify with `flutter test test/notices`
- [x] 1.4 Check the runtime AAR 0.202612.5 for its Prefab module and its ABIs; verify that `android/build.gradle.kts` needs no change, or change its release mode only
- [x] 1.5 Record the exception for 0.202612.5 and its reason in `docs/ffi-builds.md`, next to the one for 0.202612.3 (D556); verify that the document names both versions and states that a later version waits 21 days or needs the user's decision

## 2. C++ core

- [x] 2.1 Read the header contract of every FFI function and type that `packages/mapigrade/src/` uses, including those whose names stayed, and extend the table in the design's "Context" with each difference that changes our code (D557)
- [x] 2.2 Read the thread contract of `mln_map_pixels_for_lat_lngs`, `mln_map_lat_lngs_for_pixels` and `mln_map_get_location_info`; verify that they allow calls from any thread, or stop and report (D558)
- [x] 2.3 Port `frame_ground.h`, `ProjectForTesting` and the other converter uses to the map's conversion functions (D558); verify with the frame ground tests on Mercator, globe, terrain and at a negative pitch, and with a test that converts from another thread while the map renders
- [x] 2.4 Replace the padding of `map_texture_camera` with the focus, port camera commands and the reported camera to `mln_camera_options.focus` (D559); verify with native tests that a camera with focus (0.5, 0.75) draws its center 200 logical pixels below the middle of an 800-pixel map, and that the frame's camera reports that focus
- [x] 2.5 Turn a fit's padding into the margin and the focus at the middle of what remains (D560); verify with native tests of `FitCommandOf()` and of a fit with uneven padding, whose camera has the focus (0.5, 0.7375) in an 800-pixel map
- [x] 2.6 Read the base momentum and detents from the snapshot after the map's creation completes, and set momentum and detents through `mln_map_set_options` from `half_life_ms`, `glides` and `snap_to_north` (D561, D562); remove `momentum_model` from `map_texture_gesture_options`; verify with unit tests of the conversion for a half-life of 346 and of 0, glides off, and the snap off, and with a native test that the base momentum equals the defaults that the header states
- [x] 2.7 Port the enabled axes and the tap zooms to the release's `mln_gesture_options`; verify with unit tests of `GestureOptionsOf()` for each part on and off
- [x] 2.8 Subscribe to `MLN_RUNTIME_EVENT_MAP_CAMERA_NOTCH` and emit `MAP_TEXTURE_EVENT_NOTCH` (D563); verify with a native test that a twist across north emits one notch event with the bearing axis
- [x] 2.9 Port `ffi_redirect.h`, `ffi_wrappers.*` and the fakes in `packages/mapigrade/test/native/`; verify that all native tests pass and that the coverage meets `coverage_thresholds.txt` without a lower threshold

## 3. Platform targets

- [x] 3.1 Port `MapTextureMetal.mm`; verify with `flutter build macos` and a release build for iOS of the example
- [x] 3.2 Port `map_texture_android.cpp`; verify that the tests of `WindowSwap` pass unchanged, that the test harness's release APK contains `libmaplibre-native-c.so` and `libmapigrade.so` for `arm64-v8a`, `armeabi-v7a` and `x86_64`, and that the build output names FFI 0.202612.5 from Maven Central
- [x] 3.3 Run `dart run mapigrade:android_symbols` for the `arm64-v8a` library of that build, as `docs/ffi-builds.md` describes under "Switch the pin"; verify that it names at least 95% of the code, or stop and report

## 4. Dart and the public API

- [x] 4.1 Replace `MapigradeCamera.padding` with `focus` (D559) in `camera.dart`, `merge`, `==`, `hashCode`, `toString`, the native camera and `frameCameraOf`; verify with unit tests, including the default focus (0.5, 0.5) of a completed camera
- [x] 4.2 Throw an `ArgumentError` naming `focus` from `MapigradeMap` for an initial camera with a focus outside 0 to 1, and complete a camera command with it (D559); verify with widget tests for both, in the form of the `map-widget` scenarios "Focus outside the widget" and "Command with a focus outside the widget"
- [x] 4.3 Pass `half_life_ms` 346 on iOS and macOS and 0 on Android and web in `nativeGestureOptions` (D561); verify with unit tests for each `TargetPlatform` and for web
- [x] 4.4 Play the selection feedback for a bearing notch from the new map event, and remove notches from the gesture result (D563); verify with a unit test of the adapter that the haptic setting still turns the feedback off
- [x] 4.5 Update the API documentation of `MapigradeCamera`, `MapigradeCameraController.fitBounds` and `MapigradeGestures`, including the glides per platform and that a focus is a fraction; verify with `dart doc` without warnings for these members

## 5. Web

- [x] 5.1 Port `binding.dart` to the release's TypeScript API; verify that each extension type member exists in `browser.d.mts` of the package
- [x] 5.2 Port `map_texture_controller_web.dart`: conversions with the map handle (D558), the focus (D559), fits (D560), momentum and detents from the snapshot (D561, D562), and notch events (D563); verify with the Chrome unit tests
- [x] 5.3 Run the unit tests in Chrome, the WebKit and WebGPU backend tests, and `scripts/web_integration_tests.sh`; verify that all pass

## 6. Demo

- [x] 6.1 Give the flyover's follow camera a focus in place of its top padding, and interpolate the focus in `_interpolate`; verify with the demo's tests that the deterministic-camera test compares the focus, and that the rider stays 0.2 of the viewport's height below its middle

## 7. Behavior

- [x] 7.1 Add integration tests to `packages/test_harness/integration_test/` for the new and changed scenarios of the `map-widget` and `map-gestures` specs: focus moves the center, default focus, fit with uneven padding, glide on iOS, glide on Android and slow release; verify that they pass on macOS
- [x] 7.2 Run the integration tests on macOS, the iPhone 13, the Pixel and an Android emulator, in the background and in parallel where they don't share a device; for each failure decide as D564 states; verify that every test passes, and close the apps afterwards
- [ ] 7.3 Check by hand on one touch device in the demo that a pan, a fling, a pinch, a twist across north with the snap on and off, and a tilt behave as before, apart from the glides on Android; record the result
- [ ] 7.4 Check by hand on the iPhone 13 and the Pixel that the selection feedback plays once as a twist crosses north, at the crossing (D563); record the result, or stop and report a noticeable delay

## 8. Measurements

- [x] 8.1 Run the benchmarks of `docs/benchmarks.md` for pitch 0, pitch 60, terrain and globe with the old and the new pin on the Pixel, the iPhone 13 and in the browsers; verify the limits of D565, or stop and report. Done 2026-12-16 on the Mac, the iPhone 13 and the Pixel against the 0.202612.3 values of `docs/benchmarks.md`; every median within 10%. The user skipped the browsers.
- [x] 8.2 Update the results in `docs/benchmarks.md` with the new pin

## 9. Documents

- [x] 9.1 Add the changes that an app observes to `## Unreleased` in both CHANGELOGs: the focus with **BREAKING** and the migration formula, that a focus keeps its fraction after a resize, `fitBounds`'s focus, the glides on Android and web, and the fixes that the proposal lists; verify each entry against the changelog rule
- [x] 9.2 Search the READMEs, `docs/` and the example for `padding` of a camera; verify that no statement describes the removed field

## 10. Finish

- [x] 10.1 Run `flutter analyze` and `flutter test` for all packages, `flutter pub publish --dry-run` for both, and `openspec validate adopt-ffi-0-202612-5 --strict`; verify that all pass. If `--strict` rejects only the length of requirements, ask the user whether to accept the run without it
- [x] 10.2 Run `scripts/consumer_build.sh`, and build the example for iOS in release mode from a clean clone of the branch; verify that both succeed and that the app starts on the iPhone 13
- [x] 10.3 Ask the user before pushing and opening a pull request; verify that every CI workflow passes. PR #118 passed all 16 checks and was merged.
- [ ] 10.4 Ask the user before a run of the device tests on the cloud devices; verify that they pass, or record that the user skipped the run

## Workflow follow-up

- The Epic Ride Weather app moves its follow camera and `screen_clearance.dart` from `MapigradeCamera.padding` to `focus` when it takes the new version.
- Releasing the version is a separate step.
