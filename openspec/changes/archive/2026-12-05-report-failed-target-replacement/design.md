## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`.

**The replacement today.** `MapTexture::ReplaceSessionTarget` (`src/core/map_texture.cpp`) submits `target_->SetTarget(session_, size_, ...)` with a `Waiter` completion and calls `ServiceUntil` until the `Waiter` is done. It has three failure outcomes:

| Outcome | State of the session | Reported today |
|---------|----------------------|----------------|
| The session refuses the submit | Renders into the previous target | Yes, by `SubmitOrReport` |
| The completion runs with a failure status | Unknown to the core | Yes |
| `ServiceUntil` leaves its loop on a service error before the completion has run | The replacement is pending; the session may use either target | No: `Waiter::status` starts as `MLN_STATUS_OK` |

**Callers.** The core's resize path calls `ReplaceSessionTarget` after it has released the previous textures of a buffer target. On Android, `ReplaceWindow` (`android/src/main/cpp/map_texture_android.cpp`) sets `window_surface_` and `window_` to the new window surface and window, calls `ReplaceSessionTarget` from a target task, and then destroys the previous window surface in every outcome.

**The FFI's contracts** (`third_party/maplibre-native-ffi-src/include/maplibre_native_c/render_session.h`):

- `mln_render_session_set_target` completes with `MLN_STATUS_UNSUPPORTED` or `MLN_STATUS_NATIVE_ERROR` when the session can't render to the new target, and its documentation says to attach a new session instead.
- `mln_render_session_abandon` stops the session without running its pending graphics work. Pending work completes with `MLN_STATUS_TARGET_LOST`. For a session driven by `MLN_RENDER_DRIVER_CALLER_GRAPHICS_THREAD` that is abandoned on the thread that runs its graphics work, which is the map thread, the session stops using the caller's graphics objects at the next `mln_render_session_service_driver_work`. Abandon keeps the session's OpenGL objects until the process exits.

**Session end today.** `DetachSession` submits a detach and services the session until it completes; if the session refuses the detach, it calls `mln_render_session_abandon`. It then disposes the session and resets the frame demand. After a target task, the map thread sets `attach_pending_`, and `EnsureSession` attaches a new session when the map has none.

## Goals / Non-Goals

**Goals:**
- Every failure outcome of a replacement is reported as a render error.
- After `ReplaceSessionTarget` returns, the caller knows which target the session uses, or that the map has no session, so that it destroys only a surface that no session uses.

**Non-Goals:**
- A timeout for `ServiceUntil` (design D322 of the android-target-cleanup change).
- Findings 2, 4 and 5 of the review.
- Checking the other callers of `ServiceUntil` (`EndDemands`, `AttachSession`, `DetachSession`) for the same unreported outcome.
- Making the map display frames again after a refused replacement on Android (see Risks).
- Native unit tests that run on Android. The logic that needs tests moves to the core (D332), as `docs/refactoring.md`, "Seams", describes.

## Decisions

### D328: `ReplaceSessionTarget` returns a `TargetReplacement`

`ReplaceSessionTarget` returns an enum declared in a new header `src/core/target_replacement.h`, which includes nothing, so that `map_texture.h` and the core unit of D332 can both include it:

| Value | Meaning | The session after the return |
|-------|---------|------------------------------|
| `kCompleted` | The completion ran with `MLN_STATUS_OK` | Renders into the new target |
| `kRefused` | The session refused the submit | Renders into the previous target |
| `kSessionEnded` | The session accepted the submit, and the replacement did not complete successfully | The map has no session |

Each value tells the caller which target is unused. Alternative: return `bool`. It can't distinguish `kRefused`, where the previous target is in use, from `kSessionEnded`, where no target is in use, and `ReplaceWindow` destroys a different surface in each.

### D329: An accepted replacement that fails ends the session

- **The completion has not run** (`!replaced->Done()` after `ServiceUntil`): `ReplaceSessionTarget` emits the render error "set_target didn't complete" and abandons the session (D330). A detach is not attempted: it is ordered after the pending replacement, and the wait for it would end on the same service error.
- **The completion ran with a failure status**: `ReplaceSessionTarget` emits the render error it emits today and calls `DetachSession`. The FFI's documentation of `mln_render_session_set_target` says to attach a new session after such a failure, and a detach frees the session's OpenGL objects, which an abandon keeps.

In both cases `ReplaceSessionTarget` sets `attach_pending_`, so that `EnsureSession` attaches a new session to the current target, and returns `kSessionEnded`. `EnsureSession` clears `attach_pending_` before it attaches, so a failed attachment is reported once and is not repeated until the next target task, resize or wake.

Alternative: keep the session after a failed completion, as today. The core then doesn't know which target the session uses, and the resize path has already released the previous textures.

### D330: `AbandonSession` abandons, services once and disposes

A new private member `AbandonSession` does what `DetachSession` does, without the detach: it releases the kept partial frame and the held frames, calls `mln_render_session_abandon`, calls `mln_render_session_service_driver_work` once and ignores its status, disposes the session, sets `session_` to `MLN_HANDLE_NULL` and resets the frame demand. The service call is the point at which the FFI's contract says the session stops using the caller's graphics objects.

