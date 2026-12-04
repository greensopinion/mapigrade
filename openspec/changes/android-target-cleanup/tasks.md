Paths are relative to `packages/mapigrade/`, except `scripts/` and `openspec/`, which are at the repository root. Start after `extract-core-units` is applied. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **Emulator checks**: after the user approves the run, and with `adb devices` checked for a running emulator first, the Android integration tests in `packages/test_harness` pass on the emulator (`scripts/emulator_integration_tests.sh`), including the sleep, kept-frame and resize tests; close the app afterwards.

## 1. Session target replacement (designs D321, D322)

- [ ] 1.1 Add a characterization test to `test/native/map_texture_tests.mm` with `FakeSurfaceTarget`: a resize while a demand is armed gives `WillRender` the next frame's id before the service call that completes the target replacement; verify that it passes against the unchanged core, and commit.
- [ ] 1.2 Extract `MapTexture::ReplaceSessionTarget` from the resize path in `src/core/map_texture.cpp`, with the resize path calling it; commit and pass the core checks and `flutter test integration_test -d macos` in `packages/test_harness`, with no file under `test/` changed (design D308 of extract-core-units).
- [ ] 1.3 Add a test of `ReplaceSessionTarget` called from a target task of `FakeSurfaceTarget`: the replacement completes before the task returns, `WillRender` is called only while a demand is armed, and a refused replacement is reported as a render error; commit and pass the core checks.
- [ ] 1.4 Make `ReplaceWindow` call `ReplaceSessionTarget` and delete `SwitchSession`, as one commit whose message names the two behavior changes of design D322; pass the core checks and the emulator checks.

## 2. Image bookkeeping (design D323)

- [ ] 2.1 Move the slots' images, the deferred images, the kept image and `deferred_mutex_` into `src/core/image_slots.h` as `ImageSlots<Handle>`, with the Android target closing the returned handles in the current order; commit and pass the core checks and the emulator checks, with no file under `test/` changed.
- [ ] 2.2 Add `test/native/core/image_slots_test.cpp` with integer handles: publish, display, keep, free with and without a `JNIEnv`, the deferred and kept images, `TakeAll`, and that each handle is returned to close exactly once; add `image_slots.h` to `coverage_thresholds.txt` at the target; commit and pass the core checks.

## 3. Finish

- [ ] 3.1 Update `docs/architecture.md`, "Android", and `docs/refactoring.md`, "Seams", for `ReplaceSessionTarget` and `ImageSlots`; search `docs/` and code comments for `SwitchSession` and the moved method names and verify that no stale reference remains. Commit.
