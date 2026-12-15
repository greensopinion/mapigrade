# Contributing

This guide is for developers who build, test and measure Mapigrade. The [README](README.md) has the short build and run steps for the demo app; the architecture is in [docs/architecture.md](docs/architecture.md).

## Repository layout

```
packages/mapigrade/                      Flutter plugin (macOS, iOS, Android): native code, map
                                         controller, polylines; doesn't depend on flutter_map
  maplibre_ffi.lock                      the pinned FFI commit, its release if any, and presets
packages/flutter_mapigrade/              MapigradeLayer, the flutter_map layer; no native code
packages/demo/                           demo app: a gallery of showcases on your devices (Android,
                                         iOS, macOS): a Tour de France Femmes flyover with styles
                                         and frame rates, and a feature inspector
packages/test_harness/                   test harness app: integration tests, benchmarks, color check
packages/device_tests/                   device tests: a short suite for device compatibility
docs/                                    architecture, benchmarks, limitations, FFI builds, releasing
  history/                               documents kept for historical reference
pubspec.yaml                             pub workspace of the Dart packages
scripts/build_maplibre_ffi.sh            builds MapLibre Native FFI locally (optional)
scripts/set_version.sh                   sets the version of both packages
third_party/                             fetched FFI release, and the local FFI checkout and build output (gitignored)
```

## Prerequisites

