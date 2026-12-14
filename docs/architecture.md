# Architecture

This document describes the implementation on macOS and iOS (Threads, Frame path), what `MapigradeMap` adds to it (`MapigradeMap`), how Android differs from it (Android), and how an app gets the native libraries (Packaging). Paths are relative to `packages/mapigrade/`.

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

On iOS, the plugin asks the renderer to release cached resources after a memory warning.

Dart never calls MapLibre. It calls the plugin's C ABI (`src/core/map_texture_api.h`), most of whose functions only write to the command queue or camera slot, or record Dart's choice of a frame, and wake the map thread. The functions for gestures and for conversions on the drawn ground (see `MapigradeMap`) call the FFI on the platform thread. The FFI's runtime threads own the map and apply its commands; the map thread submits the commands, and renders on its own thread as the session's graphics thread, so that it can replace targets and prepare each frame there (design D180). Camera updates coalesce in the slot, so the map renders the latest camera only, and the map thread waits for each camera command's completion, so that the next render includes the camera (design D181). Consecutive resizes also coalesce.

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

The session renders on a GPU device that wraps the plugin's MTLDevice and command queue (design D221 of the port-ffi-gesture-recognizer change). Maps are copy-free by default (design D20): MapLibre renders directly into the MTLTextures of the four slots (design D182). The map thread waits until the GPU has finished a frame before it publishes the frame, so that Flutter never reads a texture that the GPU is still writing, and gives the texture back to the session when the slot becomes free (design D223). A resize replaces the textures (design D183). With `MapTextureController.create(copyFree: false)`, MapLibre renders into one private texture, and each frame is copied on the GPU into a free slot (design D3b). Measurements of both modes are in `benchmarks.md`.

