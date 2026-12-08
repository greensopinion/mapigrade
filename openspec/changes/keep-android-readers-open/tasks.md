Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root, and `packages/test_harness/`. Work on the branch `keep-android-readers-open`, from `origin/main`. Leave all changes uncommitted until the user asks for a commit. Stage files by name, because the checkout has untracked files of other changes. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **Emulator**: check `adb devices` for a running emulator and for another session's tests first, and close the app afterwards.

## 1. Reproduction (designs D431 and D432)

- [x] 1.1 Confirm, with temporary code on the emulator, that `ANativeWindow_getWidth` returns a positive value for the window of an open reader, also without any frame, and a negative value after `ImageReader.close`. Remove the code. If it doesn't, stop and tell the user.
- [x] 1.2 Add the three functions for tests of design D431 to `src/core/map_texture_api.h`, the target file, `MapSurface.kt` and `lib/src/texture/`. Verify that `flutter analyze --fatal-infos` passes, that the core checks pass, and that `scripts/consumer_build.sh <work-dir> android` passes its JNI method check.
- [x] 1.3 Add the tests of cases 1 and 2 (design D432) to `packages/test_harness/integration_test/map_texture_test.dart`, for Android only. Restore the pause and the delay in a tear-down. Run them on the emulator without the fix and verify that each fails because the count of closed windows isn't 0. If either passes, stop and tell the user.
- [x] 1.4 Add the leak test and the test on real drivers (design D432). Run both on the emulator without the fix and record the results. The leak test should pass, apart from how soon readers are closed.

## 2. Fix (design D430)

- [x] 2.1 In `MapSurface.kt`, add the generation to `resize`, add `releaseWindow`, and keep readers open whose windows are in use. In the target file, update `kMapSurfaceMethods`, with each entry on one line, and add the deleter and the task that it posts. Update the KDoc and the comments about when a reader is closed. Verify that the tests of tasks 1.3 and 1.4 pass on the emulator.
- [x] 2.2 Run `DEVICE=<emulator id> ../../scripts/emulator_integration_tests.sh` from `packages/test_harness` and verify that all Android integration tests pass, including the sleep, kept-frame, lifecycle and memory tests, without "received an image of unknown frame". "rapid camera updates do not build up a backlog" is known to fail on a software-rendered emulator.
- [x] 2.3 Run `map_texture_test.dart` on a physical Android device, unlocked and with its screen on, and verify that it passes. Close the app afterwards. If no device is connected, ask the user.
- [x] 2.4 Verify that `flutter analyze --fatal-infos`, the core checks and `scripts/consumer_build.sh <work-dir> android` pass.

## 3. Finish

- [x] 3.1 Update `docs/architecture.md`, "Sleep" and "Android": when a reader is closed, and the task that the map thread posts to the main thread. Update the header comment of the target file. Search `docs/` and code comments for statements that a resize or sleep closes a reader at once, and verify that none remains.
- [x] 3.2 Add an entry under "Unreleased" in `CHANGELOG.md`, following `~/.claude/rules/changelog-entries.md`, e.g. "Fixed: on Android, an app could crash when a map was resized, in 0.2.2-beta.2 and earlier." Verify that it names nothing outside the public API.
- [x] 3.3 Run `openspec validate keep-android-readers-open --strict` and verify that it passes.
