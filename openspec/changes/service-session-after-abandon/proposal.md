## Why

`MapTexture::DetachSession` ends a render session before a sleep, a reattachment, a recovery from a lost target and the teardown. Two of its paths end a session that may still use the target's graphics objects, which the caller releases next:

- **The session refuses the detach** (a failed session). `DetachSession` calls `mln_render_session_abandon` and disposes the session. The FFI's contract says that a session abandoned on the thread that services it uses the caller's graphics objects until the next `mln_render_session_service_driver_work`. `DetachSession` makes no such call. `AbandonSession`, which the report-failed-target-replacement change added, makes it.
- **The session accepts the detach and a service call fails before the detach has completed.** `ServiceUntil` leaves its loop, and `DetachSession` disposes a session whose detach is pending, without a report. The report-failed-target-replacement change fixed the same unreported outcome for the target replacement and left this caller out (its design, Non-Goals).

## What Changes

- A detach that the session refuses ends through `AbandonSession`: abandon, one service call, dispose.
- A detach that the session accepted and that has not completed when `ServiceUntil` returns is reported as a render error, and the session ends through `AbandonSession`.
- A detach that completes with a failure status ends through `AbandonSession`, without a report.
- `DetachSession`'s own copy of the abandon call is deleted.

No public Dart API, C ABI function or struct layout changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The change is in the order of FFI calls when a session ends, below the level of the `map-texture` requirements. The requirement "Failed render target replacement" already states that the system doesn't render into a released surface or texture. The change sets `skip_specs: true`.

## Impact

- `packages/mapigrade/src/core/map_texture.cpp`: `DetachSession`. The change applies on macOS, iOS and Android.
- `packages/mapigrade/test/native/`: `map_texture_tests.mm`, and wrappers for `mln_render_session_detach`, `mln_render_session_abandon` and `mln_render_session_dispose` in `ffi_redirect.h` and `ffi_wrappers.mm`.
- `docs/architecture.md`, where it describes the end of a session.
- Verification needs the macOS integration tests (`scripts/macos_integration_tests.sh`) and the Android emulator integration tests.
- Depends on the report-failed-target-replacement change (PR #33), which adds `AbandonSession`.
