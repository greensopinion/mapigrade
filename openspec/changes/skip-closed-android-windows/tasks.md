Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root, and `packages/test_harness/`. Work on a new branch from `main`. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **Emulator checks**: after the user approves the run, with `adb devices` checked for a running emulator and for another session's tests first, the Android integration tests in `packages/test_harness` pass on the emulator (`scripts/emulator_integration_tests.sh`), including the resize, sleep and kept-frame tests; close the app afterwards.

## 1. Reproduction (design D359)

- [x] 1.1 Add the test `resizes in quick succession report no render error` to `packages/test_harness/integration_test/map_texture_test.dart`: load a style, collect `RenderError` events, then 20 times call `MapTextureController.resize` 5 times with different sizes without a frame or `await` between the calls, and wait for a frame between the bursts; expect no render error and a frame of the last burst's last physical size. Follow the existing resize tests for how the test waits for frames. Verify that it passes with `flutter test integration_test/map_texture_test.dart -d macos` in `packages/test_harness`.
- [x] 1.2 Run the new test on the emulator (`scripts/emulator_integration_tests.sh integration_test/map_texture_test.dart` with the other tests of the file skipped, or `flutter test --plain-name`) before the fix and verify that it fails with `eglCreateWindowSurface failed`. If it passes, increase the resizes per burst; if it still passes, stop and tell the user (design D359, Risks). Commit the test.

## 2. Android (design D358)

- [x] 2.1 In `android/src/main/cpp/map_texture_android.cpp`, add the window generation to `AndroidSurfaceTarget`: `CreateReader` increments it before `MapSurface.resize` and passes the value through `SendWindow` to `ReplaceWindow`; `ReplaceWindow` returns without creating a surface for an older generation, and after a failed `eglCreateWindowSurface` reports the render error only for the current generation and otherwise writes a `LOGW`. Update the comments of `CreateReader`, `SendWindow` and `ReplaceWindow`. Verify that the core checks pass and that the test of task 1.1 passes on the emulator.
- [ ] 2.2 Run the emulator checks and verify that they pass. Commit tasks 2.1 and 2.2 together.

## 3. Finish

- [ ] 3.1 Update `docs/architecture.md`, "Android", for the window generation and the windows that the map thread skips; search `docs/` and code comments for statements that every window task creates a window surface, and verify that no stale statement remains. Add a CHANGELOG entry to `## Unreleased` in `CHANGELOG.md`, following `~/.claude/rules/changelog-entries.md`, e.g. "Fixed: on Android, resizing a map several times in quick succession reported `MapigradeRenderException: eglCreateWindowSurface failed`, in 0.2.0-beta.6." Commit.
- [ ] 3.2 Run `openspec validate skip-closed-android-windows --strict` and verify that it passes.
