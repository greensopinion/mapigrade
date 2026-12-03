## Context

See proposal.md for the motivation.

- iOS: the plugin's background observer calls `SetAllPaused(true)`, which sets each map's `RenderGate` and returns when no render is in progress. The map keeps its render session, its four display buffers and their Flutter textures. A memory warning queues `ReduceMemoryUse()`, which releases about 8 MiB of the 160 MiB that a full-screen map adds (`docs/limitations.md`).
- Android: the activity's stop callback calls `SetAllPaused(true)` and then `SetReadersReleased(true)`. Each `AndroidSurfaceTarget` moves the session to a 1x1 pbuffer surface (`Park`), frees the slots and closes the image readers. The start callback creates new readers and resumes. The pause and the release apply to every map in the process, whichever engine's activity stopped.
- macOS: nothing pauses or releases a map.
- The core already detaches a session and attaches a new one to the same map, without loading the style again: `ReattachAtNewScale()` and `RecoverLostTarget()`. The overlays, the feature state and the camera belong to the map, not to the session. `Teardown()` detaches the session while the gate is paused, so servicing the session's driver work for a detach submits no frame.
- On iOS, Flutter's texture cache keeps the IOSurfaces that it sampled until a flush, and it flushes only when an external texture is destroyed (flutter/flutter#197663). On macOS, nothing flushes the cache: an entry is dropped only when Flutter creates a later texture from the cache, which it does only while it rasterizes a frame that samples a texture. Each registered texture also keeps the last buffer that it sampled. flutter-maplibre unregisters its texture while asleep, and two seconds after the last unregistration registers and unregisters an empty texture to make Flutter flush (flutter-maplibre #711 and #712).

## Goals / Non-Goals

**Goals:**
- One sleep and wake mechanism in the core for the three platforms. The platforms differ only in what triggers it and in what the target releases.
- On the reference iPhone, a backgrounded app with one full-screen map passes both freeze checks.

**Non-Goals:**
- Releasing the EGL context on Android or the Metal device on macOS and iOS while a map sleeps. They hold little memory compared to the session and the buffers.
- Changing how a map is paused for a reason other than sleep. Tests still use `map_texture_set_paused_for_testing`.

## Decisions

### D289. Sleep is a state of the map, applied on the map thread in command order

`MapTexture::SetAsleep(bool)` runs on the platform thread. Going to sleep sets the render gate's pause first, which returns when no render is in progress, as `SetPaused(true)` does today, so no GPU work is submitted after it returns. It then queues a sleep command. The map thread applies the command in order with Dart's commands: it ends the outstanding demand, detaches and disposes the session, releases the held frames and the display buffers, and resets the slots. Waking queues a wake command and clears the pause. The map thread applies the wake command: a buffer target prepares a buffer set of the current size, and the map thread attaches a new session at that size, resizing the map first if the scale factor changed while it slept.

While asleep, the map thread applies Dart's commands as before: the camera, the style, overlays and feature state go to the map. A resize records the viewport and size without preparing buffers or attaching a session. Queries wait for a frame rendered after the wake, because they read the last rendered frame.

Alternative: keep the session and only release the buffers. The session's GPU memory, about 74 MB on an iPhone 13 Pro, alone exceeds the freeze cap. Alternative: release the whole map and create it again on wake. That loads the style again and loses the map state, which the specs forbid.

### D290. Sleep is per engine

The core keeps the set of engines whose maps sleep, and a flag for all engines. A map sleeps while its engine is in the set or the flag is set. A map that is created in that state goes to sleep before its first resize, so it never attaches a session until it wakes. The platforms call it as follows:
- iOS: all engines, from the background and foreground notifications. The application, not a window, goes to the background.
- Android: the engine of the plugin instance whose activity stopped or started. This replaces today's process-wide pause and release.
- macOS: the plugin computes, for each engine, whether the application is hidden or the engine's window is minimized, and puts the engine's maps to sleep while either is true. It finds the window through the registrar's view.

Alternative: process-wide sleep on every platform, as the pause is today. A minimized window on macOS would then put the maps of other windows to sleep, and an Android activity stop would put to sleep the maps of engines in other activities.

### D291. The target releases and restores its platform resources on the platform thread

