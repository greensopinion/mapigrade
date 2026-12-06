# Architecture

This document describes the implementation on macOS and iOS (Threads, Frame path), what `MapigradeMap` adds to it (`MapigradeMap`), and how Android differs from it (Android). Paths are relative to `packages/mapigrade/`.

## Threads

```
 Dart (main isolate, platform thread)          map thread (one per map)                 Flutter raster thread
 ───────────────────────────────────           ─────────────────────────                ─────────────────────
 MapTextureController                          creates mln_runtime and mln_map, and
   loadStyleUrl/Json, resize ──► ordered queue ──┐  drives the map's mln_render_session
   setCamera (with seq) ──────► camera slot  ──┤  (caller-graphics-thread driver)
                  (both then wake the map thread)
                                               │ loop:
                                               │   wait for a wake (Dart, the session's
                                               │     wakes, completions)
                                               │   apply queued commands, then submit the
                                               │     latest camera as a command and wait
                                               │     for its completion
                                               │   if no frame demand is outstanding, Dart
                                               │   has chosen the latest ready frame, and a
                                               │   slot is free: request a frame
                                               │   service the session's driver work, which
                                               │     renders into a slot that no acquired
                                               │     frame holds
                                               │   drain the frame results: acquire the
                                               │     newest frame, wait for its producer
                                               │     sync, hold it in its slot, publish it
                                               │     as ready
   readyFrames stream ◄─ NativeCallable.listener ◄┤ frame ready (slot, camera, seq)
   build: selectNewest() (newest ready frame) ────┤ slot held; wake
     textureFrameAvailable(slot's texture)          │
     display Texture(textureIds[slot])              │                    copyPixelBuffer (slot's texture):
                                               │                                          return the slot's buffer,
   frames stream ◄── NativeCallable.listener ◄─┼──────────── frame displayed ◄─────────── free the slots chosen
                                               └◄──────── wake (slots freed) ◄───────────  before it

 FFI runtime threads: run the map's commands, publish its render updates, run completions,
 and deliver events (style loaded, loading failed, render error, idle) ──► events stream
```

Each loop iteration runs in an autorelease pool (`RunInPlatformScope`), so that Objective-C objects created on the map thread, such as each frame's command buffer, are released after the iteration. On iOS, the plugin asks the renderer to release cached resources after a memory warning; a map that sleeps (see Sleep) has no renderer, so the warning releases nothing for it.

Dart never calls MapLibre. It calls the plugin's C ABI (`src/core/map_texture_api.h`), whose functions only write to the command queue or camera slot, record Dart's choice of a frame, and wake the map thread. The FFI's runtime threads own the map and apply its commands; the map thread submits the commands, and renders on its own thread as the session's graphics thread, so that it can replace targets and prepare each frame there (design D180). Camera updates coalesce in the slot, so the map renders the latest camera only. Consecutive resizes also coalesce. The map thread waits for each camera command's completion before it services the session, so the next render includes the camera (design D181).

## Frame path

```
MapLibre (Metal) ──render──► IOSurface-backed CVPixelBuffer of a free display slot (one of four),
                             through an MTLTexture made from its IOSurface
                 ──────────► the slot's FlutterTexture.copyPixelBuffer ──► Flutter composites the
                             Texture widget of the slot that Dart chose

copyFree: false:
MapLibre (Metal) ──render──► private MTLTexture (BGRA8, one per size)
                 ──blit────► IOSurface-backed CVPixelBuffer, as above
```

The session renders on a GPU device that wraps the plugin's MTLDevice and command queue (design D221 of the port-ffi-gesture-recognizer change). Maps are copy-free by default (design D20): the session's target is a borrowed ring of the four slots' MTLTextures, in slot order, and MapLibre renders directly into them (design D182). The session chooses the slot of each frame among those whose frames the map thread doesn't hold; the map thread acquires the newest rendered frame, waits for the frame's producer sync, so that Flutter never reads a texture that the GPU is still writing, publishes the frame into its slot, and releases it with `MLN_GPU_SYNC_CPU_COMPLETE` when the slot becomes free (design D223). The session drops the rendered frames that the map thread didn't acquire. A resize ends outstanding frame demands, releases the frames, and replaces the ring (design D183). With `MapTextureController.create(copyFree: false)` or the internal layer widget `MapTextureLayer(copyFree: false)`, the ring is one private texture, and each frame is copied on the GPU into the free slot and then released (design D3b). A session renders at its map's scale factor, so a resize to another pixel ratio detaches the session, resizes the map and attaches a new session. Measurements of both modes are in `benchmarks.md`.

