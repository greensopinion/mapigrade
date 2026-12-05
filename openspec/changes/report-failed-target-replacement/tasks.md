Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root. Work on a new branch from `main`. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **Emulator checks**: after the user approves the run, and with `adb devices` checked for a running emulator first, the Android integration tests in `packages/test_harness` pass on the emulator (`scripts/emulator_integration_tests.sh`), including the sleep, kept-frame and resize tests; close the app afterwards.

## 1. Test support

- [x] 1.1 Add a wrapper for `mln_render_session_service_driver_work` to `test/native/ffi_redirect.h` and `ffi_wrappers.mm` that forwards to the FFI, or returns a failure status that a test sets for the next calls; verify that the core checks pass with no test changed.
- [x] 1.2 Make `FakeSurfaceTarget::SetTarget` in `test/native/map_texture_tests.mm` able to complete a replacement with a failure status that a test sets; verify that the core checks pass with no test changed.

## 2. Core (designs D328, D329, D330)

- [x] 2.1 Extract the steps that `DetachSession` runs before the detach and after it (dispose, demand reset) into private helpers in `src/core/map_texture.cpp`, with no behavior change; commit and pass the core checks with no file under `test/` changed.
- [ ] 2.2 Add `AbandonSession` (design D330), and add `src/core/target_replacement.h` and make `ReplaceSessionTarget` return `TargetReplacement` (design D328) and end the session as design D329 describes; update the comment of `ReplaceSessionTarget` in `src/core/map_texture.h`. Verify that the existing tests pass.
- [ ] 2.3 Extend `TargetTaskReplacesSessionTarget` in `test/native/map_texture_tests.mm`, or add tests beside it, for each value: `kCompleted` with no render error; `kRefused` with one render error and the session kept; a service failure before the completion gives one "set_target didn't complete" render error, `kSessionEnded`, and a frame rendered afterwards through a new session (`session_attachments` in the stats increases by one) without a second style load; a failed completion gives one render error with the failure's message, `kSessionEnded`, and a frame through a new session. Add a test of a resize whose replacement doesn't complete. Commit tasks 2.2 and 2.3 together and pass the core checks and `flutter test integration_test -d macos` in `packages/test_harness`.

## 3. `WindowSwap` (design D332)

- [ ] 3.1 Move `window_surface_` and `window_` of `AndroidSurfaceTarget` into `src/core/window_swap.h` as `WindowSwap<Surface, Window>` with `surface()`, `window()`, `Begin`, `Finish()` without a replacement, and `Clear`, with today's behavior: the previous surface is always destroyed. `ReplaceWindow` ignores the value that `ReplaceSessionTarget` returns. Commit and pass the core checks and the emulator checks, with no file under `test/` changed (design D308 of extract-core-units).
- [ ] 3.2 Add `test/native/core/window_swap_test.cpp` with integer handles: the first `Begin` and `Finish` return no surface to destroy; a second `Begin` and `Finish` return the previous surface and release the previous window; `Clear` returns the current surface and leaves no surface or window. Add `window_swap.h` to `coverage_thresholds.txt` at the target; commit and pass the core checks.

## 4. Android (designs D331, D332)

- [ ] 4.1 Add `Finish(replacement)` to `WindowSwap` with the table of design D331, and its tests in `window_swap_test.cpp`: `kCompleted` and `kSessionEnded` return the previous surface and keep the new pair current; `kRefused` returns the new surface, makes the previous pair current again and releases the new window; `kRefused` at the first replacement leaves no surface. Verify that the core checks pass.
- [ ] 4.2 Make `ReplaceWindow` in `android/src/main/cpp/map_texture_android.cpp` pass the value that `ReplaceSessionTarget` returns to `Finish`, destroy the surface that `Finish` returns, and call `LOGE` on `kRefused` and `kSessionEnded`; update its comment. Commit tasks 4.1 and 4.2 together and pass the core checks and the emulator checks.

## 5. Finish

- [ ] 5.1 Update `docs/architecture.md`, "Android", for the outcomes of `ReplaceSessionTarget` and the surface that `ReplaceWindow` destroys, and `docs/refactoring.md`, "Seams", for `WindowSwap`; search `docs/` and code comments for `window_surface_`, `window_`, and statements that the previous surface is always destroyed, and verify that no stale reference remains. Commit.
- [ ] 5.2 Run `openspec validate report-failed-target-replacement --strict` and verify that it passes.
