## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`.

**Window replacement.** `MapSurface.resize` (Kotlin) and `WillWake` create a reader whose window `SendWindow` passes to the map thread as a target task. On the map thread, `ReplaceWindow` creates an EGL window surface, makes it current in `window_surface_`, and calls `SwitchSession(session, size, surface)`, then destroys the previous surface. `SwitchSession` calls `mln_render_session_set_target` with its own completion, which stores the status minus 1000 in an atomic, and loops at most 2,000 times: `WillRender(next_frame_id_)` when `next_frame_id_ != 0`, one `mln_render_session_service_driver_work`, and a 1 ms sleep. It reports an error if the replacement didn't complete.

The core does the same in its resize path (`map_texture.cpp`, after `size_ = size`): `target_->SetTarget` with a `Waiter` completion, then `ServiceUntil`, which calls `WillRender(next_frame_id_)` only while a demand is outstanding and not stale, and waits for a wake (1 ms) between service calls, without a limit.

On a resize, `WillResize` creates the reader of the new size first, so `ReplaceWindow` runs at the old size, and the core's resize then calls `SetTarget` at the new size on the new surface. The session's target is therefore set twice per resize, by design of the existing code. This change keeps that.

**Image bookkeeping.** `AndroidSurfaceTarget` keeps `images_` (one global reference per slot, guarded by the `BufferState` lock, and read without it in `Unregister` after the map thread has stopped), and, under `deferred_mutex_`, `deferred_images_` (images that the map thread freed and can't close, because it has no `JNIEnv`) and `kept_image_` (the image a sleep keeps for Flutter, design D299 of the light-sleep-when-covered change). `OnFrameImage`, `FrameAvailable`, `KeepImageLocked`, `SlotFreed`, `WillSleep`, `CloseDeferredImages`, `CloseKeptImage`, `CloseImage` and `Unregister` change them.

## Goals / Non-Goals

**Goals:**
- One implementation of the session target replacement, in the core.
- The image bookkeeping's transitions are testable in `core_tests` without a device.

**Non-Goals:**
- Removing the first of the two set_target calls per resize.
- Changing which thread closes an image, or the scope of the `BufferState` lock or `deferred_mutex_`.
- Changes to the Kotlin code or to the Darwin targets.

## Decisions

### D321: `MapTexture::ReplaceSessionTarget` replaces `SwitchSession`

A new public member, map thread only: `ReplaceSessionTarget()` sets the session's target to `target_->SetTarget(session_, size_, ...)` and services the session through `ServiceUntil` until the replacement has completed, reporting a refusal or a failed completion as a render error, as the resize path does. The resize path calls it in place of its own code. `ReplaceWindow` sets `window_surface_` and calls it through the owner; the previous surface is still destroyed after it returns. `SwitchSession` is deleted.

`ReplaceWindow` runs inside a target task with the task's `session` and `size`, which are the owner's `session_` and `size_`, so `SetTarget` builds the same target from `window_surface_` as `SwitchSession` built from its arguments.

### D322: The Android replacement takes the core's two behaviors

The change of D321 is one commit that changes behavior, and only in these two ways, which can't be separated without a temporary parameter:

- The wait is no longer limited to 2 s. The core's resize path, macOS and iOS already wait without a limit, and a limit that ends the wait leaves the session with a pending replacement while the caller destroys the surface it may still use.
- `WillRender` is called before a service call only while a demand is outstanding and not stale. The core applies this condition in every other service call on every platform; outside a demand, the service call renders no frame for the id to label.

Alternative: keep both Android behaviors through parameters of `ServiceUntil`. That keeps two rules for one operation, which is the cost this change removes.

### D323: `ImageSlots<Handle>` keeps the image bookkeeping

`src/core/image_slots.h` defines a template on the handle type with the image of each slot, the deferred images and the kept image. It makes no JNI call: each operation returns the handles that the caller closes, and the Android target closes them with `MapSurface.closeImage` and `DeleteGlobalRef` as now.

| Operation | Thread and lock | Replaces |
|-----------|-----------------|----------|
| `Publish(slot, handle)` → deferred to close | listener thread, caller holds the `BufferState` lock | `OnFrameImage`'s callback |
| `Displayed(slot)` → image to push, deferred and kept to close | main thread, `BufferState` lock | `FrameAvailable` |
| `KeepLocked(slot)` | map thread, `BufferState` lock | `KeepImageLocked` |
| `Freed(slot, can_close)` → image to close, or none after deferring it | any, `BufferState` lock | `SlotFreed` |
| `TakeDeferred()`, `TakeKept()`, `Kept()` | any | `CloseDeferredImages`, `CloseKeptImage`, the read in `WillSleep` |
| `TakeAll()` | the disposing thread, after the map thread has stopped | the loops in `Unregister` |

`deferred_mutex_` moves into the class and guards the deferred and kept images as now. The slots' images stay guarded by the caller's `BufferState` lock; the class comment states it, and `TakeAll()` keeps `Unregister`'s read without it. The order of the close calls in each method is kept.

### D324: Safety net

Before the extraction, a characterization test in `map_texture_tests.mm` with `FakeSurfaceTarget` checks that a resize while a demand is armed gives `WillRender` the next frame's id before the service call that completes the replacement. After it, a test calls `ReplaceSessionTarget` from a target task of `FakeSurfaceTarget`. Android has no native unit tests, so each commit also passes the Android integration tests on the emulator (`scripts/emulator_integration_tests.sh`, or `flutter test integration_test -d <Android id>` in `packages/test_harness`), including the sleep, kept-frame and resize tests. `ImageSlots` follows D308 to D310 of the extract-core-units change: a refactoring commit, then a test commit at the target thresholds.

## Risks / Trade-offs

- [Without the 2 s limit, a replacement whose completion never runs blocks the map thread, and with it dispose] → The core's resize path has the same wait; the emulator integration tests include dispose during and after resizes.
- [The narrower `WillRender` condition leaves a frame without its id, so `OnFrameImage` can't match its image to a slot] → The frame-id tests on the emulator, and `unknown_frame_reported_`, which reports such a frame as a render error.
- [An image is closed on the wrong thread or twice] → The core tests of `ImageSlots` check each handle is returned once; the emulator sleep tests run every path.
- [Emulator runs take long and need approval] → Ask before each device run; run the emulator integration tests once per commit.

## Migration Plan

None: no public API or C ABI changes.
