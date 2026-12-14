## 1. Browser modules from npm

- [ ] 1.1 Create a branch from `origin/main` for this change; verify that `git log origin/main..HEAD` is empty before the first commit
- [ ] 1.2 Add `MAPLIBRE_FFI_NPM_INTEGRITY` to `packages/mapigrade/maplibre_ffi.lock` with its comment, empty for the hosted pin (D479), and extend `releaseProblems` in `packages/mapigrade/test/ffi_pins_test.dart`: a release pin has one hash for each of the three packages, a hosted pin has none; verify with test cases for a missing hash, an unknown package and a hosted pin with hashes
- [ ] 1.3 Make `scripts/fetch_web_ffi.sh` download and check the npm packages for a release pin, and write the same files as for a hosted pin, with the binding as `binding.js` and its relative imports changed (D479, D481); verify with the hashes of 0.202612.3 that `assets/web/` has the files that the design lists, that no file name ends in `.mjs`, and that no `npm` command is in the script
- [ ] 1.4 Verify the failure cases of 1.3: a changed hash, and a binding with an import that isn't relative, each fail with the package's name and leave `assets/web/` unchanged
- [ ] 1.5 Make `scripts/pin_ffi.sh release` run the five checks of D480, write the hashes, restore every file that `fetch_web_ffi.sh` writes when a step fails, and accept `--accept-npm-age <version>`; verify that the pin of v0.202612.3 fails without the option and states the publication dates
- [ ] 1.6 Verify each check of D480 with a local copy of a package that breaks it: a wrong commit for the attestation, a `postinstall` script, a foreign dependency, and `--accept-npm-age` with another version; verify that `git status` shows no change after each failure
- [ ] 1.7 Verify that `scripts/fetch_web_ffi.sh` with the hosted pin still gives the files it gave before the change

## 2. Pin the release

- [ ] 2.1 Run `scripts/pin_ffi.sh release v0.202612.3 --accept-npm-age 0.202612.3`; verify that the lock has FFI commit `5a5e38e3513ce25c1a4c83c891c8bad0f00eb3c4` and mln-rs commit `ed7821d6aedd9a5d7c55effb317f0b1966f77991`, and that the three hashes equal those that we checked on 2026-12-12
- [ ] 2.2 Review the diff of `packages/mapigrade/notices/` and of `assets/web/licenses/` against the earlier build: state what each added or removed notice covers; verify with `flutter test test/notices`
- [ ] 2.3 Check the runtime AAR 0.202612.3 for its Prefab module and its ABIs; verify that `android/build.gradle.kts` needs no change, or change its release mode only

## 3. C++ core

- [ ] 3.1 Read the header contract of every FFI function and type that `packages/mapigrade/src/` uses, including those whose names stayed, and extend the table of D487 in the design with each difference that changes our code
- [ ] 3.2 Write the pattern matcher and the table of patterns in the core with unit tests before its use (D488); verify that the table covers every pattern that the current native tests and `http_test.dart` check, and each rule of the `map-layer` requirement "HTTP headers"
- [ ] 3.3 Replace the header transform with a resource transform that answers in its callback (D488); verify with native tests that the first matching rule applies, that a request without a match gets no headers, that `User-Agent` is replaced, and that a request waiting during a dispose doesn't crash
- [ ] 3.4 Port map creation, limits, camera commands and style loading, with the free bearing (D482) and the fixed maximum pitch (D483); verify with native tests that a map of `MapigradeLayer` at zoom 3 keeps a bearing of 330, and that a camera at zoom 2 keeps pitch 50 and bearing 90
- [ ] 3.5 Port the attach, detach, resize and frame functions, with the 5-second limits, and detach after a failed attach (D487); verify that the existing tests of abandoned operations, refused replacements and dispose pass, and with a native test that the map attaches again after an attach whose completion reported a failure
- [ ] 3.6 Replace the lost GPU device in `RecoverLostTarget()` (D486); verify with a native test whose FFI wrapper reports a lost target that the old device is disposed, the failed target is detached before the attach, and the next attach uses a new device
- [ ] 3.7 Port the view converter and the frame transform in `frame_ground.h` and `projection.h`, with the projection names; verify with the frame ground tests on Mercator, globe, terrain and at a negative pitch
- [ ] 3.8 Port queries, the source list and attribution; verify with native tests that the attributions of a style with several sources, one of them without attribution, are the same as before
- [ ] 3.9 Port the gesture recognizer, with the resistance near north from `snap_to_north` (D485); verify with unit tests of `GestureOptionsOf()` for both values
- [ ] 3.10 Port `ffi_redirect.h`, `ffi_wrappers.*` and the fakes in `packages/mapigrade/test/native/`; verify that all native tests pass and that the coverage meets `coverage_thresholds.txt` without a lower threshold

## 4. Platform targets

- [ ] 4.1 Port `MapTextureMetal.mm`; verify with `flutter build macos` and a release build for iOS of the example
- [ ] 4.2 Port `map_texture_android.cpp`, with `mln_map_resize` for a new size while the window is unchanged and `mln_map_set_target` only for a new window (D526); verify that the tests of `WindowSwap` pass unchanged, that the test harness's release APK contains `libmaplibre-native-c.so` and `libmapigrade.so` for `arm64-v8a`, `armeabi-v7a` and `x86_64`, and that the build output names FFI 0.202612.3 from Maven Central
- [ ] 4.3 Run `dart run mapigrade:android_symbols` for the `arm64-v8a` library of that build, as `docs/ffi-builds.md` describes under "Switch the pin"; verify that it names at least 95% of the code, or stop and report

