## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`. "The target file" is `android/src/main/cpp/map_texture_android.cpp`.

**The defect.** On the main thread, `WillResize` calls `CreateReader`, which calls `MapSurface.resize`. That makes the new reader B current and closes the previous reader A at once if A has no open image. `closeImage` and `releaseReaders` close readers by the same rule, `closeReaderIfUnusedLocked`, which doesn't consider whether the map thread uses the reader's window. The map thread replaces the window later, when it runs the queued target task. Two cases follow:

```
 Case 1: the window in use               Case 2: the window being installed
 main            map thread              main            map thread
 ----            ----------              ----            ----------
                 renders into A          resize: B       ReplaceWindow(B)
 resize: B                                                 generation is current
   close A                                                 create EGL surface on B
                 EndDemands():           resize: C
                   swap into A  <-- x      close B
                 ReplaceWindow(B)                          set_target: make a context
                                                             current on B  <-- x
```

- Case 1 is the likely cause of the reported crashes. In a burst A, B, C the map thread skips B (design D358), so it uses A until C's task runs.
- Case 2 is a possible cause of the panic "Reading GL_VERSION failed". At the pinned mln-rs commit `5674e95a8`, `make_current` only logs a failure (`crates/backends/gl/src/device.rs`), and `functions()` then reads `GL_VERSION` without a current context, which panics. D358 checks the generation before the reader is closed, so it doesn't prevent this.

**When mln-rs stops using a surface.** In `set_target`, mln-rs creates the backend of the new surface and then drops the old backend, which makes the old surface current once more. Both happen before `set_target` completes. mln-rs leaves no context current between calls, so `eglDestroySurface` destroys the surface at once. `ReplaceWindow` destroys the retired surface after `set_target` has completed, and releases its `WindowRef` after that.

## Goals / Non-Goals

**Goals:**
- No code path closes a reader whose window the map thread can still use.
- Readers are closed soon after their last use, so resizes and sleeps don't leak them.
- The map thread still never calls into Java and never waits for the main thread.
- Tests fail without the fix on every GPU driver, including the emulator's.

**Non-Goals:**
- The mln-rs panic itself: mln-rs should report a failed `make_current` as an error.
- Recovery of a session that failed with a status other than `MLN_STATUS_TARGET_LOST`.
- Tests on cloud devices. `packages/device_tests` isn't on `main`.

## Decisions

### D430: The release of the last `WindowRef` allows the reader to close

Every use of a window on the map thread already owns the window through a `WindowRef`, a `shared_ptr`: the queued target task and `WindowSwap`. The deleter of the `WindowRef` therefore runs when no use is left: after a replacement, for a skipped window, after a refused replacement or a failed `eglCreateWindowSurface`, in a sleep, and for a task that a dispose drops.

- `MapSurface.resize` takes the window generation of D358 and records, under its lock, that the reader's window is in use. `closeReaderIfUnusedLocked` doesn't close a reader whose window is in use.
- The deleter calls `ANativeWindow_release` and then posts a task to the main thread with `PostToPlatformThread`. The task calls the new `MapSurface.releaseWindow(generation)`, which removes the record and then applies `closeReaderIfUnusedLocked`.
- The deleter always posts, because it can run on either thread.
- The posted task can run after `Unregister` or after the map is destroyed. It checks `owner_.lock()` before it uses the target, then that `map_surface_` isn't null, and otherwise does nothing. The main thread is the only thread that destroys a target, so the target can't be destroyed during the task.
- If `MapSurface.resize` succeeds and `ANativeWindow_fromSurface` returns null, there is no deleter, so `CreateReader` calls `releaseWindow` itself.
- `MapSurface.release()` runs after the map thread has stopped. It clears the records and closes every reader, as today.
- The generation checks of D358 stay: they avoid EGL surfaces for replaced windows.

After a sleep, the reader can now be closed in a later turn of the main thread's looper instead of inside `WillSleep`. The images of a replaced reader also keep arriving until the reader is closed. `MapTexture::OnFrameImage` already handles images of released frames.

Alternatives considered:

- **Run the target task before `EndDemands()`.** An ordinary frame before the task can also render into the closed window, and an outstanding demand would render into the replacement.
- **Wait in `resize` for the map thread.** It blocks the UI thread for up to a frame or more per resize.
- **Keep only the previous reader open.** In a burst A, B, C the map thread still uses A.
- **Close the reader from the map thread.** The map thread would have to call into Java (design D130).
- **Keep one reader and change the size of its buffers.** It would remove window replacements, but depends on how `ImageReader` and each driver handle buffers of another size. That needs its own investigation.

### D431: Tests check whether a window's reader is closed

A driver can crash, return an error or continue when its window's reader is closed, so a test that waits for a crash or a render error can pass with the defect present. The target file instead checks the windows that the map thread uses: `ANativeWindow_getWidth` is expected to return a negative value once the reader is closed. Task 1.1 confirms this first.

The map thread counts closed windows at three points: in `WillRender` and at the start of `ReplaceWindow`, the window in use; and in `ReplaceWindow` just before `ReplaceSessionTarget`, the window being installed. The C ABI gets three functions for tests. On macOS and iOS they do nothing or return 0: `scripts/consumer_build.sh` checks that the macOS framework exports every symbol of `bindings.dart`.

| Function | Use |
|---|---|
| `map_texture_closed_windows_for_testing(reset)` | the number of closed windows counted since the last reset |
| `map_texture_set_window_delay_for_testing(ms)` | makes the map thread wait in `ReplaceWindow`, between the creation of the EGL surface and the check before `ReplaceSessionTarget`; 0 by default |
| `map_texture_open_readers_for_testing()` | the number of open readers in the process |

The checks run only after a test has reset the count, so that an application doesn't pay for a call into the buffer queue per frame. `MapSurface` reports each reader that it opens or closes to native code, which keeps the number of open readers.

### D432: Reproduce both cases without depending on timing

- **Case 1:** pause rendering with `map_texture_set_paused_for_testing`, which lets target tasks run. Resize, wait until the map thread has installed the window, and resize again. The first reader has no images, so without the fix the second resize closes it while its window is in use.
- **Case 2:** set the window delay, resize, and resize again during the delay.
- **Leaks:** after many resizes and several displayed frames, one reader is open. After a sleep that keeps nothing, and after the dispose, none is open.

A fourth test makes no use of the delay or the pause: it moves the camera before and between resizes, and resizes new maps before their first image. It expects no render error and exists to exercise real drivers.

## Risks / Trade-offs

- [`ANativeWindow_getWidth` doesn't report a closed reader] → Task 1.1 tests it before anything else depends on it. If it fails, stop and tell the user.
- [A closed reader isn't the cause of the crashes] → The fix removes a defect that the code shows in any case. Check Google Play for both crashes after the release.
- [A `WindowRef` that is never released leaks its reader until dispose] → The leak test.
- [`PostToPlatformThread` drops tasks if its setup failed] → The readers then stay open until dispose. Setup failures are already logged.
- [More memory during resizes] → At most one more reader with allocated buffers per map. A skipped window is never connected to EGL, so its reader should allocate none.