Each map has four display slots, each with its own buffer and its own registered Flutter texture (design D122 of the layer-children-alignment change). A slot is free, rendering, ready (it holds a finished frame that Dart hasn't chosen), or held (design D124). When a frame has rendered, the map thread reports it to Dart (`MapTextureController.readyFrames`), which starts a build. In each build, `MapigradeLayer` calls `MapTextureController.selectNewest`, which synchronously chooses the newest finished frame and returns its slot, camera and camera sequence number; the layer displays that slot's `Texture` widget and draws its children at that camera (design D123 of the layer-children-alignment change, D139 to D141 of the synchronous-frame-choice change). If no frame has finished since the last choice, the layer keeps the frame it chose before.

A chosen slot stays held until Flutter presents a slot that Dart chose later, and the slot presented last stays held until Flutter presents another slot, so the map thread never renders into a buffer that Flutter may still display. A ready frame that Dart hasn't chosen is replaced by the next frame. During a resize, the buffer of the slot Dart chose last stays displayable until Flutter presents a frame of the new size (design D126). No pixels pass through CPU memory, and the copy, if any, stays on the GPU. The map renders only after MapLibre publishes a render update, during a transition, or after its render target changes, and only after Dart has chosen the previous frame, unless it renders ahead (design D19), so it renders nothing while the map is idle.

Each displayed frame is reported to Dart with the camera and size it was rendered with and the sequence number of the camera update it was rendered with (`MapTextureController.frames`). The layer keeps the `flutter_map` camera of each recent camera update it sent, by sequence number, and draws its `children` under its own `MapInheritedModel` at the camera of the frame it chose (designs D125 and D127). The children therefore stay exactly on the displayed map, and lag the gesture as the map does.

## Feature queries

A rendered feature query (`MapigradeController.queryRenderedFeatures`) runs against the render session's last rendered frame, not against the camera Dart set last. While the camera moves, three cameras differ: the live camera, the camera of the displayed frame, and the camera of the last rendered frame, which can be ahead of the displayed one with camera prediction or while the map renders ahead. The query position is converted in two steps:

```
 tap position (logical px, map widget)
   │ Dart: world position on the displayed frame, per corner of the query square
   ▼
 normalized Mercator corners ──► map_texture_query_rendered_features (request id)
   │ map thread: screen position on the last rendered frame,
   │   bounds of the four corners ──► mln_render_session_query_rendered_features
   ▼
 MAP_TEXTURE_EVENT_QUERY_RESULT (request id, JSON array) ──► PendingQueries ──► Future
```

The layer's map has no pitch, so both steps use the frame's camera. A `MapigradeMap` can be pitched, so both steps use the frame's projection matrix.

Queries wait in their own queue. The map thread runs them between frames, so that the frame whose positions it converts to is the frame that the FFI queries (`RunQueries`). Queries complete in call order.

Feature state is set and removed with commands in the ordered queue. Because a query returns the state of the last rendered frame, the map thread holds queries until a frame has rendered with every feature-state command submitted before them. A style load removes the feature state, and the map thread sets it again (see Overlays).

## Overlays

A `MapigradeStyleOverlay` draws nothing in Flutter. It gives the map an overlay: sources, style layers and style images with the application's IDs, which the map adds to the style among the style's own layers (designs D197 to D199 of the add-mapigrade-polyline-layer change, D333 to D342 of the add-style-overlay change). A `MapigradePolylineLayer` translates its polylines (`lib/src/polyline/polyline_translation.dart`) to GeoJSON sources and line layers with IDs that start with `mapigrade-polyline-`, and builds a `MapigradeStyleOverlay` with them (design D345). Below the polyline translation, no code refers to lines.

```
 Dart (main isolate)                                       map thread
 ───────────────────                                       ──────────
 MapigradeStyleOverlay
   OverlayRegistration (OverlayHost, from MapTextureLayer or MapigradeMap)
     compare with what the map has
       changed sources, layers, images ──► ordered queue ──► OverlayState: what each overlay has
                                                             SyncOverlays: query the style, plan
                                                               the operations, submit them
```

`MapTextureLayer` and `MapigradeMap` provide an `OverlayHost` to their children. The host keeps the overlays until the controller exists and then sends them. The order of the children determines the order in which the map draws their overlays (design D200). A registration sends only what differs from what the map has. The host refuses an ID that another overlay of the map has (design D334). The polyline layer encodes large GeoJSON on a background isolate (design D339), and MapLibre parses and tiles GeoJSON in the background (design D224).

Commands only change the map thread's kept state of each overlay (`OverlayState` in `src/core/overlay_state.h`). When the overlays changed or a style has loaded, `SyncOverlays` queries the style before the next frame is requested, plans the operations that make the style match the kept state, and submits them (design D199). An overlay that can't be installed, because the style already has one of its IDs or because a source that its layers name doesn't exist, is left out and reported to Dart.

A style load removes every runtime source and layer, and every feature's state. The map thread keeps both, and installs the overlays and sets the feature state again in the new style without a round trip to Dart (designs D201 and D224, and D249 of the port-ffi-gesture-recognizer change). A source, layer or image of an overlay that MapLibre rejects is reported to Dart too, and Dart reports each failure as a `MapigradeOverlayException` (designs D203 and D340).

## `MapigradeMap`

`MapigradeMap` (`lib/src/map/`) displays the map with the frame path above, but MapLibre owns its camera (design D235 of the add-mapigrade-map change). The map is created with an initial camera and limits, and Dart never writes the camera slot. Only camera commands and the FFI's gesture recognizer move the camera.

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

Camera commands go through the ordered command queue. When the FFI reports that a command's transition has ended, the command's `Future` completes with the outcome (design D236).

The input adapter (`lib/src/map/gestures/map_gesture_adapter.dart`) is a member of Flutter's gesture arena. It keeps each pointer's events until it wins or loses the arena, and on a win passes the kept events to the FFI's gesture recognizer in order. It never wins a pointer by its lift, so a child's tap recognizer wins a tap on the child (design D238). The adapter calls the recognizer on the platform thread, and a call doesn't wait for the map: the recognizer reads the map's last published snapshot and posts its camera moves as commands (design D237). The recognizer decides what is a tap (design D239).

`selectNewest` also returns the chosen frame's projection matrix and full camera (designs D241 and D247). `MapigradeFrame` (`lib/src/map/mapigrade_frame.dart`) converts between coordinates and positions on the ground that the frame draws, terrain included. The native side keeps the views of the displayed frame and of the last rendered frames for these conversions (`src/core/frame_ground.h`, designs D261 to D265 of the terrain-markers change), so they don't wait for the map to render. The matrix places what is above the ground, such as a marker with an altitude. While a frame draws a globe, its matrix is the Mercator one, which doesn't place points on the globe, so the frame's `globe` flag switches the conversions and the markers to the native lookups alone. Those lookups give NaN as the position of a coordinate that the globe hides, and no coordinate for a position outside the globe. On a globe, markers with an altitude or on the ground plane aren't drawn, and markers are drawn in list order at their child's size (designs D433 to D437 of the globe-markers change). For each displayed frame, `MapigradeMarkers` (`lib/src/map/markers.dart`) repaints its children with a transform per marker, without rebuilding them or laying them out (design D242).

Each frame has the source of the last camera change that the FFI reported before it, a gesture or a command. `cameraChanges` emits for each displayed frame whose camera differs from the previous one. `rests` emits once no transition, gesture or input moves the camera and the displayed frame includes its last change (design D243).

`MapigradeMap` provides an `OverlayHost` to its children as `MapTextureLayer` does, so overlays work as in the layer.

## Flutter engines

A process can run more than one Flutter engine, for example a background engine that a messaging plugin starts. Each engine registers the plugin, and texture ids are only valid in the engine that issued them, so each map registers its textures with the engine whose Dart code created it (design D153 to D157 of the multiple-flutter-engines change).

- When an engine registers the plugin, the platform code stores the engine's texture registry under a token, a number that is never reused in the process.
- Dart asks for its engine's token on the method channel `mapigrade` at the first map creation, so `MapTextureController.create` is asynchronous; the map widgets display no map until it exists.
- A map is created with the token and registers its textures with the token's registry.
- When an engine detaches the plugin, the platform code removes the token and disposes the engine's maps. It waits at most 1 s for their map threads to stop; the textures of a map whose thread stops later are unregistered then, as after a dispose from Dart (design D477 of the limit-session-waits change). macOS doesn't report that an engine detaches, so there a destroyed engine's undisposed maps stay until the process ends.

Memory reduction stays process-wide: it applies to every map, whichever engine created it. Sleep applies to the maps of one engine on macOS and Android, and to every map on iOS (see Sleep).

## Sleep

A map sleeps while its application is hidden, and releases its render session and display buffers then (designs D289 to D296 of the sleep-maps-when-hidden change):

- iOS: every map sleeps from the did-enter-background notification until the will-enter-foreground notification. In an app launched in the background, the maps sleep from their creation.
- macOS: the maps of an engine sleep while the application is hidden or the engine's window is minimized. A window that other windows cover doesn't put its maps to sleep.
- Android: the maps of an engine sleep while the engine's Flutter activity is stopped.

A map also sleeps while it is hidden in its shown application, for example under an opaque route or in a child of an `IndexedStack` that the stack doesn't show (designs D297 to D302 of the light-sleep-when-covered change). `MapTextureView` detects this and calls `MapTextureController.setHidden`. Such a map keeps the frame Dart displays, and Flutter displays that frame when the map is shown again, until a frame rendered after the wake is displayed. `MapRegistry` (`src/core/map_registry.h`) combines the two reasons to sleep; when both apply, the map keeps no frame.

A sleep starts on the platform thread (`MapTexture::SetSleep`), and no GPU work is submitted after the call returns. The map thread then detaches and destroys the render session, and releases the display buffers. Because the session uses the display buffers or the window surface until it is detached, the map thread abandons a session that it can't detach before it releases them (designs D333 and D334 of the service-session-after-abandon change). The platform thread releases what the platform holds:

- macOS and iOS: the slots' Flutter textures. On iOS, the plugin also makes Flutter's texture cache release the buffers it kept (design D292). On macOS the cache keeps them until Flutter creates later textures.
- Android: the images, after the map thread has destroyed the window surface, and then the image readers.

On macOS, Flutter's `unregisterTexture:` frees a texture that Flutter's raster thread can still be reading (flutter/flutter#195730). When a map sleeps or is disposed, the plugin therefore releases its textures in three steps (designs D527 and D528 of the fix-macos-texture-unregister-crash change):

1. It closes the textures: from then on they give Flutter no frame.
2. It queues a block on the run loop of the raster thread. The run loop runs the block only after the reads that had started have finished.
3. The block makes the main thread unregister the textures.

The main thread waits for none of these steps, so a map can wake before its earlier textures are unregistered. A wake therefore registers new texture objects (design D529).

A map that keeps the displayed frame also keeps that frame's buffer and texture (design D298), or on Android its image and image reader (design D299).

The map, its style, sources, overlays, feature state and camera stay in place, and the map thread keeps applying commands, such as camera changes, while the map sleeps. Feature queries wait until the first frame that the map thread publishes after the wake (design D305 of the full-frame-after-wake change).

A wake restores the Flutter textures or the image reader. The map thread then creates display buffers of the current size, attaches a new session, and renders the latest camera. The renderer loads its tiles again from MapLibre's caches and lays out every source again. Until that is done, MapLibre reports the frames it renders as partial, and the map thread doesn't publish them: it publishes the first full frame, or after 2 s the newest partial one (designs D303 and D304 of the full-frame-after-wake change). On macOS and iOS the new textures have new ids, so Dart reads the ids in each build.

The map thread attaches a session only while the map is awake, has a size, and the target can present (design D291). An Android map therefore attaches its first session when its first window arrives.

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
                                                       the images, and later the readers
 onActivityStarted ──► new ImageReader, wake ───────►  create the window surface, attach a new session
 onTrimMemory(≥ BACKGROUND), onLowMemory ───────────►  release cached renderer resources
```

`MapTextureController.create` and `resize` run on Android's main thread, because Dart's UI thread is merged with it. The surface target calls `MapSurface` through JNI there: it creates the image texture and, for each physical size, an `ImageReader`, whose `Surface` goes to the map thread as an `ANativeWindow` (designs D130 and D136 of the android-layer-children-alignment change). The map thread never calls into Java and never waits for the main thread.

For a new window, the map thread creates an EGL window surface, makes the session render into it, and destroys the window surface that the session no longer uses (`WindowSwap` in `src/core/window_swap.h`). If the session refuses the new surface, it keeps the previous one; if the replacement fails later, the map thread attaches a new session (designs D328 to D332 of the report-failed-target-replacement change). Both are reported to Dart as a render error. A replacement, attach or detach that hasn't completed after 5 s counts as one that didn't complete, and the map thread of a disposed map stops waiting for any of them except a detach (designs D474 to D476 of the limit-session-waits change). The map thread skips a window that a later resize has replaced (design D358 of the skip-closed-android-windows change).

Rendering into the window of a closed `ImageReader` can crash the GPU driver, so a reader stays open while the map thread may use its window (design D430 of the keep-android-readers-open change). The map thread's tasks and `WindowSwap` share the ownership of each window. When the last of them releases it, a task posted to the main thread tells `MapSurface`, which closes the reader once it is no longer the current reader and its images are closed. After a resize or a sleep, the readers are therefore closed in a later turn of the main thread's looper.

The main thread waits for the map thread when a map is created, when a map goes to sleep, and for at most 1 s when an engine detaches the plugin, but not when Dart disposes a map. So that the waits at sleep and detach are short, `eglSwapBuffers` is configured never to wait for a buffer (design D53 of the android-texture-vertical-slice change).

Each map has an image listener thread, which passes each image of the map's readers to the native target. The target keeps the image of each display slot (`src/core/image_slots.h`, design D323), gives an image to Flutter with `pushImage`, and closes it when its slot becomes free (design D135).

### Frame path

```
MapLibre (OpenGL ES) ──render──► EGL window surface on the ImageReader's Surface
                     ──eglSwapBuffers──► ImageReader HardwareBuffer ──► listener acquires the Image
                                         ──► slot ──selectNewest──► pushImage ──► Flutter samples it as a Texture widget
```

The session renders on a GPU device that wraps an EGL context of the map thread (design D222 of the port-ffi-gesture-recognizer change). It renders directly into the `ImageReader`'s `HardwareBuffer`s, so the plugin makes no copy and no pixels pass through CPU memory. `copyFree: false` has no effect on Android.

Android has six display slots, which share the one image texture (designs D133 and D135). The map thread sets each frame's id as its presentation time, and the listener matches each image to its slot by that timestamp (designs D131 and D184). In each build the layer chooses the newest ready frame, as on macOS and iOS; the choice gives the frame's image to the texture before the Flutter frame is rasterized, and reports the frame as displayed (design D132).

Flutter doesn't report when it has finished with an image, so a chosen slot becomes free when Dart has chosen three later frames (design D133). The map thread renders at most once per display refresh interval and doesn't wait for Dart's choice; a ready frame that Dart hasn't chosen is replaced by the next one (design D134).

## Packaging

An app contains two native libraries: the plugin's, compiled from source in the app's build, and the MapLibre Native FFI's, which is prebuilt. `maplibre_ffi.lock` pins the FFI to an upstream release or to a build that we host. A local FFI build replaces the pinned one. [ffi-builds.md](ffi-builds.md) describes both.

### macOS and iOS

`darwin/mapigrade/Package.swift` declares the FFI as a binary target, which Swift Package Manager downloads as an xcframework zip. Xcode embeds and signs `MaplibreNativeC.framework` and `mapigrade.framework` in the app.

`Package.swift` declares the plugin's product as dynamic (design D303 of the dynamic-darwin-product change). Keep it dynamic: Xcode strips every global symbol from the app executable when it archives an app, so Dart's `@Native` lookup wouldn't find the `map_texture_*` functions in an archived app if they were linked into the executable. `flutter build` and `flutter run --release` don't strip these symbols, so they don't reveal the failure; the consumer build archives a macOS app and checks the framework's exports (D307). As a dynamic library, the plugin must link its own dependencies, including Flutter's framework (D304).

The FFI's macOS slice is universal, and its iOS simulator slice is arm64 only. Xcode doesn't apply an app's `ARCHS` and `EXCLUDED_ARCHS` to the plugin's package targets, so simulator builds must cover the active architecture only. `flutter run` and `flutter test` build that way, but `flutter build ios --simulator` fails (D305).

### Android

`android/build.gradle.kts` gets the FFI library from one of three places:

- a local build, when the Gradle property `mapigrade.ffiDir` names one;
- with a release pin, the FFI's runtime AAR from Maven Central;
- with a hosted pin, the hosted build's archives, which Gradle downloads, checks and caches while it configures the project (design D272 of the hosted-ffi-builds change).

CMake compiles the plugin into `libmapigrade.so` and links it against `libmaplibre-native-c.so`; the APK contains both for each ABI. `libmapigrade.so` links the NDK's C++ runtime statically. This is safe because only the C ABI is used between the two libraries.

The plugin class loads `libmapigrade.so` with `System.loadLibrary`, which doesn't make its symbols visible to `@Native`'s process lookup. The build hook `hook/build.dart` therefore declares the library as a code asset with link mode `DynamicLoadingSystem`: Flutter adds no file to the APK, and Dart's lookup by name returns the library that is already loaded (design D56 of the android-texture-vertical-slice change).

The FFI sends HTTP requests through the platform's `HttpURLConnection` over JNI, so they follow the app's network security configuration, and the FFI needs no keep rules.