## 5. Web

- [ ] 5.1 Port `binding.dart` and `web_runtime.dart` to the release's TypeScript API; verify that each extension type member exists in `browser.d.mts` of the package
- [ ] 5.2 Port `map_texture_controller_web.dart`, with the free bearing, the fixed maximum pitch and the resistance near north; verify with the Chrome unit tests
- [ ] 5.3 Use the Dart pattern matcher for header rules on web, and test it with the table of 3.2 (D488); verify that both tests read the same table
- [ ] 5.4 Add a test that loses and restores the WebGL2 context of a map's canvas; verify that the map displays a frame with the most recent camera
- [ ] 5.5 Run the unit tests in Chrome, the WebKit and WebGPU backend tests, and `scripts/web_integration_tests.sh`; verify that all pass

## 6. Behavior

- [ ] 6.1 Add integration tests to `packages/test_harness/integration_test/` for the new scenarios of the `map-widget`, `map-gestures` and `map-layer` specs: pitch and bearing at low zoom, a pinch past the minimum zoom, a command past a limit, rest after the return, resistance near north, and a rotated `MapigradeLayer` at low zoom; verify that they pass on macOS
- [ ] 6.2 Check markers, `MapigradeFrame.project` and `unproject` while a gesture holds the camera past the bounds and at a negative pitch (D484); verify with a test that a projected coordinate converts back within 1 logical pixel
- [ ] 6.3 Run the integration tests on macOS, the iPhone 13, the Pixel and an Android emulator, in the background and in parallel where they don't share a device; for each failure decide as D490 states; verify that every test passes, including `a new size replaces the render target only for a new window` on Android (D526), and close the apps afterwards
- [ ] 6.4 On the iPhone 13, send the app to the background while the camera moves and show it again, 20 times; verify that the map renders after each return, that no style is loaded again, and from the log whether a GPU device was lost
- [ ] 6.5 Check by hand on one touch device in the demo: a pinch past the minimum zoom, a tilt past the maximum pitch, a pan past the bounds, and a twist across north with the snap on and off

## 7. Measurements

- [ ] 7.1 Run the benchmarks of `docs/benchmarks.md` for pitch 0, pitch 60, terrain and globe with the old and the new pin on the Pixel, the iPhone 13 and in the browsers; verify the limits of D489, or stop and report
- [ ] 7.2 Update the results in `docs/benchmarks.md` with the new pin

## 8. Documents

- [ ] 8.1 Update `docs/ffi-builds.md`: browser modules with a release pin, the checks on the npm packages, the 21-day wait and the exception for 0.202612.3 with its reason, and that `scripts/build_hosted_ffi.sh` is unchecked for the new API; correct the comment in that script that upstream releases have no browser build
- [ ] 8.2 Update `docs/releasing.md`: a release pin has a map on web, and the checks of `assets/web/` apply to both pins. Update "Native libraries" in the READMEs of `mapigrade` and `flutter_mapigrade` with the downloads from Maven Central and from the FFI's GitHub release and their sizes, and the README of the demo, whose browser modules come with either pin; verify with `grep -rn "no map on web\|no browser modules\|only for a hosted pin\|GitHub release of this repository" docs scripts .github packages/*/README.md` that no outdated statement remains
- [ ] 8.3 Update the skill `.claude/skills/maplibre-ffi-pin/SKILL.md` with the npm checks and the option, and the message in `.github/workflows/deploy-demo.yml`; verify with `actionlint`, and with a manual run from the branch, after the push of 9.3, that the workflow builds the demo with the release pin
- [ ] 8.4 Update the API documentation of `CameraLimits`, `MapigradeCameraController.camera`, its streams, and `MapigradeGestures`, with the effects that D484 and D485 list
- [ ] 8.5 Add the changes that an app observes to `## Unreleased` in both CHANGELOGs, with **BREAKING** and the migration for cameras past the limits; verify each entry against the changelog rule
- [ ] 8.6 Add the end of the process on a Rust panic to `docs/limitations.md` if 6.3 or the FFI source confirms it

## 9. Finish

- [ ] 9.1 Run `flutter analyze` and `flutter test` for all packages, `flutter pub publish --dry-run` for both, and `openspec validate adopt-ffi-0-202612-3 --strict`; verify that all pass and that only the file list of `mapigrade` has files in `assets/web/`
- [ ] 9.2 Run `scripts/consumer_build.sh`, and build the example for iOS in release mode from a clean clone of the branch; verify that both succeed and that the app starts on the iPhone 13
- [ ] 9.3 Ask the user before pushing and opening a pull request; verify that every CI workflow passes
- [ ] 9.4 Ask the user before a run of the device tests on the cloud devices; verify that they pass, or record that the user skipped the run
- [ ] 9.5 Port `playback_offline` from the branch `experiment-adreno-swap-crash` to the new API, on an experiment branch that isn't merged, and ask the user before one run on the Galaxy Z Flip8 `b8q-37` (D526); verify at least 30 cycles without a crash, or record that the user skipped the run
