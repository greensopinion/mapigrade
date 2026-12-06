## Context

See `proposal.md` for the motivation. Facts that shape the approach:

- The native library and the Kotlin classes agree on methods by name in two directions. The native library looks up seven methods of `MapSurface` with `GetMethodID` in `nativeInit`. Kotlin declares five `external` functions, four in `MapigradePlugin` and one in `MapSurface`, which the native library implements as `Java_...` functions.
- `nativeInit` stores the seven method ids without checking them. A missing method is found only when its call site runs. `releaseReaders` runs only when a map sleeps.
- `nativeInit` returns 0 when the plugin can't create maps, and sets `initialized` only on success. Dart reads `map_texture_android_initialized()` for `Mapigrade.isSupported`, and a map placed while it is false reports a `MapigradeCreateException`.
- A failed `GetMethodID` leaves a `NoSuchMethodError` pending. JNI allows no further calls until the exception is cleared. `CheckException` in `map_texture_android.cpp` describes and clears a pending exception.
- `scripts/consumer_build.sh` builds a release APK of an application made with `flutter create`, which R8 shrinks by default. For macOS, the script already checks that the plugin's framework exports every symbol that the `@Native` declarations name.
- The job `android-x86_64` in `consumer-build.yml` runs `scripts/emulator_integration_tests.sh` in three shards with `flutter test`, which builds the debug build type. Flutter's Gradle plugin applies R8 and its own keep rules only to the release build type.
- With a hosted pin that states no Android archives, the package declares no Android plugin, and the APK has no class of the package.

## Goals / Non-Goals

**Goals:**

- A signature change in `MapSurface` cannot make the keep rule wrong.
- A method that the native library can't find fails at the first map creation in every build mode, with the method's name in the log.
- CI fails when a release build lacks a method that the native library calls, both by inspecting the shrunk APK and by running a shrunk build.

**Non-Goals:**

- Replacing the lookups by name with another mechanism, such as `RegisterNatives` or a generated binding.
- A test of applications' own keep rules or of other plugins.
- A separate error message in Dart for a missing method. The log names it.

## Decisions

### D401: Keep every member of `MapSurface`

`consumer-rules.pro` keeps the class `MapSurface` with all its members, in place of the list of seven signatures.

- The rule then has no signature, so the defect of 0.2.0 cannot recur in this form.
- The cost is that R8 can't remove an unused member of one class of about 160 lines.
- Alternative: `@Keep` on each member that the native library calls. It adds a dependency on `androidx.annotation`, and a new method can lack the annotation.
- The rule `-keepclasseswithmembernames ... native <methods>` for the `external` functions stays.

### D402: One table of looked-up methods in the native code

The native code states the seven lookups in one table of name, signature and the variable that receives the method id. `nativeInit` reads the table in a loop. The table sits between two marker comments, and each entry is on one line, so that the script of D404 can read the names and signatures from the source.

- The check of D403 and the script of D404 then cover a method that a later change adds to the table, without a second list.
- Alternative: the script reads the `GetMethodID` calls as they are written today. The calls span lines in different ways, so a reformatted call could be skipped without notice.

### D403: `nativeInit` fails when a method is missing

For each entry of the table, `nativeInit` calls `GetMethodID`, then `CheckException`. If the method id is null, it logs the class, name and signature with `LOGE`, and continues with the next entry so that the log names every missing method. If any is missing, `nativeInit` returns 0 before it initializes the FFI, and `initialized` stays false.

- This uses the existing result for a plugin that can't create maps, so Dart needs no change, and the spec requirement "Missing Android platform method" follows from existing behavior.
- A missing method then fails every test that creates a map, not only a test that runs the method's call site.
- `MapigradePlugin.onAttachedToEngine` still registers its callbacks and its channel with the token 0. Check during the implementation that each callback is safe with the token 0, as it is today when `FindClass` fails.
- The message of the `MapigradeCreateException` states that the native library isn't available. We accept that, because the log names the method, and the case can occur only with a defect of the package or with an application's own shrinker settings.

### D404: The consumer build inspects the classes of the shrunk APK

After the release APK is built, and when the pin provides Android libraries, `consumer_build.sh`:

