## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`.

`DetachSession` (`src/core/map_texture.cpp`) today:

1. `ReleaseSessionFrames()`.
2. `mln_render_session_detach`. If it returns `MLN_STATUS_OK`: `ServiceUntil` until the detach's `Waiter` is done. Otherwise: `mln_render_session_abandon`.
3. `DisposeSession()`.

Its callers release what the session rendered into right after it returns: `ApplySleep` releases the display buffers or keeps one image, `DestroySession` releases the buffers or the surfaces, `RecoverLostTarget` and `ReattachAtNewScale` attach a new session to the same target, and `ReplaceSessionTarget` detaches after a replacement that completed with a failure.

`AbandonSession` (design D330 of the report-failed-target-replacement change) releases the session's frames, calls `mln_render_session_abandon`, calls `mln_render_session_service_driver_work` once and ignores its status, and calls `DisposeSession()`.

The FFI's contracts (`third_party/maplibre-native-ffi-src/include/maplibre_native_c/render_session.h`):

- `mln_render_session_abandon`: "Once the call returns, the library no longer uses your graphics objects", except that a session abandoned on the thread that runs its graphics work, and driven by `MLN_RENDER_DRIVER_CALLER_GRAPHICS_THREAD`, stops using them at the next `mln_render_session_service_driver_work`. Abandon keeps the session's OpenGL objects until the process exits.
- `mln_render_session_detach`: "Once the detach completes, the library no longer uses your graphics objects". It completes with `MLN_STATUS_TARGET_LOST` when the session loses its target before the detach runs. The header doesn't list the statuses with which the call is refused; the comment of `DetachSession` records that a failed session refuses it.

## Goals / Non-Goals

**Goals:**
- After `DetachSession` returns, the session no longer uses the target's graphics objects, in each of its paths.
- A detach that doesn't complete is reported.

**Non-Goals:**
- A timeout for `ServiceUntil` (design D322 of the android-target-cleanup change).
- The same check for `EndDemands` and `AttachSession`, the other callers of `ServiceUntil`. `AttachSession` already reports a failed completion; a separate change can check an attachment that doesn't complete.
- Servicing a disposed session until the FFI no longer accepts it, which the documentation of `mln_render_session_dispose` describes. After a completed detach or an abandon with its service call, the session uses no graphics objects of the caller.

## Decisions

### D333: A refused detach ends through `AbandonSession`

`DetachSession`'s else branch calls `AbandonSession()` and returns, in place of its own `mln_render_session_abandon` call. `AbandonSession` releases the session's frames a second time, which does nothing when none is held. The abandon call then has one implementation, with the service call that the FFI's contract requires.

Alternative: add the service call to `DetachSession`'s branch. That keeps two copies of the abandon steps.

### D334: A detach that doesn't complete is a render error and ends through `AbandonSession`

After `ServiceUntil`, if the detach's `Waiter` is not done, `DetachSession` emits the render error "detach didn't complete" and calls `AbandonSession()`. The abandon completes the pending detach with `MLN_STATUS_TARGET_LOST`; the `Waiter` is kept alive by the completion's user data.

A detach whose completion ran with a failure status, which the header names as `MLN_STATUS_TARGET_LOST`, also ends through `AbandonSession()`, without a render error. The header states that the library no longer uses the caller's graphics objects for a detach that completes, and not for one that completes with a failure. No error is reported, because `RecoverLostTarget` detaches a session that has lost its target on purpose.

Alternative: dispose without the abandon, as today. `mln_render_session_dispose` abandons a session in this state itself, but on the map thread the session then uses the caller's graphics objects until a service call that the map thread never makes.

### D335: Tests record the order of the FFI calls

`ffi_redirect.h` and `ffi_wrappers.mm` get wrappers for `mln_render_session_detach`, `mln_render_session_abandon` and `mln_render_session_dispose`, which record their names in `Calls()`; the wrapper of `mln_render_session_service_driver_work` records a call only while a test asks for it, because the map thread makes that call continuously. The detach wrapper can return a failure status that a test sets, which stands for a failed session, and can replace the status that the detach completes with.

Tests in `map_texture_tests.mm`, with `FakeSurfaceTarget` and a sleep as the caller:

- A refused detach: the calls are `detach`, `abandon`, `service`, `dispose`, in this order, before `FakeSurfaceTarget::KeepImageLocked` or the buffer release runs; no render error; the map renders after the wake through a new session.
- A detach during which the service call fails: one render error "detach didn't complete", then `abandon`, `service`, `dispose`; the map renders after the wake.
- A completed detach: `detach`, `dispose`, and no `abandon`.
- A detach that completes with `MLN_STATUS_TARGET_LOST`, which the detach wrapper produces by replacing the completion's status: `detach`, `abandon`, `service`, `dispose`, and no render error.

## Risks / Trade-offs

- [The extra service call after an abandon renders or presents something] → An abandoned session has no pending graphics work: the abandon completes it with `MLN_STATUS_TARGET_LOST`. The tests check that no frame is reported between the abandon and the dispose.
- [A session that was detached before now gets abandoned, which keeps its OpenGL objects until the process exits] → Only when a service call fails during the detach, where today the session is disposed with the detach pending.
- [The change applies on every platform, and Android has no native unit tests] → The paths are in the core, which `map_texture_tests` tests; the emulator integration tests check the sleep, wake, resize and dispose paths with a completed detach.

## Migration Plan

None: no public API or C ABI changes.
