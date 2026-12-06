## 1. Reproduce

- [x] 1.1 Build the test harness or the demo in release mode from main, install it on an Android device or emulator, place a map and cover it with an opaque route. Verify that the process aborts and that the tombstone or logcat has `JNI DETECTED ERROR IN APPLICATION: mid == null` with `MapTexture::SetSleep` in the backtrace
  - Result: a release build of an app with mapigrade 0.2.0 on an arm64 phone with Android 14 aborted four times with that message and backtrace when a page covered the map. The test harness at main, as a debug build that R8 shrinks (task 4.1), on an arm64 emulator with API level 37, aborted when the plugin attached: `JNI GetStringUTFChars called with pending exception java.lang.NoSuchMethodError: no non-static method "Lcom/greensopinion/mapigrade/MapSurface;.releaseReaders(Landroid/media/Image;)V"`. A debug build checks JNI calls, so it aborts at the first call after the failed lookup

## 2. Fix

- [x] 2.1 Change `packages/mapigrade/android/consumer-rules.pro` to keep `MapSurface` with all its members (D401). Verify with the build of 1.1 that the map sleeps and wakes without an abort
  - Result: on an arm64 emulator with API level 37, the 14 test files passed on a debug build that R8 shrinks, including the tests that cover a map with an opaque page
- [x] 2.2 State the seven lookups of `map_texture_android.cpp` in one table between marker comments, and make `nativeInit` read it (D402). Verify that the emulator integration tests pass on a debug build
- [x] 2.3 Make `nativeInit` check each lookup, clear the pending exception, log each missing method and return 0 before it initializes the FFI (D403). Read each callback that `MapigradePlugin` registers and verify from the source that it is safe with the token 0. Verify the behavior in 5.1
  - Result: `nativeSetAsleep(0, ...)` records the sleep of an engine that has no map, `nativeReduceMemoryUse()` reads the maps, of which there are none, and `onDetachedFromEngine` skips `nativeDetach` for the token 0

## 3. Check of the shrunk APK in the consumer build

- [x] 3.1 Add the check of D404 to `scripts/consumer_build.sh`: `mapping.txt` exists and is not empty, the APK's classes have each method of the table and each `external` function, and the script fails on an empty list or a missing `dexdump`. Skip the check for a hosted pin without Android archives. Verify by running `scripts/consumer_build.sh <work-dir> android` that the check passes and prints the number of methods it checked
  - Result: the local run printed "The APK's classes have the 7 methods that the native library looks up and the 5 external functions that it implements", and so did the job "Android build" of pull request 53
- [x] 3.2 Update the script's header comment and the comment at the top of `consumer-build.yml` for the new check. Verify that both name it

## 4. Integration tests on a shrunk build

- [x] 4.1 Add the Gradle property of D405 to the test harness, set `MINIFY=true` in the emulator job, and make `emulator_integration_tests.sh` set the property with `MINIFY=true` and fail when the debug build has no `mapping.txt`. Add the test of D405, or the `isSupported` assertion to an existing test that hides and shows a map. Verify on a local emulator that the suite passes with the property set and that `mapping.txt` exists
  - Result: the existing test "an opaque page sleeps the map" of `mapigrade_map_test.dart` got the `isSupported` assertion. With `MINIFY=true` the 14 test files passed on the local emulator in 9 min 23 s, and `mapping.txt` was written
- [x] 4.2 Run the emulator job on a pull request with and without the property, and record the duration of each of the three shards for both in this file. Verify that both sets of durations are recorded
  - Result: job durations, with the duration of the step "Run the integration tests" in parentheses:

    | Shard | main at `912e0df`, without R8 | pull request 53, with R8 |
    |---|---|---|
    | 1/3 | 9 min 19 s (461 s) | 7 min 59 s (365 s) |
    | 2/3 | failed after 30 min 55 s (1,748 s) | 12 min 15 s (628 s) |
    | 3/3 | 8 min 29 s (407 s) | 8 min 28 s (395 s) |

    Shard 2 failed on main without this change: `polyline_layer_test.dart` "Dashes scale with the width" failed, and `unsupported_test.dart` failed in its second run. In the two successful runs on main before it, shard 2 took 11 min and 29 min
- [x] 4.3 Decide by D406. If the suite passes with R8 and the longest shard takes at most 10 minutes longer, keep D405. Otherwise remove the property and add the release-build step of D406 that runs the one test, and record the reason here. For any other reason to apply the fallback, ask the user first. Verify that the emulator job passes with the chosen setup and that its log shows the `mapping.txt` check
  - Result: D405 stays. The suite passes with R8, and no shard took longer with R8 than without it. The emulator job of pull request 53 passed in all three shards; the script prints the line count of `mapping.txt` from the next push on

## 5. Verify against the defect

- [x] 5.1 On a temporary commit that sets the keep rule back to the seven signatures of 0.2.0, with `void releaseReaders();`: verify that the check of 3.1 fails and names `releaseReaders`, that the tests of 4.3 fail, that logcat names `releaseReaders` from `nativeInit`, that `Mapigrade.isSupported` is false, and that the process does not abort when a map is placed. Discard the commit
  - Result: done with a changed file in place of a temporary commit. The check of 3.1 on a release APK built with the rule of 0.2.0 failed with "The APK's classes don't have com/greensopinion/mapigrade/MapSurface.releaseReaders(Landroid/media/Image;)V". On the shrunk debug build, every test of `mapigrade_map_test.dart` failed, the first at the `isSupported` assertion, logcat had "com/greensopinion/mapigrade/MapSurface has no method releaseReaders(Landroid/media/Image;)V; the plugin can't create maps", and the process kept running
- [x] 5.2 On a temporary commit that changes one signature string in the table of D402 to one that no method has: verify that the check of 3.1 fails and names the lookup. Discard the commit
  - Result: done on a copy of the source in place of a temporary commit. With the signature of `closeImage` changed, the check failed and named `closeImage(Landroid/media/Image;I)V`. With an entry split over two lines, and with a marker removed, the check exited with 2 and stated what it could not read
- [x] 5.3 Install a release build with the fix on an arm64 Android device, place a map, cover it with an opaque route and remove the route. Verify that the map appears again and that the process keeps running
  - Result: a release build of the test harness on an arm64 phone with Android 14: the map appeared, the flutter_map page covered it, and after going back the first map displayed new frames. The process id stayed the same, and Android recorded no crash for the app

## 6. Release

- [x] 6.1 Add a fix entry to `## Unreleased` in `packages/mapigrade/CHANGELOG.md`, following the changelog rule: Android release builds aborted when a map became hidden in 0.2.0. Verify that the entry states the symptom and the version, and names nothing outside the public API
- [x] 6.2 Run `flutter analyze --fatal-infos` and `flutter test` in the workspace. Verify that both pass
  - Result: `flutter analyze --fatal-infos` found no issues, and `flutter test` passed in `mapigrade`, `flutter_mapigrade`, `demo` and `test_harness`
- [x] 6.3 Ask the user for the version number and for approval to publish. Verify that the published archive's `consumer-rules.pro` has the rule of D401
  - Result: the user chose the version 0.2.1 and publishes the packages by hand, as `docs/releasing.md` describes. Pull request 55 released 0.2.1 on main. In a clean clone of the release branch, pana gave `mapigrade` 160 of 160 points, `flutter pub publish --dry-run` reported 0 warnings, and the archive's `android/consumer-rules.pro` had the rule of D401
