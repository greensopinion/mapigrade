## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`.

**The window path today.** On the main thread, `AndroidSurfaceTarget::WillResize` and `WillWake` (`android/src/main/cpp/map_texture_android.cpp`) call `CreateReader`, which calls `MapSurface.resize` through JNI and then `SendWindow` with the new reader's window. `SendWindow` queues a target task that runs `ReplaceWindow` on the map thread, and doesn't wait for it. `MapSurface.resize` (`android/src/main/kotlin/com/greensopinion/mapigrade/MapSurface.kt`) makes the new reader current and closes the previous reader if none of its images is open.

**The race.** `CommandQueue` (`src/core/command_queue.h`) runs commands in the order they were queued, and merges a resize only with a resize directly before it. Two resizes therefore queue window task A, resize 1, window task B, resize 2. A reader whose window the map thread hasn't received yet has never received an image, so the second `MapSurface.resize` closes reader A. Its window is then abandoned, and `ReplaceWindow(A)` fails in `eglCreateWindowSurface`, reports the error, and returns without changing the current window surface. `ReplaceWindow(B)` then runs and succeeds. The closing can also happen while the map thread is in `ReplaceWindow(A)`, before or during `eglCreateWindowSurface`.

**After a window task.** The map thread ends an outstanding frame demand, frees the slots of queued frames and sets `attach_pending_` after every target task, whether or not the task replaced the window (`MapTexture::RunTargetTask`, `src/core/map_texture.cpp`). A task that skips its window therefore leaves the map in the same state as a task whose `eglCreateWindowSurface` fails today.

## Goals / Non-Goals

**Goals:**
- No render error for a window that a later window replaced before the map thread used it.
- A failure to create the window surface of the latest window is still reported.

**Non-Goals:**
- A reader whose window the map thread renders into can be closed by a resize when none of its images is open. The display slots usually keep images open, and the app's reports contain no failure of `eglSwapBuffers` or `eglMakeCurrent`, so this change leaves that case as it is.
- Merging window tasks in the queue. The resize commands between them still run, and each is cheap.
- macOS and iOS, which have no window surface.

## Decisions

### D358: A window generation decides whether a window is stale

`AndroidSurfaceTarget` gets a `std::atomic<uint64_t>` window generation.

- `CreateReader` increments the generation on the main thread **before** it calls `MapSurface.resize`, and passes the new value to `SendWindow`, which stores it in the target task. The increment has to come before the Java call: `MapSurface.resize` closes the previous reader, and if the increment came after that, the map thread could fail on the closed window, find that its generation is still the latest, and report the error.
- `ReplaceWindow(window, generation, session)` returns without creating a surface when `generation` is older than the current generation. Its `WindowRef` then releases the window.
- When `eglCreateWindowSurface` fails, `ReplaceWindow` reports the error only if `generation` is still the current generation. Otherwise it writes the failure to logcat with `LOGW`, without the render error.

The second check relies on this order: the main thread increments the generation before it closes the reader, and the map thread finds the reader closed only through the `BufferQueue` mutex that `ImageReader.close` and `native_window_api_connect` both take. The increment therefore happens before the failure, and a load after the failure sees it. Use the default `memory_order_seq_cst` for both operations, which costs nothing measurable at one operation per resize.

Alternatives considered:

- **Keep the previous reader open until the map thread has replaced its window.** The map thread doesn't call into Java (design D130 of the android-layer-children-alignment change), so it would have to send a message to the main thread to close the reader. That changes code on both threads, and the main thread would keep up to one more reader per resize until the map thread has run.
- **Increment the generation in `SendWindow`.** This leaves the interval described above between closing the reader and the increment, in which the error is still reported.
- **Filter the error in Dart.** Dart can't tell a stale window from the latest one, so a filter would also hide real failures.

### D359: Test with resizes on the Android emulator

Android has no native unit tests, and the decision is two atomic operations in `AndroidSurfaceTarget`, so this change adds no core unit. A new integration test in `packages/test_harness/integration_test/map_texture_test.dart` calls `MapTextureController.resize` several times without a frame in between, repeats that, and expects no render error and a frame of the last physical size. Calls without a frame in between reproduce the race more reliably than layout changes, because the main thread queues the window tasks faster than the map thread runs them. Task 1.2 checks that the test fails before the fix, so that the test reproduces the defect.

## Risks / Trade-offs

- [The test passes by chance before the fix, because the map thread runs each window task before the next resize] → Task 1.2 runs it before the fix. If it doesn't fail, increase the number of resizes per burst before changing the code, and if it still doesn't fail, report that to the user before continuing.
- [A failure on a stale window hides a driver problem that would also affect the latest window] → The latest window's failure is still reported, and the stale window's failure is written to logcat.