`RenderTarget` gets two platform-thread hooks, called by `SetAsleep`:
- `WillSleep()`, after the sleep command is queued. The Darwin target unregisters its slot textures, and on iOS schedules the flush of Flutter's texture cache (D292). The Android target releases its reader as `ReleaseReader()` does today: it runs a target task on the map thread that destroys the window surface, waits for it, and closes the slot images and the readers. The target task runs after the sleep command, so the session is already detached, and the pbuffer parking is removed.
- `WillWake()`, before the wake command is queued. The Darwin target registers a new Flutter texture per slot and stores their IDs. The Android target creates a new reader as `RestoreReader()` does today.

The map thread attaches a session only when the map is awake, has a size, and the target can present: on Android, when the target has a window surface. A session attached on Android before the first window therefore no longer renders into the pbuffer, and the pbuffer is removed. When a window arrives and the map has no session, the map thread attaches one.

The Android trim-memory test hook, which releases and restores the readers without a sleep, is replaced by the sleep test hook.

Alternative: release the textures on the map thread. Flutter's texture registry requires the platform thread.

### D292. iOS flushes Flutter's texture cache with an empty texture

Two seconds after the last texture unregistration of a burst, the iOS plugin registers and unregisters a texture that has no buffer. Destroying it flushes Flutter's texture cache, which releases the IOSurfaces of the unregistered textures. On iOS the plugin holds a background task from the sleep until the flush, so that the app isn't suspended before it.

On macOS the empty texture doesn't flush the cache: 3 s after a sleep, 3 of the map's 4 display buffers were still alive, and 2 were alive after a wake and about 2.4 s of new frames. We accepted that on macOS Flutter's cache keeps them while the map sleeps, because the freezer that this change is for exists only on iOS, and the plugin found no other way to flush the cache. The macOS plugin doesn't schedule the flush.

Alternative: return no buffer from the textures while asleep and keep them registered. Flutter keeps the last buffer of each registered texture, and flushes only when a texture is destroyed.

### D293. Texture IDs are read from the native side

On iOS and macOS a woken map has new texture IDs. `MapTextureController.textureIds` reads the current IDs through `map_texture_texture_ids` on each access instead of keeping the list read at creation. The platform thread writes the IDs and Dart reads them on the same thread, so no lock is needed. Dart reads them only when it builds a Flutter frame. A Flutter frame built while a map sleeps shows a texture ID that isn't registered, and Flutter draws nothing for it.

Alternative: an event that reports the new IDs. Dart would have an asynchronous window in which it displays an unregistered texture after the wake.

### D294. The core reports sleeps and session attachments in its statistics

`map_texture_stats` gets `sleeps` and `session_attachments`, which count the applied sleep commands and the attached sessions. Tests use them to check that a sleep released the session and that a wake attached a new one.

### D295. A test hook measures the memory that `vm_map_freeze` counts

On iOS and macOS, `map_texture_memory_census_for_testing` walks the process's VM regions with `mach_vm_region_recurse` and counts, once per VM object, the dirty pages: resident dirty pages plus compressed pages. An object with more than one reference counts as shared, and one with a single reference counts as private, as `vm_map_freeze` counts them (maplibre/mln-rs#1275). It excludes purgeable volatile memory. The test harness's memory measurement reads it 12 s after the app goes to the background, in a release build, before and after the change.

This is an approximation: `vm_map_freeze` walks the top-level objects, and the census uses the region information that the kernel reports to the process. The pass criterion in the spec uses the census's result, and `docs/benchmarks.md` records the method.

### D296. The duration of the wake is measured, not reduced

The test harness measures the time from the wake to the first frame displayed after it, on the reference iPhone, the reference Mac and the Pixel, and `docs/benchmarks.md` records it. The change doesn't keep a frame or suppress the label fade (proposal, non-goals).

## Risks / Trade-offs

- [The detach on iOS runs after the app has entered the background. If MapLibre submits GPU work while the session is destroyed, iOS reports a background GPU error] → `Teardown()` already detaches a session in the background, which the spec scenario "Dispose while in the background" tests. The device test runs a sleep on the iPhone and checks that no render error is reported.
- [A wake right after a sleep, before the sleep command has run, queues sleep and wake in that order] → The map thread applies them in order: it detaches and then attaches. The test hook covers it with a sleep and an immediate wake.
- [The renderer rebuilds its tiles from the cache on wake, so the widget shows the style's background or nothing for a short time, and labels fade in] → Accepted (proposal). The measurement in D296 shows how long.
- [The census differs from what `vm_map_freeze` counts] → The census counts as flutter-maplibre's measurement did, so the numbers compare. A manual check on the device that the app survives a switch to memory-heavy apps confirms the result.

## Migration Plan

No migration: the public API doesn't change. `MapTextureController.textureIds` is internal to the package.