- An Apple silicon Mac with macOS 14.3 or later
- Xcode 26.6 with the macOS and iOS SDKs, and an iOS simulator runtime
- Flutter 3.47.5 with macOS desktop support
- For an iPhone: iOS 15.0 or later, an Apple account added in Xcode (Settings > Accounts) for automatic signing, and the device paired with Xcode. The iOS projects of the test harness and the device tests use development team `2J9XYBV642`; change it in Xcode (Runner > Signing & Capabilities) for another team
- For a local FFI build ([docs/ffi-builds.md](docs/ffi-builds.md#local-builds)): git and [mise](https://mise.jdx.dev) (`brew install mise`). The build script installs the tools that the FFI's mise configuration pins, including Rust, CMake and Ninja; you don't need them on your path
- CMake for the C++ unit tests (`brew install cmake`)
- For Android: the Android SDK with NDK 30.0.16248370 (Android Studio's SDK Manager, or `sdkmanager "ndk;30.0.16248370"`). The FFI build and Gradle find the SDK through `ANDROID_HOME`; the FFI build uses `~/Library/Android/sdk` when it isn't set, and installs the NDK and CMake versions that the FFI pins into it
- For an Android device: `arm64-v8a`, `armeabi-v7a` or `x86_64`, Android 10 (API 29) or later, with USB debugging turned on and this Mac authorized on the device. For the emulator: an arm64 system image of API 29 or later; we used `sdk_gphone16k_arm64` (API 37, 16 KB pages)

## Pinned versions

| Component | Version |
| --- | --- |
| MapLibre Native FFI | the build that `packages/mapigrade/maplibre_ffi.lock` pins ([docs/ffi-builds.md](docs/ffi-builds.md)) |
| Flutter | 3.47.5 stable (framework `6a19cca564`, engine `ab598368592d`), Dart 3.13.4 |
| Xcode | 26.6 (17F113), macOS and iOS SDKs; deployment targets macOS 14.3 and iOS 15.0 |
| Android NDK | 30.0.16248370, the version that the FFI's `mise.toml` pins; `minSdk` 24 (the map needs API level 29), ABIs `arm64-v8a`, `armeabi-v7a` and `x86_64` |

The plugin uses Swift Package Manager, the native build integration that the Flutter 3.47.5 plugin template uses by default. It has no podspec, so CocoaPods builds are not supported.

## Run the test harness

The test harness shows the map with a control panel above it: style selection (OpenFreeMap Liberty, MapLibre demo tiles, and an invalid URL that shows the reported failure), zoom, rotate and pan buttons, and a continuous pan switch that changes the camera on every Flutter frame. `--dart-define=LOG_FRAMES=true` prints every displayed frame with its camera, and `--dart-define=CONTINUOUS_PAN=true` starts continuous pan at launch. On iOS, launching through `xcrun devicectl device process launch -e '{"MLT_KEEP_AWAKE":"1"}'` keeps the device from locking during scripted measurements. On Android, keep the device unlocked with the screen on during a measurement: when the activity stops, the plugin pauses rendering.

```sh
# At the repository root
flutter pub get

cd packages/test_harness
flutter run -d macos
flutter run -d <simulator id>             # iOS simulator (Apple silicon Macs only)
flutter run --release -d <iPhone id>      # iPhone; `flutter devices` lists the ids
flutter run --release -d <Android id>     # Android device or emulator, API level 29 or later
```

## Tests

The `Tests` workflow (`.github/workflows/tests.yml`) runs on every pull request and every push to `main` that changes a file other than the READMEs, the CHANGELOGs, `CONTRIBUTING.md`, `docs/`, `openspec/`, `.claude/` and SVG, PNG and JPEG images. The notices in `packages/mapigrade/notices/` are Markdown files that the unit tests read, so the workflows don't ignore every Markdown file. It runs `flutter analyze --fatal-infos` at the repository root, which analyzes every package of the workspace; the checks of the device tests' scripts; the Dart unit tests of `flutter_mapigrade`, `demo` and `test_harness`; the unit tests of `mapigrade`'s and `flutter_mapigrade`'s web implementation in Chrome; and the C++ core tests on macOS against the pinned FFI release. It checks the coverage of the header-only core units with `scripts/native_coverage.sh`, and writes that coverage and the line coverage of the `flutter_mapigrade` unit tests to the run summary. The `Consumer build` workflow builds the consumer application for Android, iOS, macOS and web, one job per platform, and runs the integration tests on an Android x86_64 emulator in three shards, only for pull requests that change the package's sources. It also runs on pushes to `main` that change them. Its Android build job and its emulator jobs restore Gradle's dependency cache from an earlier run and save it after a build that succeeded, because Maven Central answers the runners' downloads with HTTP 429 at times; a pull request can restore the cache that a run on `main` saved. The `Integration tests` workflow (`.github/workflows/integration-tests.yml`) runs the integration tests on macOS and on an iOS simulator, in two shards per platform, and in headless Chrome on Linux, on every pull request and every push to `main` that changes a file other than those that the `Tests` workflow ignores and the files of `packages/device_tests`. The images of those types are the logo, the application icons and launch images, the README screenshots, and the tiles in `packages/test_harness/assets/` that the integration tests read. `packages/test_harness/tool/make_dem_tiles.py` writes those tiles: change a tile only through that script, so that the change runs the workflows. It runs them with `CI_RUNNER=true`, which the scripts below pass to the tests as `--dart-define=CI_RUNNER=true`. A test uses another timing threshold for `onCiRunner` (`integration_test/ci_runner.dart`) only where the threshold fails on a runner because the runner renders more slowly, and states the value measured there. A shard is a job that runs some of the test files: shard k of n runs every n-th file of the sorted file list, starting with the k-th, so the workflows name no test file. Keep each test file short enough that the shards stay balanced, rather than giving a long file a shard of its own. For each flutter call with a failed test file or a file that ran a second time, a job of either workflow uploads the tool's output, its JSON events and the device's logs as an artifact of the run. The `Device tests` workflow (`.github/workflows/device-tests.yml`) runs the [device tests](#device-tests) on an Android x86_64 emulator, for pull requests and pushes to `main` that change `mapigrade`'s Android code, native code, Dart code or build files, or the device tests. Run the integration tests on an iPhone and on an Android device locally; CI doesn't run them. For a change to the package, run locally the integration tests that the change affects on those devices.

```sh
# Unit tests of the web implementation, in Chrome. They need the browser
# modules of the pin; see "Browser modules" in docs/ffi-builds.md.
scripts/fetch_web_ffi.sh
(cd packages/mapigrade && flutter test --platform chrome test/web test/map test/texture)
(cd packages/flutter_mapigrade && flutter test --platform chrome test/web)

# Integration tests of the test harness in headless Chrome, one file per
# call. The script starts the ChromeDriver on PATH, or in CHROMEDRIVER, on
# port 4444 unless one listens there; it must match Chrome's major version.
# Without arguments it runs every test file except engines_test.dart, which
# needs a second Flutter engine.
# See "Tests that didn't run" below for the skips on web.
(cd packages/test_harness && ../../scripts/web_integration_tests.sh)
(cd packages/test_harness && ../../scripts/web_integration_tests.sh integration_test/mapigrade_map_test.dart)

# C++ unit tests for the core, on the real FFI with headless Metal targets.
# They link a local FFI build if there is one, or else the pinned release's
# framework, which scripts/fetch_ffi_release.sh unpacks when the lock names a
# release.
scripts/build_maplibre_ffi.sh macos-arm64
cd packages/mapigrade
cmake -S test/native -B build/native-tests
cmake --build build/native-tests
ctest --test-dir build/native-tests --output-on-failure

# Coverage of the header-only core units by core_tests, checked against
# test/native/coverage_thresholds.txt ("Seams" in docs/refactoring.md).
../../scripts/native_coverage.sh

# Dart unit tests of both packages (including the check that mapigrade doesn't import flutter_map)
flutter analyze
flutter test
cd ../flutter_mapigrade
flutter analyze
flutter test

# Integration tests for the spec scenarios (about 40 s each, needs network access)
cd ../test_harness
# On macOS, the iOS simulator and the Android emulator, use the scripts. A script runs the test
# files in one flutter call, as a bundle in which each file's tests are in a group named after the
# file, so the app builds and starts once; engines_test.dart runs in its own call. BUNDLE=false
# runs each file in its own call, for a test that may depend on what an earlier file left behind.
# A call is stopped when no test has finished for 8 minutes, or when flutter hasn't connected to
# the app 3 minutes after the build. A bundle in which no test started runs again, once. A file in
# which no test finished runs again in its own call. The script saves the evidence of a call with a failed file or a
# file or bundle that ran again in build/integration-test-evidence/. Without arguments a script runs every
# test file; SHARD=<k>/<n> runs shard k of n.
../../scripts/macos_integration_tests.sh [integration_test/<file>_test.dart]...
DEVICE=<simulator id> ../../scripts/ios_simulator_integration_tests.sh [integration_test/<file>_test.dart]...
DEVICE=<emulator id> ../../scripts/emulator_integration_tests.sh [integration_test/<file>_test.dart]...
# On an iPhone, use flutter drive in profile mode, one test file per run: flutter test can't
# start the app over a wireless connection, and since Xcode 27.2 a debug build doesn't start on
# the iPhone.
# Keep the iPhone unlocked with the screen on during the run.
flutter drive --profile -d <iPhone id> --driver=test_driver/integration_test.dart \
  --target=integration_test/map_texture_test.dart
# Android device or emulator. Keep the device unlocked with the screen on during the run.
flutter test integration_test -d <Android id>
```

### Tests that didn't run

With `flutter drive`, which runs the integration tests in Chrome and on the iPhone, Flutter records a test only when its body runs, so a test whose `setUp` or `setUpAll` threw would pass unnoticed. Call `initializeBinding()` from `integration_test/test_counts.dart` first in the `main` of every integration test file, in place of `IntegrationTestWidgetsFlutterBinding.ensureInitialized()`. It fails the file when a test ended without running its body, or when the file ran no test, and states how many tests ended and how many ran. `test_driver/integration_test.dart` fails a file that doesn't call it. Declare the tests with `testWidgets`: a test declared with `test` doesn't run its body through the binding, so it counts as a test that didn't run.

Make a test run in Chrome where you can. Where only its setup needs `dart:io`, use `onAndroid`, `onIOS` and `onMacOS` from `integration_test/web_skips.dart` in place of `Platform`, and an asset (`asset://` URL) in place of a file or an HTTP server in the app; the map on web can't read `file:` or `data:` URLs. A capture of the widget tree has no map pixels on web, because the map draws into its own canvas element: where a test reads pixels to show that the map draws something, check on web with a feature query that finds it there, if that shows the same. Otherwise begin the test with `if (skipOnWeb(<reason>)) return;` and one of the reasons in `web_skips.dart`. Don't skip a test that fails on web for another reason: find the cause first, and if it is in a package, report it.

On Android the tests that need display times or plugin-owned display buffers are skipped, and each skip states its reason. On the emulator, "rapid camera updates do not build up a backlog" fails, because the emulator renders OpenGL ES in software; it passes on a device.

The iOS and Android lifecycle tests use test hooks (`package:mapigrade/src/testing.dart`) that call the same functions as the background, foreground and memory warning handlers. The real notifications were checked on an iPhone (design D13, result). On Android, a test hook also makes Flutter remove the map's surface, as it does when the app goes to the background.

## Device tests

`packages/device_tests` has a short test suite that finds whether Mapigrade draws correctly on a device. Run it on a connected device, or on physical Android devices in Google Cloud (Device Run). CI runs it only on an emulator, on a pull request that changes `mapigrade` or the device tests. To repeat it there, for example after a change to a test, start the `Device tests` workflow with the number of runs: `gh workflow run device-tests.yml --ref <branch> -f repeat=50`.

### On a connected device

```sh
cd packages/device_tests
# On the only connected Android device, iPhone, iPad, emulator or simulator
./run.sh local
# On one of several
./run.sh local -d <device id>
# 50 times, stopping at the first failure
./run.sh local -d <device id> --repeat 50
```

Keep the device unlocked with the screen on during the run. The logs and the images that the tests read are in `build/device-tests/local/<device id>/<run>/`. The exit status is 0 when the tests passed, 1 when they failed or took more than 3 minutes, and 64 when the arguments don't select a device.

### On cloud devices

Cloud runs cost money: each device is billed by the minute.

Create the cloud resources once. You need Terraform 1.7 or later, the Google Cloud CLI with its beta commands, a Google Cloud billing account, and a project with no other use. Terraform's state and `terraform.tfvars` stay on your Mac; don't commit them.

```sh
gcloud auth login
gcloud auth application-default login
cd packages/device_tests/infra
cat > terraform.tfvars <<'EOF'
project_id      = "<the ID of the project>"
billing_account = "<from gcloud billing accounts list>"
developer       = "<the email address of your Google account>"
EOF
terraform init
terraform plan
terraform apply
```

If the first `terraform apply` reports that the service account of `gcp-sa-devicerun` doesn't exist, wait a minute and run it again: Google creates that account after the API is enabled.

Then run the tests. `run.sh cloud` uses the active `gcloud` account, which must be the `developer` of `terraform.tfvars`.

```sh
cd packages/device_tests
# On one cloud device. gcloud beta device-run devices list --project=<project ID> prints the IDs.
./run.sh cloud -d <cloud device id>
# On each device that the file lists
./run.sh cloud -f devices.txt
# On older and less common devices, before a release or after an update of the FFI. Few of them
# are available, so a run can wait for one.
./run.sh cloud -f devices-extended.txt
```

`run.sh cloud` first runs the tests on the connected Android device (`--check-on <device id>` selects one of several), and uploads the same build only if they pass. It prints the result of each cloud device and downloads the evidence to `build/device-tests/cloud/`. The exit status is 2 when no device failed but one has no result; the others are those of `run.sh local`.

### Rules against flaky tests

- Don't use the network. Write each style as inline JSON with GeoJSON sources, and write tiles to files in the test. The Android release build doesn't have the `INTERNET` permission.
- Don't wait for a fixed time. Use a check that reads the image until it passes, and make sure that the image from before the action fails the check.
- Don't repeat a failed test, and don't skip a test for a device. Find the cause. Fix or remove a test that fails without a defect in Mapigrade, Flutter or the device.
- After you add or change a test, run the tests 50 times on an Android device and on an iPhone before the next cloud run.

## Measurements

The results, and what each benchmark measures, are in [docs/benchmarks.md](docs/benchmarks.md). The commands of each section start at the repository root. The wake time is measured by the integration test "time from a wake to the first displayed frame" in `map_texture_test.dart`.

### `MapigradeMap`

```sh
cd packages/test_harness
# --dart-define=MAP_BENCHMARK_PITCH=0 for pitch 0; the default is 60
flutter build macos --release --dart-define=MAP_BENCHMARK=true
open -W --env MLT_WINDOW_SIZE=1600x1000 --stdout result.txt \
  build/macos/Build/Products/Release/test_harness.app
flutter build ios --release --dart-define=MAP_BENCHMARK=true
xcrun devicectl device install app --device <device> build/ios/iphoneos/Runner.app
xcrun devicectl device process launch --device <device> --console \
  -e '{"MLT_KEEP_AWAKE":"1"}' com.greensopinion.mapigradeTestHarness
flutter build apk --release --dart-define=MAP_BENCHMARK=true
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -S -n com.greensopinion.mapigrade_test_harness/.MainActivity
adb logcat -s flutter | grep MAP_BENCHMARK
```

The app prints one line starting with `MAP_BENCHMARK_RESULT` per phase, then exits.

### Frame rate during a continuous pan

```sh
cd packages/test_harness
# macOS: open brings the window to the front. Keep the whole window visible during the
# run: a window behind others, or partly under another window, gets fewer frames or none.
flutter build macos --release --dart-define=BENCHMARK=true
open -W --env MLT_WINDOW_SIZE=1600x1000 --env MLT_WINDOW_SCREEN=builtin \
  --stdout result.txt build/macos/Build/Products/Release/test_harness.app

# iPhone (add --dart-define=BENCHMARK_SUSTAINED_S=300 for the 5-minute pan,
# and --dart-define=COPY=true for the copy)
flutter build ios --release --dart-define=BENCHMARK=true
xcrun devicectl device install app --device <device> build/ios/iphoneos/Runner.app
xcrun devicectl device process launch --device <device> --console \
  -e '{"MLT_KEEP_AWAKE":"1"}' com.greensopinion.mapigradeTestHarness

# Android
flutter build apk --release --dart-define=BENCHMARK=true
adb install -r build/app/outputs/flutter-apk/app-release.apk
adb shell am start -S -n com.greensopinion.mapigrade_test_harness/.MainActivity
adb logcat -s flutter | grep BENCHMARK_
```

The app prints one line starting with `BENCHMARK_RESULT` (or `BENCHMARK_SUSTAINED_RESULT`) and exits. Android's log truncates long lines, so the app also prints the main values in a line starting with `BENCHMARK_KEY`. On Android, keep the screen on and unlocked: when the screen turns off, the activity stops, the plugin pauses rendering, and the run doesn't finish.

### `MapigradeMap` in a browser

```sh
cd packages/test_harness
../../scripts/fetch_web_ffi.sh
# Builds build/web-canvaskit and build/web-skwasm with WEB_BENCHMARK=true.
tool/web/build.sh
# Each script starts the servers (tool/web/servers.sh), runs each backend and
# scenario at pitch 0, pitch 60, with terrain and on the globe for CanvasKit,
# skwasm and cross-origin isolated skwasm, and appends the pages' lines to the
# report file. Keep the browser window in front during the run.
tool/web/run_chrome.sh chrome.txt
tool/web/run_safari.sh safari.txt
tool/web/run_firefox.sh firefox.txt <profile directory>
python3 -I tool/web/table.py chrome.txt safari.txt firefox.txt
# Marker alignment: records the display during a 10 s pan and measures the
# distance between the map's dots and Flutter's rings. Needs ffmpeg and a
# Python with numpy.
PYTHON=<python with numpy> tool/web/align.sh chrome align.txt 8080 \
  "backend=webgpu&scenario=pitch0" <work directory>
# The same for MapigradeLayer in a FlutterMap, with a lead of 0 (none) or 1
# (predict1) and the rings in a MarkerLayer after the layer.
PYTHON=<python with numpy> tool/web/align.sh chrome align.txt 8080 \
  "backend=webgpu&scenario=pitch0&layer=predict1" <work directory>
```

Each page prints and reports one line starting with `WEB_BENCHMARK_RESULT`. The query parameters of a page are listed in `lib/web_benchmark.dart`.

### `MapigradeLayer` alignment with children

```sh
cd packages/test_harness
flutter build macos --release --dart-define=ALIGNMENT_BENCHMARK=true \
  --dart-define=ALIGNMENT_CHILDREN=1 --dart-define=ALIGNMENT_MODE=predict1 \
  --dart-define=ALIGNMENT_PHASES=pan100,pan500,pan1000,stop,fling,reverse
open -W --env MLT_WINDOW_SIZE=1600x1000 --env MLT_WINDOW_SCREEN=builtin \
  --stdout result.txt build/macos/Build/Products/Release/test_harness.app
```

On the iPhone, build with the same defines and install and launch the app as in "Frame rate during a continuous pan". The app prints one `ALIGNMENT_RESULT` line per phase and exits. `ALIGNMENT_MODE` also accepts `none`, `predict2` and `predict3`.

### Memory

Memory on Android:

```sh
cd packages/test_harness
flutter drive -d <device> --driver=test_driver/integration_test.dart \
  --target=integration_test/memory_measurement.dart
```

Memory in the background, on an iPhone. When the foreground census is done, press the Home button, wait 15 s and open the app again:

```sh
cd packages/test_harness
flutter drive --profile -d <iPhone id> --driver=test_driver/integration_test.dart \
  --target=integration_test/background_memory_measurement.dart
```

Memory in the background, on an Android device:

```sh
cd packages/test_harness
../../scripts/android_background_memory.sh <device id> <output prefix>
```

Memory of a map hidden in the application, on an Android device:

```sh
cd packages/test_harness
../../scripts/android_covered_memory.sh <device id> <output prefix>
```

### CPU readback

```sh
xcrun xctrace record --device <id> --template 'Metal System Trace' --attach <pid>
```

`xctrace` launches an app by its bundle identifier, which the Debug and Release builds share. Delete `build/macos/Build/Products/Debug/test_harness.app` before tracing the Release build on the Mac, or `xctrace` starts the Debug build.

### Color check

On the Mac, run `flutter run -d macos -t lib/color_check.dart` in `packages/test_harness`, and measure the colors in a screenshot of the window. On an iPhone or an Android device:

```sh
cd packages/test_harness
flutter drive -d <device> --driver=test_driver/integration_test.dart \
  --target=integration_test/color_measurement.dart
```

## README screenshots

The README of `mapigrade` shows four screenshots and the README of `flutter_mapigrade` three, which pub.dev also shows on the package pages. The files are in `packages/mapigrade/screenshots/` and `packages/flutter_mapigrade/screenshots/`. `packages/demo/tool/capture_screenshots.sh` makes them without input: it builds the demo for macOS in release mode, starts it once per scene in its screenshot mode, and writes one square JPEG of 960 × 960 pixels per scene, so that the thumbnail that pub.dev makes from a package's first screenshot shows the whole image. Make them again when a change to the demo, the styles or the renderer changes what they show.

Run the script from the repository root:

```sh
packages/demo/tool/capture_screenshots.sh           # every scene
packages/demo/tool/capture_screenshots.sh terrain   # one scene
```

A run takes about 1 minute to build and about 5 s per scene. The script needs no Screen Recording permission, because the demo captures its own scene. It stops with a message that names each scene that failed, and leaves that scene's file unchanged. Look at each new file before you commit it: the scenes load their tiles from the network, and a tile that arrives late can be missing from an image.

## README video

The video in the [README](README.md) is a 20 s recording of the demo's flyover on macOS. `packages/demo/tool/record_readme.sh` makes it without input: it builds the demo in release mode, starts it in its recording mode, captures the demo's window, adds a title card, and writes `packages/demo/build/readme_demo.mp4`. Make it again when a change to the demo or the styles changes what the video shows.

Before the first run:

- Install the tools: `brew install ffmpeg imagemagick librsvg`. The script also needs `swiftc`, from Xcode or the Xcode command line tools.
- Grant Screen Recording permission to the app that you run the script from (Terminal, iTerm or VS Code) in System Settings > Privacy & Security > Screen & System Audio Recording, then quit and reopen that app. When the permission is missing, the script asks macOS for it and stops before it builds. macOS can ask for the permission again later.

Run the script from the repository root:

```sh
packages/demo/tool/record_readme.sh
```

A run takes about 3 minutes: about 1 minute to build, 21 s of warm-up, 20 s of recording and about 1 minute to encode. The demo's window opens without a title bar. You can use the Mac during the run, because the capture records the demo's window even where other windows cover it. The script stops without changing the video when a tool or the permission is missing, or when the video is over 10,000,000 bytes at CRF 24, 25 and 26; 10 MB is the limit for a video attachment on GitHub's free plan.

To publish the video, edit `README.md` on github.com, drag `packages/demo/build/readme_demo.mp4` into the editor, and replace the earlier video's URL with the `https://github.com/user-attachments/assets/...` URL that GitHub inserts, on a line of its own. GitHub doesn't list or delete attachments, so the earlier video stays at its URL.