Each map has four display slots, each with its own buffer and its own registered Flutter texture (design D122 of the layer-children-alignment change). A slot is free, rendering, ready (it holds a finished frame that Dart hasn't chosen), or held (design D124). When a frame has rendered, the map thread reports it to Dart with its slot, camera and camera sequence number (`MapTextureController.readyFrames`). In each build, `MapigradeLayer` calls `MapTextureController.selectNewest`, which calls `map_texture_select_newest` on the platform thread. Under the `BufferState` lock, the map chooses its ready frame, which is the newest finished frame, marks the slot's texture available before the Flutter frame is rasterized, and returns the frame's slot, camera and camera sequence number; the layer displays that slot's `Texture` widget and draws its children at that camera (design D123 of the layer-children-alignment change, D139 to D141 of the synchronous-frame-choice change). The chosen frame can be newer than the last frame reported in `readyFrames`. If no frame has finished since the last choice, `selectNewest` returns null and the layer keeps the frame it chose before. A `MapTextureView` without a slot does the same.

A chosen slot stays held until Flutter presents a slot that Dart chose later, and the slot presented last stays held until Flutter presents another slot, so the map thread never renders into a buffer that Flutter may still display. A ready frame that Dart hasn't chosen is replaced by the next frame. During a resize, the buffer of the slot Dart chose last stays displayable until Dart chooses a frame of the new size (design D126). No pixels pass through CPU memory, and the copy, if any, stays on the GPU. The map renders only when MapLibre publishes a render update (each frame demand waits for one), and only after Dart has chosen the previous frame, unless it renders ahead (design D19), so it renders nothing while the map is idle.

Each displayed frame is reported to Dart with the camera and size it was rendered with and the sequence number of the camera update it was rendered with (`MapTextureController.frames`), taken from `mln_map_projection_create()` on the frame result's view. The sequence number is that of the newest camera command whose completion's render update generation the frame includes (design D181). The layer keeps the `flutter_map` camera of each of the last 32 camera updates it sent, by sequence number, and draws its `children` under its own `MapInheritedModel` at the camera of the frame it chose (designs D125 and D127). The children therefore stay exactly on the displayed map, and lag the gesture as the map does.

## Feature queries

A rendered feature query (`MapigradeController.queryRenderedFeatures`) runs against the render session's last rendered frame, not against the camera Dart set last. While the camera moves, three cameras differ: the live `flutter_map` camera, the camera of the displayed frame, and the camera of the last rendered frame, which can be ahead of the displayed one with camera prediction or while the map renders ahead. The query position is converted in two steps:

```
 tap position (logical px, flutter_map widget)
   │ Dart: worldPosition(camera of the displayed frame) per corner of the query square
   ▼
 normalized Mercator corners ──► map_texture_query_rendered_features (request id)
   │ map thread: screen position with the camera of the last rendered frame,
   │   bounds of the four corners ──► mln_render_session_query_rendered_features
   ▼
 MAP_TEXTURE_EVENT_QUERY_RESULT (request id, JSON array) ──► PendingQueries ──► Future
```

Queries wait in their own queue. Each loop iteration runs them after the frame results are handled and before the next frame demand is armed (`RunQueries`). The FFI runs a query in a later service call, and a service call can render the armed demand first, so the map thread ends the armed demand with a barrier before it converts and submits a batch, and services the session until every query of the batch has completed. The map thread records the view of each rendered frame from its frame result, including frames it doesn't publish. Results are sent in request order, and `PendingQueries` decodes a result of 64 KiB or more in another isolate and still completes queries in call order.

Feature state is set and removed with commands in the ordered queue. Because a query returns the state of the last rendered frame, the map thread holds queries until a frame has rendered with every feature-state command submitted before them. The FFI keeps feature state on the map, so it survives a style change.

## Overlays

A `MapigradeStyleOverlay` draws nothing in Flutter. It gives the map an overlay: sources, style layers and style images with the application's IDs, which the map adds to the style among the style's own layers (designs D197 to D199 of the add-mapigrade-polyline-layer change, D333 to D342 of the add-style-overlay change). A `MapigradePolylineLayer` translates its polylines (`lib/src/polyline/polyline_translation.dart`) to GeoJSON sources and line layers with IDs that start with `mapigrade-polyline-`, and builds a `MapigradeStyleOverlay` with them (design D345). Below the polyline translation, no code refers to lines.

```
 Dart (main isolate)                                       map thread
 ───────────────────                                       ──────────
 MapigradeStyleOverlay
   OverlayRegistration (OverlayHost, from MapTextureLayer or MapigradeMap)
     update: compare with what the map has
       images  ──► map_texture_overlay_set_image ─────────► ordered queue ──► OverlayState
       sources ──► map_texture_overlay_set_source ────────► ordered queue ──►   (sources, layers,
       layers  ──► map_texture_overlay_set_layers, or       ordered queue ──►    images, placement,
                   map_texture_overlay_set_layer_properties                      order key)
       removed ──► map_texture_overlay_remove_source,       ordered queue ──►
                   map_texture_overlay_remove_image
     remove    ──► map_texture_overlay_remove ────────────► ordered queue ──►
                                                                          SyncOverlays: query the
                                                                            style's layers, sources
                                                                            and images, plan the
                                                                            operations (OverlayState::
                                                                            Plan), submit them
```

`MapTextureLayer` and `MapigradeMap` provide an `OverlayHost` to their children and wrap each child in an `OverlayChildIndex`, whose index is the first part of an overlay's order key (design D200). The host keeps the overlays until the controller exists and then sends them. A registration sends only what differs from what the map has: a GeoJSON source when its data isn't the identical object, another source or an image when it isn't equal, the layer list when a layer was added, removed or reordered or the placement or the order key changed, and otherwise only the changed `paint` and `layout` properties of each layer. The host refuses an ID that another overlay of the map has. Because Flutter builds the replacement of a keyed widget before it removes the old one, a registration with such an ID waits until the end of the frame, and its widget throws a `StateError` from its next build if the other overlay still has the ID (design D334). Above 20,000 points, the polyline layer encodes its GeoJSON to bytes on a background isolate (design D339). The map thread sends GeoJSON text with `mln_map_set_geo_json_source_data`, and MapLibre parses and tiles it in the background (design D224).

Commands only change the map thread's kept state of each overlay (`OverlayState` in `src/core/overlay_state.h`). After the commands of a loop iteration, and again before `MaybeRender` requests a frame, `SyncOverlays` queries the style when the overlays changed or a style has loaded, and `OverlayState::Plan` plans the operations that make the style match the kept state: `ComputeAnchor` (`src/core/overlay.h`) resolves each placement to the layer the overlay's layers go before, and `PlanLayers` plans the layer additions, moves and removals. An overlay whose ID the style has, or whose layer names a source that neither the style nor an overlay has, is left out of the plan and reported with `MAP_TEXTURE_EVENT_OVERLAY_FAILED`, once for each style load. A layer list queried before a later style command or style load is dropped and queried again (design D199).

A style load removes every runtime source and layer. `OnEvents` counts style loads (`style_loads_`) and wakes the map thread, which installs every overlay again in the new style from the GeoJSON text it kept, without a round trip to Dart (designs D201 and D224). The FFI also removes every feature's state when a style loads, so the map thread keeps the net state of the feature-state commands (`src/core/feature_state.h`) and sets it again at the same point (design D249 of the port-ffi-gesture-recognizer change). A failed overlay operation is reported with `MAP_TEXTURE_EVENT_OVERLAY_FAILED` and the status `rejected`, which Dart reports as a `MapigradeOverlayException` (design D203, D340).

## `MapigradeMap`

`MapigradeMap` (`lib/src/map/`) displays the map with the frame path above, but MapLibre owns its camera (design D235 of the add-mapigrade-map change). `map_texture_create` takes an initial camera and limits; the map starts at that camera, Dart never writes the camera slot, and `map_texture_set_camera` is refused. Only camera commands and the FFI's gesture recognizer move the camera.

```
 Dart (main isolate, platform thread)                   map thread                 FFI runtime
 ───────────────────────────────────                    ──────────                 ───────────
 MapigradeCameraController
   jumpTo/easeTo/flyTo/fitBounds (request id) ──► ordered queue ──► camera command ──► transition
   cancelTransitions, limits ───────────────────► ordered queue ──► with an end handler
                       Future ◄── CAMERA_TRANSITION_ENDED (request id, outcome) ◄──────── ends

 MapGestureAdapter (gesture arena member)
   pointer, trackpad, wheel and key input
     ──► map_texture_gesture_handle / _tick, on the platform thread
           mln_gesture_recognizer_handle / _tick ─────────────────────────────► camera commands
     ◄── result: tick request, box zoom rectangle, events (tap, long press, notch)

 build: selectNewest() ──► frame, camera, matrix ──► MapigradeFrame ──► markers, children
```

Camera commands go through the ordered command queue, and the map thread submits each as an FFI camera command whose end handler reports `MAP_TEXTURE_EVENT_CAMERA_TRANSITION_ENDED` with the command's request id and outcome, which completes the command's `Future` (design D236).

The input adapter (`lib/src/map/gestures/map_gesture_adapter.dart`) is a gesture recognizer in a `RawGestureDetector` around the texture. It keeps each pointer's events until it wins or loses the arena, and on a win passes the kept events to the FFI's gesture recognizer in order. It accepts a pointer that moves past the pan slop or a second pointer on the map, and doesn't accept a pointer on its lift, so a child's tap recognizer wins a tap on the child (design D238). The adapter calls the recognizer on the platform thread through `map_texture_gesture_handle` and `map_texture_gesture_tick`. mln-rs allows calls from any thread, and a call doesn't wait for the map: the recognizer reads the map's last published snapshot and posts its camera moves as commands (design D237). A `Ticker` calls the tick function while the result asks for a tick every frame. Trackpad events become continuous deltas and pinches, the mouse wheel goes through `PointerSignalResolver`, and the keyboard goes through a `Focus` around the map. The recognizer decides what is a tap; when double-tap zoom is on, the adapter holds a tap for `kDoubleTapTimeout` (design D239).

`map_texture_select_newest` also returns the chosen frame's projection matrix, every field of its camera, and the clip depth convention of the device's graphics API (designs D241 and D247). The matrix is the frame result's `frame_projection`: it takes Web Mercator x and y in [0, 1] and z in meters to the frame's clip space. `MapigradeFrame` (`lib/src/map/mapigrade_frame.dart`) projects a coordinate with that matrix, in the copy of the world nearest the camera's center, and projects a position by intersecting its ray with the plane z = 0, so neither waits for the map. `MapigradeMap` provides each displayed frame through an `InheritedWidget` and through a `ValueListenable`. The render object of `MapigradeMarkers` (`lib/src/map/markers.dart`) listens to the `ValueListenable` and repaints its children with a transform per marker, without rebuilding them; it lays its children out only when they or its size change (design D242).

The map thread records the source of each FFI camera event, and each frame carries the source of the last camera event that the runtime delivered before the frame's result was handled. `cameraChanges` emits for each displayed frame whose camera differs from the previous one. After a camera event, once the map's snapshot shows no transition and no gesture, the map thread sends `MAP_TEXTURE_EVENT_CAMERA_SETTLED` with the snapshot's render update generation; `rests` emits once a displayed frame includes that generation, no pointer is down, and the recognizer asks for no tick (design D243).

`MapigradeMap` provides an `OverlayHost` and `OverlayChildIndex` to its children as `MapTextureLayer` does, so polylines work as in the layer, and attaches a `MapigradeController` with the displayed frame's camera for feature queries.

## Flutter engines

A process can run more than one Flutter engine, for example a background engine that a messaging plugin starts. Each engine registers the plugin, and texture ids are only valid in the engine that issued them, so each map registers its textures with the engine whose Dart code created it (design D153 to D157 of the multiple-flutter-engines change).

- When an engine registers the plugin, the platform code stores the engine's texture registry in a table under a token, a number that is never reused in the process. The table is guarded by a mutex.
- The plugin registers the method channel `mapigrade` with each engine. Its handler answers `engineToken` with that engine's token. Dart asks once per isolate, at the first map creation, so `MapTextureController.create` is asynchronous; `MapigradeLayer` builds an empty placeholder until the map exists.
- `map_texture_create` takes the token, the map keeps it, and `CreatePlatformRenderTarget` registers the map's textures with the token's registry. An unknown token fails the creation.
- When an engine detaches the plugin (Android `onDetachedFromEngine`, iOS `detachFromEngineForRegistrar:` when the engine is deallocated), the platform code removes the token and disposes the maps that have it (`DisposeEngineMaps`). macOS has no detach callback; its table holds the registry weakly, and a destroyed engine's undisposed maps stay until the process ends.

Memory reduction stays process-wide: it applies to every map, whichever engine created it. Sleep applies to the maps of one engine on macOS and Android, and to every map on iOS (see Sleep).

## Sleep

A map sleeps while its application is hidden, and releases its render session and display buffers then (designs D289 to D296 of the sleep-maps-when-hidden change):

- iOS: every map sleeps from the did-enter-background notification until the will-enter-foreground notification. In an app launched in the background, the maps sleep from their creation.
- macOS: the maps of an engine sleep while the application is hidden or the engine's window is minimized. A window that other windows cover doesn't put its maps to sleep.
- Android: the maps of an engine sleep while the engine's Flutter activity is stopped.

A map also sleeps while it is hidden in its shown application (designs D297 to D302 of the light-sleep-when-covered change). `MapTextureView`, which `MapigradeMap` and the layer use, calls `MapTextureController.setHidden` while Flutter disables tickers for it, as under an opaque route, or while `Visibility.of` reports it as not visible, as in a child of an `IndexedStack` that the stack doesn't show. Such a map keeps the frame Dart displays, so that Flutter displays it when the map is shown again, until Dart chooses a frame rendered after the wake. `MapRegistry` (`src/core/map_registry.h`) derives each map's sleep kind: `kKeepNothing` while all maps or the map's engine sleep, otherwise `kKeepDisplayed` while Dart reports the map hidden, otherwise `kAwake`. A change from `kKeepDisplayed` to `kKeepNothing` releases the kept frame; a map that keeps nothing stays so until it wakes, because it has no frame to keep.

`MapTexture::SetSleep()` runs on the platform thread. A sleep closes the render gate, so that no GPU work is submitted after it returns, refuses Dart's choices of frames until the wake, and queues a sleep command. The map thread applies the command in order with the other commands: it detaches and destroys the render session, and releases the display buffers and the frames in the slots, except, with `kKeepDisplayed`, the frame of the slot Dart chose last. The session uses the display buffers or the window surface until its detach completes successfully. The map thread therefore abandons a session whose detach is refused or doesn't complete successfully, and services it once, before it releases them, and it reports a detach that didn't complete as a render error (designs D333 and D334 of the service-session-after-abandon change). After queueing the command, `SetSleep` calls the target's `WillSleep()` on the platform thread, which releases what the platform holds:

- The Metal target unregisters its slot textures, except, with `kKeepDisplayed`, the texture of the slot Dart chose last; the map thread keeps that slot's buffer as the fallback that a resize also uses, which `MapTexture::Present` returns for a slot without a chosen frame (design D298). On iOS, 2 s after the last unregistration of a burst, it registers and unregisters an empty texture, which makes Flutter's texture cache release the buffers it kept, and a background task keeps the app running until then (design D292). On macOS nothing flushes the cache: it keeps the buffers until Flutter creates later textures from it, which it does only while it draws frames that sample a texture.
- The Android target runs a target task that destroys the window surface, waits for it, and closes the slots' images and the image readers. With `kKeepDisplayed`, the map thread first takes the image Flutter displays out of its slot; the target keeps it open, which keeps its reader open, calls `ImageReader.discardFreeBuffers()` on that reader, and closes the image when Dart chooses the first frame after the wake (design D299).

The map, its style, sources, overlays, feature state and camera stay in place, and the map thread keeps applying commands, such as camera changes, while the map sleeps. Feature queries wait until the first frame that the map thread publishes after the wake (design D305 of the full-frame-after-wake change).

`SetSleep(kAwake)` calls the target's `WillWake()`, which registers new slot textures for the slots it unregistered (Metal) or creates a reader of the latest size (Android), and queues a wake command. The map thread then prepares display buffers of the current size, attaches a new session at the current scale factor, and renders the latest camera. The renderer loads its tiles again from MapLibre's caches and lays out every source again, the overlays' GeoJSON included. Until that is done, MapLibre reports the frames it renders as partial (`MLN_RENDER_MODE_PARTIAL`). After a wake, the map thread doesn't publish partial frames: it keeps the newest one in its slot, unpublished, and publishes the first full frame. If no full frame arrives within 2 s of the wake, it publishes the kept partial frame then, or, if it has rendered none, the next frame it renders, and later frames as they render (designs D303 and D304 of the full-frame-after-wake change). A tile whose load failed counts as loaded, so only a request that never completes reaches the deadline. A sleep or a resize releases the kept frame. Until the first published frame after the wake, Flutter displays the kept frame of a map that was hidden in its shown application, and no map frame otherwise. The stats count the partial frames kept after wakes (`wakePartialFramesHeld`) and the wakes that reached the deadline (`wakeTimeouts`). On iOS the new textures have new ids, so `MapTextureController.textureIds` reads the current ids from the native side, and Dart reads them in each build.

The map thread attaches a session only while the map is awake, has a size, and the target can present (design D291): a surface target can present once it has a window surface, so an Android map attaches its first session when its first window arrives. The stats count the sleeps (`sleeps`) and the session attachments (`sessionAttachments`).

## Android

Android uses the same core, C ABI and Dart API. The core has two kinds of render target (`src/core/render_target.h`): macOS and iOS use the buffer target described above, and Android uses the surface target in `android/src/main/cpp/map_texture_android.cpp` (design D52 of the android-texture-vertical-slice change).

### Threads

```
 Android main thread (also Dart's UI thread)          map thread (one per map)
 ───────────────────────────────────────────          ────────────────────────
 MapTextureController.create / resize
   createImageTexture; a new ImageReader per size
   (MapSurface, JNI)
   ANativeWindow ─────────────── ordered queue ─────►  create the EGL window surface, and replace the
                                                       session's target with it (ReplaceSessionTarget)
 setCamera, loadStyleUrl ───► camera slot, queue ──►   loop as on macOS and iOS; render at most once
                                                       per display refresh interval, into a free slot:
                                                         set the frame id as presentation time,
                                                         service the session → eglSwapBuffers queues
                                                         the frame in the ImageReader

                         image listener thread (one per map)
                         ───────────────────────────────────
                         acquire the image, OnFrameImage: the frame's slot keeps
                         the image, and the frame is published
   readyFrames stream ◄── NativeCallable.listener ◄── frame ready (slot, camera, seq)
 layer build: selectNewest() ──► pushImage of the slot's image into the image texture,
   frames stream ◄── frame displayed (no display time)
                                                       Flutter raster thread takes the pushed image
 onActivityStopped ──► sleep the engine's maps ─────►  detach the session, destroy the window surface;
   (SetEngineAsleep)                                   the main thread waits for it, then closes
                                                       the images and the readers
 onActivityStarted ──► new ImageReader, wake ───────►  create the window surface, attach a new session
 onTrimMemory(≥ BACKGROUND), onLowMemory ───────────►  release cached renderer resources
```

`MapTextureController.create` and `resize` run on Android's main thread, because Dart's UI thread is merged with it. The surface target calls `MapSurface` through JNI there: it creates the image texture and, for each physical size, an `ImageReader`, whose `Surface` goes to the map thread as an `ANativeWindow` (designs D130 and D136 of the android-layer-children-alignment change). The map thread never calls into Java and never waits for the main thread. For a new window, the map thread creates an EGL window surface and calls `MapTexture::ReplaceSessionTarget`, which a resize on every platform also calls: it services the session until the replacement has completed, and gives the target the next frame's id before a service call only while a frame demand is armed. `ReplaceSessionTarget` returns the outcome of the replacement, and `WindowSwap` (`src/core/window_swap.h`) chooses from it the window surface that the map thread then destroys (designs D321 and D322 of the android-target-cleanup change, and D328 to D332 of the report-failed-target-replacement change):

- After a completed replacement, the map thread destroys the previous window surface.
- After a replacement that the session refused, the session still presents through the previous window surface, so that surface stays current and the map thread destroys the new one.
- A replacement that the session accepted and that didn't complete successfully ends the session: `ReplaceSessionTarget` abandons the session if the replacement is pending after a failed service call, and detaches it if the replacement completed with a failure. The map thread destroys the previous window surface and attaches a new session to the new one. A resize on macOS and iOS ends the session in the same cases.

A refused or failed replacement is reported to Dart as a render error, and the Android target writes it to logcat.

A resize closes the previous reader once none of its images is open. When the main thread resizes again before the map thread has received a window, it closes that window's reader, which has never received an image. Each reader therefore has a window generation, which the main thread increments before it creates the reader. The map thread skips a window whose generation is no longer the latest, and when creating a window surface fails, it reports the error to Dart only if the window is still the latest; the window task of the latest reader follows in the queue (design D358 of the skip-closed-android-windows change).

The main thread waits for the map thread only when the maps go to sleep and at dispose; to keep these waits short, each window surface has swap interval 0, so that `eglSwapBuffers` never waits for a buffer (design D53 of the android-texture-vertical-slice change).

Each `ImageReader` has a listener on a thread of its own, which passes each image to the native target (`MapTexture::OnFrameImage`). The target keeps a global reference to the image of each display slot in `ImageSlots` (`src/core/image_slots.h`), together with the images that the map thread freed, which another thread closes because the map thread makes no JNI calls, and the image that a sleep keeps; `ImageSlots` returns the images to close, and the target makes the JNI calls (design D323). It gives an image to Flutter with `pushImage`, and closes it when its slot becomes free, under the `BufferState` lock, so the three are ordered (design D135).

The plugin class registers activity lifecycle callbacks. When the Flutter activity of the plugin's engine stops, the engine's maps go to sleep, and when it starts again, they wake (see Sleep). The map and its style stay in place; the renderer's loaded tiles don't.

### Frame path

```
MapLibre (OpenGL ES) ──render──► EGL window surface on the ImageReader's Surface
                     ──eglSwapBuffers──► ImageReader HardwareBuffer ──► listener acquires the Image
                                         ──► slot ──selectNewest──► pushImage ──► Flutter samples it as a Texture widget
```

The session renders on a GPU device that wraps an EGL context of the map thread (FFI preset `android-arm64`, design D222 of the port-ffi-gesture-recognizer change). It makes a context of its own in that context's share group, makes it current on the window surface for each frame, and renders directly into the `ImageReader`'s `HardwareBuffer`s, so the plugin makes no copy and no pixels pass through CPU memory. `copyFree: false` has no effect on Android.

Android has six display slots, which share the one image texture, so `MapTextureController.textureIds` has six equal ids (designs D133 and D135). Before each render, the map thread records the frame id in the slot, and before every service call it sets the next frame's id as the presentation time, because any service call can present the frame (design D184). The listener matches each image to its slot by that timestamp. The image can arrive before the service call returns; the map thread then publishes the frame when the frame result arrives (design D131). When the session loses its surface target, the map thread attaches a new session to the current surface (design D184). When a frame is published, Dart receives the frame-ready report, which starts a build of the layer; in each build the layer chooses the newest ready frame, as on macOS and iOS. `map_texture_select_newest` gives the frame's image to the texture on the main thread, before the Flutter frame is rasterized, and sends the frame-displayed report, which has no display time (design D132).

Flutter gives the plugin no call when it has finished with an image, so a chosen slot becomes free when Dart has chosen three later frames; its image is then closed (design D133). The map thread starts a render no earlier than one display refresh interval after the previous one, and doesn't wait for Dart's choice; a ready frame that Dart hasn't chosen is replaced by the next one (design D134). Deferred renders are counted in `interval_waits`.

Dart finds the plugin's functions through the build hook `hook/build.dart`, which names `libmapigrade.so` as the bindings' code asset. [packaging.md](packaging.md) describes how the APK contains the libraries.
