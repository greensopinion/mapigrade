Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root. Start after the report-failed-target-replacement change (PR #33) is merged, or stack the branch on it. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **macOS checks**: `scripts/macos_integration_tests.sh` passes in `packages/test_harness`.
- **Emulator checks**: after the user approves the run, and with `adb devices` checked for a running emulator first, the Android integration tests in `packages/test_harness` pass on the emulator (`scripts/emulator_integration_tests.sh`); close the app afterwards.

## 1. Test support (design D335)

- [x] 1.1 Add wrappers for `mln_render_session_detach`, `mln_render_session_abandon` and `mln_render_session_dispose` to `test/native/ffi_redirect.h` and `ffi_wrappers.mm` that record their names in `Calls()`, make the detach wrapper return a failure status that a test sets or replace the status that the detach completes with, and make the wrapper of `mln_render_session_service_driver_work` record its calls while a test asks for it; verify that the core checks pass with no test changed, and commit.
- [x] 1.2 Add a characterization test to `test/native/map_texture_tests.mm`: a sleep whose detach completes calls `detach` and `dispose`, and no `abandon`; verify that it passes against the unchanged core, and commit.

## 2. Core (designs D333, D334)

- [x] 2.1 Make `DetachSession` in `src/core/map_texture.cpp` end a refused detach through `AbandonSession` (design D333), and report a detach that hasn't completed and end it, and a detach that completed with a failure status, through `AbandonSession` (design D334); update the comment of `DetachSession` in `src/core/map_texture.h`. Verify that the existing tests pass.
- [x] 2.2 Add the tests of design D335 for a refused detach, for a detach during which the service call fails, and for a detach that completes with `MLN_STATUS_TARGET_LOST`: the order of the calls, the render error, and a frame through a new session after the wake. Commit tasks 2.1 and 2.2 together and pass the core checks and the macOS checks.

## 3. Finish

- [x] 3.1 Pass the emulator checks. Result: the user chose the Pixel in place of the emulator. 9 test files passed on the Pixel (one of them skipped as designed); the other 4 (`polyline_layer_test`, `static_alignment_test`, `style_properties_test`, `terrain_test`) were disturbed there by another session's installs of the same app and passed on the emulator.
- [x] 3.2 Update `docs/architecture.md` where it describes the end of a session; search `docs/` and code comments for `mln_render_session_abandon` and "abandon" and verify that no stale statement remains. Commit.
- [x] 3.3 Run `openspec validate service-session-after-abandon --strict` and verify that it passes.