1. fails unless `build/app/outputs/mapping/release/mapping.txt` exists and is not empty, which shows that R8 shrank the APK;
2. lists the methods that the APK's classes define, with `dexdump` from the Android SDK's build tools, for every `classes*.dex` of the APK;
3. fails unless that list has, for `com.greensopinion.mapigrade.MapSurface`, each name and signature of the table of D402, read from `map_texture_android.cpp` in the copy of the published archive;
4. fails unless that list has each `external` function that the native code implements, derived from the `Java_com_greensopinion_mapigrade_<class>_<method>` function names in the same file.

`scripts/check_jni_methods.py` does steps 3 and 4. A failure names the method. The script fails if it reads no entry from the table or no `Java_` function, so that a changed source format can't make the check pass with nothing checked.

- This follows the script's existing check of the macOS framework's exported symbols, and needs no emulator.
- It reads the published archive, so it also fails when the archive lacks `consumer-rules.pro`.
- `dexdump` prints JNI descriptors, which are the notation of the table, so the script compares them without a conversion. Alternative: `apkanalyzer dex packages`, which prints signatures in Java notation and would need a conversion.

### D405: The emulator suite runs on a debug build that R8 shrinks, only in CI

`packages/test_harness/android/app/build.gradle.kts` turns on `isMinifyEnabled` for the debug build type, with Android's default optimize rules and Flutter's keep rules, when the Gradle property `mapigradeHarnessMinify` is true. With `MINIFY=true` in its environment, `emulator_integration_tests.sh` sets the property through the environment variable `ORG_GRADLE_PROJECT_mapigradeHarnessMinify`, and fails unless the debug build writes a `mapping.txt` that is not empty. The emulator job sets `MINIFY=true`.

- The whole Android suite then runs with the package's keep rules, with no new test except the one below.
- Local debug builds stay unshrunk, so their build time doesn't change.
- The test harness gets no keep rule for a class of `mapigrade`. A keep rule for the harness's own code or for a test dependency is allowed, and its file states the reason.
- The suite gets one test that creates a map, pushes an opaque route over it, pops the route, and expects a new frame, and that fails when `Mapigrade.isSupported` is false on a supported device. Check first whether an existing test of the requirement "Maps hidden in a shown application sleep" already does this on Android; if one does, add only the `isSupported` assertion.

### D406: Fallback to one test on a release build

Task 4.2 measures the three shards with and without the property of D405. We keep D405 if the suite passes and the longest shard takes at most 10 minutes longer than without R8. Otherwise we turn off `MINIFY` for the suite, and the emulator job gets one more step that runs the test of D405 alone on a shrunk build, with the same check of `mapping.txt`. That step can't use a release build: `flutter drive --release` exits with "Flutter Driver (non-web) does not support running in release mode", and `flutter test` builds only the debug build type. It therefore uses the shrunk debug build of D405 for the one test file.

- Both outcomes meet the `continuous-integration` requirement of this change, so the spec does not depend on the measurement.
- The limit of 10 minutes is ours to set. The job's timeout is 90 minutes. Ask the user before applying the fallback for a reason other than the two that this decision names.
- With D403, the single test fails for any missing looked-up method, so the fallback loses coverage only of faults that appear on other code paths of a shrunk build.

## Risks / Trade-offs

- [R8 on a debug build breaks Flutter's test runner or a test dependency] → D406's fallback. Record the failure in the task.
- [A debug build checks JNI calls more strictly than a release build, so the two fail differently] → observed in task 1.1: with the keep rule of 0.2.0, the shrunk debug build aborts in `nativeInit` at the first JNI call after the failed lookup, and the release build aborts later, at the call of the missing method. With D403 neither aborts, and both report the missing method in the same way.
- [Tests skip themselves when `isSupported` is false, so a missing method passes the suite] → the test of D405 asserts `isSupported`, and task 5.1 runs the suite against the wrong keep rule and requires a failure.
- [The script reads the native source with a pattern, and a format change makes it read nothing] → the script fails on an empty list (D404), and task 5.1 checks the failure against the wrong rule.
- [`dexdump` is missing on a developer's machine] → the script states the missing tool and how to install it. The CI runner has the Android command-line tools.
- [Keeping all members of `MapSurface` keeps a member that R8 would remove] → accepted; the class is small.

## Migration Plan

Release the fix as the next patch version of `mapigrade` and `flutter_mapigrade`. Applications need no change. An application that added its own keep rule for `MapSurface` as a workaround can remove it.
