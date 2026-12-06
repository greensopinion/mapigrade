## Why

An Android release build of an application with `mapigrade` 0.2.0 aborts when a map becomes hidden, for example when an opaque route covers it. Commit `0d371c4` changed `MapSurface.releaseReaders()` to `releaseReaders(keep: Image?)` and left the R8 keep rule in `android/consumer-rules.pro` as `void releaseReaders();`. R8 then removes or renames the method, the native library's lookup of it returns null, and the call with the null method id aborts the process with `JNI DETECTED ERROR IN APPLICATION: mid == null`.

CI did not detect the defect. The emulator integration tests run a debug build, which R8 does not shrink. The consumer build makes a release APK, which R8 shrinks, but nothing runs that APK, and the script checks only its native libraries.

## What Changes

- The keep rule keeps every member of `MapSurface`, so that the rule contains no method signature that can differ from the class.
- The native library checks every method that it looks up when the plugin attaches to an engine. If one is missing, the plugin logs its name and reports that it can't create maps, so `Mapigrade.isSupported` is false and a placed map reports a `MapigradeCreateException`. The process does not abort.
- The consumer build checks that the release APK, after R8, contains each method of the package's Android classes that the native library looks up or implements, and that R8 shrank the APK.
- CI runs the emulator integration tests on a build of the test harness that R8 has shrunk with the package's keep rules. If that costs too much run time or R8 breaks the debug build, CI instead runs one test on a release build that creates a map, hides it and shows it again.
- The CHANGELOG gets a fix entry, and we release the fix as a new version.

Out of scope: any change to an application that uses the package, the cause of the cleared `NoSuchMethodError` in 0.2.0, and the content of applications' native crash reports.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-layer`: a new requirement for an Android application in which a method that the native library calls is missing.
- `package-distribution`: a new requirement that a release Android build shrunk by R8 contains the methods that the native library calls and implements, with the consumer build's check.
- `continuous-integration`: a new requirement that CI runs integration tests on an Android build shrunk by R8.

## Impact

- `packages/mapigrade/android/consumer-rules.pro`, `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`.
- `scripts/consumer_build.sh`, `scripts/emulator_integration_tests.sh`, `.github/workflows/consumer-build.yml`, `packages/test_harness/android/app/build.gradle.kts`.
- `packages/mapigrade/CHANGELOG.md`, and a new published version of `mapigrade` and `flutter_mapigrade`.
- No change to the Dart API, iOS or macOS.
