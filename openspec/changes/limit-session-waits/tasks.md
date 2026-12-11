Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root. Work on a new branch from `main`. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **macOS checks**: `flutter test integration_test -d macos` in `packages/test_harness` passes.
- **Emulator checks**: after the user approves the run, and with `adb devices` checked for a running emulator first, the Android integration tests in `packages/test_harness` pass on the emulator (`scripts/emulator_integration_tests.sh`), including the multiple-engines, sleep and resize tests; close the app afterwards.

## 1. Test support

- [x] 1.1 Add an option to `FakeSurfaceTarget` in `test/native/map_texture_tests.mm` that accepts a replacement (`SetTarget` returns `MLN_STATUS_OK`) and never runs its completion, keeping the completion so that its user data is released when the target is destroyed; do the same for `Attach`. Add `SetServiceWaitTimeoutForTesting` to `src/core/map_texture.h` and `map_texture.cpp` (design D474), unused yet. Verify that the core checks pass with no existing test changed.

## 2. Limit of every `ServiceUntil` wait (designs D474, D475)

- [x] 2.1 Make `ServiceUntil` in `src/core/map_texture.cpp` end 5 s after the call when its completion hasn't run, or after the limit that `SetServiceWaitTimeoutForTesting` sets; update its comment in `map_texture.h`. Make `AttachSession` treat an attach whose completion hasn't run as failed: emit "attach didn't complete", call `AbandonSession` and return false (design D475).
- [x] 2.2 Add tests with a limit of 200 ms: a replacement that never completes gives one "set_target didn't complete" render error, and a frame rendered afterwards through a new session (`session_attachments` increases by one) without a second style load; an attach that never completes gives one "attach didn't complete" render error, an abandon in `ffi_wrappers::session_end_calls`, and no frame until the next resize, after which the map renders. Commit tasks 2.1 and 2.2 together and pass the core checks and the macOS checks.

## 3. End of the waits of a disposed map (design D476)

- [ ] 3.1 Give `ServiceUntil` a parameter that says whether `disposed_` ends the wait; `DetachSession` passes false and every other caller true. Add a test with the default limit of 5 s: `map_texture_dispose` on a map whose replacement never completes, then `map_texture_wait_for_releases_for_testing(2000)` returns 1, `FakeSurfaceTarget::unregistered` is set, and no event of the map is recorded after the dispose. Commit and pass the core checks.

## 4. Limit of `DisposeEngineMaps` (design D477)

- [ ] 4.1 Make `DisposeEngineMaps` in `src/core/map_texture_api.cpp` call `FinishReleases` with a `timeout_ms` of 1000, and update the comments of `DisposeEngineMaps` and `FinishReleases` in `src/core/map_texture.h`. Add a test that blocks the map thread in a target task, as `DisposeReturnsWhileMapThreadIsBlocked` does, and checks that `DisposeEngineMaps` returns within 1500 ms with `FakeSurfaceTarget::unregister_calls == 0`, and that after the task is unblocked and `RunPlatformTasks` runs, `unregister_calls == 1`. Verify that `DisposeEngineMapsDisposesOnlyThatEngine` and `DisposeEngineMapsFinishesEarlierDispose` pass unchanged. Commit and pass the core checks.
- [x] 4.2 Read Flutter's `FlutterRenderer.ImageTextureRegistryEntry.release()` and `FlutterJNI.unregisterTexture` at the Flutter version in `packages/test_harness`, and record in design D477 what happens when `MapSurface.release()` runs after the engine has detached from its JNI. If it does more than throw an exception that `CheckException` clears, stop and ask the user before continuing.

## 5. Finish

- [ ] 5.1 Update `docs/architecture.md`, "Android", where it says that the main thread waits for the map thread when an engine detaches the plugin, for the 1 s limit; search `docs/` and code comments for statements that `ServiceUntil` or the detach of an engine waits without a limit, and for D322's unlimited wait, and verify that no stale statement remains. Commit.
- [ ] 5.2 Add a 1.0.1 entry to `CHANGELOG.md`, following `~/.claude/rules/changelog-entries.md`: fixed, an Android app could stop responding while its activity was destroyed, and a map could stop rendering after a resize, in 1.0.0 and earlier versions (check with `git log -S` which version first had each unlimited wait, and name it). Commit.
- [ ] 5.3 Run the emulator checks and the macOS checks on the final commit, and `openspec validate limit-session-waits --strict`; verify that all pass.
