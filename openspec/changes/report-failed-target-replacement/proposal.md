## Why

A review of the android-target-cleanup change (`docs-local/android-target-cleanup-review.md`, findings 1, 3 and 6) found three defects in the replacement of a render session's target:

- `MapTexture::ReplaceSessionTarget` reports nothing when a service call fails before the replacement's completion has run. The `SwitchSession` code that android-target-cleanup removed reported this case, so this is a regression.
- The Android target destroys the previous window surface after every replacement, including one that the session refused and one that is still pending. The session can then render to a destroyed surface. The code before android-target-cleanup did the same.
- A failed window replacement on Android is no longer written to logcat.

## What Changes

- `MapTexture::ReplaceSessionTarget` returns the outcome of the replacement: completed, refused, or session ended.
- A replacement that the session accepted and that did not complete successfully is reported as a render error and ends the session. If the completion has not run, the map thread abandons the session, because the session may use either the previous or the new target. If the completion ran with a failure status, the map thread detaches the session. In both cases the map thread then attaches a new session to the current target.
- When the session refuses the replacement, the Android target restores the previous window surface and its window, and destroys the new window surface.
- The Android target writes a refused or failed window replacement to logcat.
- `ServiceUntil` gets no timeout. Design D322 of the android-target-cleanup change keeps the wait unlimited.

No public Dart API, C ABI function or struct layout changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement states what Dart observes when the replacement of the render session's target fails: a render error, no use of a released surface or texture, and a new render session when the replacement was accepted.

## Impact

- `packages/mapigrade/src/core/map_texture.cpp` and `map_texture.h`: `ReplaceSessionTarget`, `DetachSession`, and a new member that abandons the session. The change applies to the resize path on macOS and iOS too, which calls `ReplaceSessionTarget`.
- `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`: `ReplaceWindow`, and the window surface and window, which move into a new core unit.
- New headers `packages/mapigrade/src/core/target_replacement.h` and `window_swap.h`. `WindowSwap<Surface, Window>` decides which window surface the Android target destroys after a replacement, so that `core_tests` tests the decision without a device.
- `packages/mapigrade/test/native/`: `map_texture_tests.mm`, a new `core/window_swap_test.cpp`, the coverage thresholds, and a wrapper for `mln_render_session_service_driver_work` in `ffi_redirect.h` and `ffi_wrappers.mm`.
- `docs/architecture.md`, "Android", and `docs/refactoring.md`, "Seams".
- Verification needs the Android emulator integration tests. Android has no native unit tests, so no test runs `ReplaceWindow` with a refused or failed replacement; the core tests cover the decisions it uses.