The steps that `DetachSession` and `AbandonSession` share (releasing frames before, disposing and resetting the demand after) move to private helpers, so that each step has one implementation. `DetachSession`'s own abandon branch keeps its current behavior; adding the service call there is not part of this change.

The abandon completes the pending replacement with `MLN_STATUS_TARGET_LOST`. The `Waiter` is kept alive by the completion's user data, so a completion that runs after `ReplaceSessionTarget` has returned is safe.

### D331: `ReplaceWindow` destroys the surface that no session uses, and logs a failure

After `ReplaceSessionTarget` returns, the window surface and window that stay current and the surface that is destroyed depend on the returned value:

| Value | Current surface and window | Destroyed |
|-------|----------------------------|-----------|
| `kCompleted` | The new surface and window | The previous surface |
| `kRefused` | Restored to the previous surface and window | The new surface |
| `kSessionEnded` | The new surface and window | The previous surface |

For `kRefused` and `kSessionEnded`, `ReplaceWindow` calls `LOGE` with the outcome. The render error event is already emitted by `ReplaceSessionTarget`, so `ReplaceWindow` doesn't call `Report`, which would emit a second event. When the owner is gone or the map has no session, the new surface and window stay current and the previous surface is destroyed, as today.

After `kSessionEnded`, the target task returns, the map thread sets `attach_pending_`, and `EnsureSession` attaches a new session to the new surface.

Alternative for `kRefused`: detach the session and attach a new one to the new surface, which would also make the map display frames again. We keep the session, because a refusal leaves it in a known state, and the reason for the refusal (for example a session that has already failed) may refuse the new attachment too.

### D332: `WindowSwap<Surface, Window>` decides which surface is destroyed

Android has no native unit tests, so the table of D331 is not implemented in `ReplaceWindow`. A new header-only core unit, `src/core/window_swap.h`, implements it as a template on the surface and window handle types. It makes no EGL call: `Finish` and `Clear` return the surface that the caller destroys together with its window, which the caller releases after it has destroyed the surface, as `ReplaceWindow` does today. An empty handle is `Surface{}`, which is `EGL_NO_SURFACE` for `EGLSurface`. It replaces the members `window_surface_` and `window_` of `AndroidSurfaceTarget`. The map thread is its only caller, so it has no lock.

| Operation | Effect |
|-----------|--------|
| `surface()`, `window()` | The current surface and window |
| `Begin(surface, window)` | The given pair becomes current; the pair that was current is remembered as the previous pair |
| `Finish(replacement)` → pair to destroy | For `kCompleted` and `kSessionEnded`: returns the previous pair. For `kRefused`: makes the previous pair current again and returns the new pair |
| `Finish()` → pair to destroy | Without a replacement, when the map has no session or the owner is gone: as `kCompleted` |
| `Clear()` → pair to destroy | Returns the current pair and leaves none; replaces the body of `DestroyWindowSurface` |

`ReplaceWindow` calls `Begin`, then `ReplaceSessionTarget`, then `Finish`, and makes the `eglCreateWindowSurface`, `eglDestroySurface` and `LOGE` calls. `SetTarget`, `WillRender` and `CanPresent` read `surface()`.

`core_tests` tests the unit with integer handles in `test/native/core/window_swap_test.cpp`, as `image_slots_test.cpp` tests `ImageSlots`. The unit follows designs D308 to D310 of the extract-core-units change: a refactoring commit that moves today's behavior (the previous surface is always destroyed) with no test changed, then a test commit with the unit at the target thresholds in `coverage_thresholds.txt`. The handling of `kRefused` is added after that, with its tests.

Alternative: an Android native test suite that runs on the emulator. It needs a second test framework and build target and fault injection into the FFI in the Android build, and each run needs the emulator.

## Risks / Trade-offs

- [After a refused replacement on Android, the session renders into the previous surface, whose `ImageReader` Kotlin has already replaced, so no new frame is displayed until the next resize or wake] → The render error and the logcat line report it. Before this change the session rendered to a destroyed surface in this case.
- [An abandon keeps the session's OpenGL objects until the process exits] → It runs only after a failed service call, and the FFI offers no other way to end a session with pending work.
- [The service call after the abandon fails again, and the FFI's contract doesn't say whether the session has stopped using the surface then] → Accepted: the previous surface is destroyed, as it is today in this case.
- [No test runs `ReplaceWindow` with a refused or failed replacement, because Android has no native unit tests] → `map_texture_tests.mm` tests each value of `TargetReplacement` with `FakeSurfaceTarget`, and `core_tests` tests the choice of the destroyed surface in `WindowSwap` (D332). `ReplaceWindow` keeps only the EGL and log calls. The emulator integration tests check the `kCompleted` path.
- [The move of `window_surface_` and `window_` into `WindowSwap` changes every method that reads them] → It is a refactoring commit of its own, which passes the emulator checks before the behavior changes.
- [The change also applies to the resize path on macOS and iOS] → The core tests cover it with `FakeBufferTarget` or `FakeSurfaceTarget`, and the macOS integration tests run after the core change.

## Migration Plan

None: no public API or C ABI changes.
