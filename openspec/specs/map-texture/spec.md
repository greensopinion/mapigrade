# map-texture Specification

## Purpose

Displays a MapLibre Native map as a Flutter `Texture` widget that composes with other Flutter widgets, and lets Dart code control the map's style, camera, viewport and lifecycle. The capability is specified for macOS, iOS and Android.

## Requirements

### Requirement: Map displays in a composable Flutter widget
On macOS, iOS and Android, the system SHALL display the rendered map through a Flutter `Texture` widget, and SHALL NOT use a platform view. On web, the system SHALL display the map in a canvas element of the map's own, through a platform view, and the canvas element SHALL NOT receive pointer input. Flutter widgets placed above the map in a `Stack` SHALL be drawn on top of the map and SHALL receive pointer input as they would over any other widget.

#### Scenario: Map appears after style load
- **WHEN** a Dart caller creates a map, loads a valid style, and places the map widget in the widget tree
- **THEN** the widget shows the rendered map for the current camera within the widget's bounds

#### Scenario: Flutter overlay above the map
- **WHEN** a Flutter widget is placed above the map widget in a `Stack`
- **THEN** the overlay widget is drawn on top of the map and receives pointer events in its bounds

#### Scenario: Flutter overlay above the map on web
- **WHEN** on web a Flutter widget is placed above the map widget in a `Stack`, and the user drags over the map outside the widget
- **THEN** the overlay widget is drawn on top of the map, and the map's gesture recognizers, not the canvas element, receive the drag

### Requirement: Style loading
The system SHALL load a map style from a URL or from a JSON string. It SHALL report to Dart when the style has loaded and when loading the style fails. A failure SHALL include a message that describes the cause.

#### Scenario: Style loads from URL
- **WHEN** a Dart caller loads a style from a reachable URL
- **THEN** the system reports that the style loaded, and the map renders using that style

#### Scenario: Style fails to load
- **WHEN** a Dart caller loads a style from an unreachable URL or from invalid JSON
- **THEN** the system reports a style load failure with a descriptive message, and the application does not crash

#### Scenario: Style is replaced
- **WHEN** a Dart caller loads a second style after the first one has loaded
- **THEN** the map renders using the second style

### Requirement: Camera control
The system SHALL set the map camera from Dart, using center latitude and longitude, zoom, and bearing. When Dart sends camera updates faster than the map renders, the system SHALL render the most recent camera; it is not required to render intermediate cameras. A camera update SHALL NOT block the Dart caller until a frame renders.

#### Scenario: Camera change is displayed
- **WHEN** a Dart caller sets the camera to a known center, zoom and bearing
- **THEN** a later displayed frame shows the map at that camera

#### Scenario: Rapid camera updates
- **WHEN** a Dart caller sends camera updates on every Flutter frame for several seconds
- **THEN** each displayed frame shows the most recent camera received before that frame was rendered, and the system does not build up a backlog of earlier cameras

### Requirement: Viewport size and pixel ratio
The system SHALL render the map at the widget's logical size multiplied by the device pixel ratio, so that one rendered pixel corresponds to one physical pixel. When the widget's size or the device pixel ratio changes, the system SHALL render subsequent frames at the new size and ratio.

#### Scenario: Window resize
- **WHEN** the user resizes the window that contains the map widget
- **THEN** after the resize, the map fills the widget's new bounds without stretching, and features keep their size in logical pixels

#### Scenario: Device pixel ratio change
- **WHEN** the window moves to a display with a different device pixel ratio
- **THEN** the map renders at the new ratio, and text and lines remain sharp

#### Scenario: Orientation change
- **WHEN** an iPhone or an Android phone that shows the map full screen rotates between portrait and landscape
- **THEN** after the rotation, the map fills the widget's new bounds without stretching, and features keep their size in logical pixels

### Requirement: Camera of each displayed frame
The system SHALL report to Dart the camera (center, zoom, bearing and pitch, and for a `MapigradeMap` every field of the `map-widget` requirement "Camera fields"), the viewport size and the projection that each frame was rendered with. The projection SHALL be the matrix with which the frame drew the map, so that Dart converts coordinates to the frame's screen positions as the frame drew them. The report SHALL identify the frame, so that Dart can tell which camera a frame corresponds to. On macOS and iOS, the system SHALL send the report when Flutter takes the frame for display, and the report SHALL include the time at which Flutter took it, on the same clock as Flutter's frame timings, so that Dart can match the frame to the Flutter frame that displayed it. On Android, the system SHALL send the report when Dart chooses the frame for display (requirement "Display slots"), and on web when Dart chooses the frame for display (requirement "Frame choice on web"); on both, the report SHALL have no display time. Each camera update from Dart SHALL carry a sequence number, and the report SHALL include the sequence number of the camera update that the frame was rendered with. The system SHALL also report each frame when it has finished rendering, before Flutter displays it, with the same camera, viewport size, identifier and sequence number, and, except on web, with the display slot that holds it.

#### Scenario: Frame camera is reported
- **WHEN** a new frame becomes available for display
- **THEN** Dart receives the camera, viewport size and projection the frame was rendered with, an identifier of that frame, and the sequence number of the camera update it was rendered with

#### Scenario: Display time matches a Flutter frame
- **WHEN** on macOS or iOS, Flutter takes a frame for display while it rasterizes a Flutter frame
- **THEN** the reported display time lies between the start and the end of that Flutter frame's rasterization, as reported by Flutter's frame timings

#### Scenario: No display time on Android
- **WHEN** on Android, Dart chooses a finished frame for display
- **THEN** Dart receives the frame's camera, viewport size and identifier, and the report has no display time

#### Scenario: No display time on web
- **WHEN** on web, Dart chooses a rendered frame for display
- **THEN** Dart receives the frame's camera, viewport size and identifier, and the report has no display time and no slot

#### Scenario: Finished frame is reported
- **WHEN** a frame finishes rendering
- **THEN** Dart receives the frame's slot, identifier, camera, viewport size and camera sequence number before any Flutter frame displays it

#### Scenario: Camera updates faster than the map renders
- **WHEN** Dart sends camera updates with sequence numbers 1, 2 and 3 before the map renders a frame
- **THEN** the next rendered frame reports sequence number 3

#### Scenario: Projection matches the frame
- **WHEN** a frame rendered with pitch 60 is reported, and Dart converts a coordinate with the reported projection
- **THEN** the position equals the position at which MapLibre's own projection of that frame places the coordinate, within 0.1 logical pixels

### Requirement: Rendering on demand
The system SHALL render a frame only when the map needs a new frame, for example after a camera, style, size or data change, or during a style transition. When the map does not change, the system SHALL NOT render frames.

#### Scenario: Idle map
- **WHEN** the style and tiles have loaded and Dart sends no further commands for 10 seconds
- **THEN** the system renders no new frames during that period

### Requirement: No CPU readback on the frame path
The system SHALL NOT copy rendered frame pixels into CPU memory on the path from rendering to display. Frames SHALL reach Flutter through GPU memory only. GPU-to-GPU copies are permitted.

#### Scenario: Frame path inspection
- **WHEN** the frame path is inspected in source and in a GPU capture during camera changes
- **THEN** no rendered frame is read back into CPU memory, encoded, or uploaded from Dart

### Requirement: Frame rate
During continuous camera changes on the reference Mac, on the reference iPhone, on the reference Android device, and on the reference Mac in desktop Chrome, Safari and Firefox, the system SHALL display at least 30 frames per second. The target is 60 frames per second or the display's refresh rate. Measured results SHALL be reported against both values.

#### Scenario: Continuous pan
- **WHEN** Dart changes the camera on every Flutter frame for 30 seconds at a fixed zoom over a loaded, cached area, with the window at 1600x1000 logical pixels
- **THEN** the median displayed frame rate is at least 30 frames per second, and the report states the median, p95 and p99 frame durations

#### Scenario: Continuous pan on iPhone
- **WHEN** Dart changes the camera on every Flutter frame for 30 seconds at a fixed zoom over a loaded, cached area, with the map full screen in portrait orientation on the reference iPhone, in a release build
- **THEN** the median displayed frame rate is at least 30 frames per second, and the report states the median, p95 and p99 frame durations

#### Scenario: Continuous pan on Android
- **WHEN** Dart changes the camera on every Flutter frame for 30 seconds at a fixed zoom over a loaded, cached area, with the map full screen in portrait orientation on the reference Android device, in a release build
- **THEN** the median rendered frame rate is at least 30 frames per second, and the report states the median, p95 and p99 frame durations, the Android version, and the renderer Flutter uses

#### Scenario: Continuous pan in a browser
- **WHEN** in Chrome, Safari or Firefox on the reference Mac, with the window at 1512x957 logical pixels, the test harness's web release build changes the camera on every Flutter frame for 30 seconds at a fixed zoom over a loaded, cached area, at pitch 0, at pitch 60, with terrain, and with the globe projection
- **THEN** for each of these camera configurations, with at least one of the two backends the browser offers, the median map frame rate is at least 30 frames per second and Flutter's median frame rate equals the display's refresh rate, and the report states both rates, the median, p95 and p99 frame durations, the backend and the Flutter renderer

### Requirement: Lifecycle and resource release
The system SHALL release the map, its render resources, its threads and its Flutter texture registration when Dart disposes the map. Dispose SHALL return to the caller without waiting for the map's threads to stop or for the map's render resources to be released; the system SHALL finish the release after dispose returns. No event SHALL reach Dart after dispose returns. Creating and disposing maps repeatedly SHALL NOT increase memory use or thread count without bound. Calls made after dispose SHALL fail with an error and SHALL NOT crash.

#### Scenario: Dispose releases resources
- **WHEN** a Dart caller creates and disposes a map 50 times in sequence, and the system then finishes every release
- **THEN** thread count returns to its value before the first create, and memory use stays within a bounded range

#### Scenario: Dispose doesn't wait for the map's threads
- **WHEN** Dart disposes a map while the map's render thread is blocked and doesn't stop for 10 seconds
- **THEN** dispose returns within 100 ms, no event of the map reaches Dart afterwards, and the system releases the map's threads and texture registration after the render thread stops

#### Scenario: Call after dispose
- **WHEN** a Dart caller sets the camera on a map that has been disposed
- **THEN** the call reports an error and the application continues to run

#### Scenario: Widget removed while rendering
- **WHEN** the map widget is removed from the tree and the map is disposed while a frame is rendering
- **THEN** the system completes or abandons the frame, releases its resources, and does not crash or deadlock

### Requirement: Supported platforms
The system SHALL support macOS 14.3 or later on arm64, iOS 15.0 or later on arm64 devices, the iOS simulator on arm64 Macs, Android 10 (API level 29) or later on devices and emulators with the ABI `arm64-v8a`, `armeabi-v7a` or `x86_64`, and, when the package contains browser modules as the `package-distribution` requirement "Browser modules of the pinned build" describes, the current desktop versions of Chrome, Safari and Firefox with WebGPU or WebGL2. A package without browser modules SHALL NOT support web. With a hosted pin, as the `package-distribution` requirement "Native libraries from the pinned build" defines it, the system SHALL support Android only on the ABIs of the hosted build's Android presets. The same Dart API SHALL work on every supported platform without platform-specific calls from the application.

#### Scenario: Example runs on each platform
- **WHEN** the test harness is built and run on macOS, on an iPhone, on the iOS simulator, on an Android device, on an arm64 Android emulator and on an x86_64 Android emulator, using the same Dart code
- **THEN** on each platform the map appears in the widget, and style, camera, resize and dispose work as specified

#### Scenario: Release build on iPhone
- **WHEN** the test harness is built in release mode and installed on an iPhone
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears

#### Scenario: Release build on Android
- **WHEN** the test harness is built in release mode and installed on the reference Android device
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: Release build on 32-bit ARM
- **WHEN** the test harness is built in release mode with a release pin and installed with the ABI `armeabi-v7a` on a device that runs 32-bit ARM applications
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: App that targets iOS 15.0
- **WHEN** an app whose iOS deployment target is 15.0 depends on the package and is built for an iPhone
- **THEN** the build succeeds, and the `ios-arm64` slice of the FFI xcframework that the app embeds has the minimum OS version 15.0

#### Scenario: Prerelease without an FFI release on iOS
- **WHEN** an application that depends on a prerelease of `mapigrade` with a hosted pin is built in release mode and installed on an iPhone
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears

#### Scenario: Hosted pin on Android
- **WHEN** an application that depends on `mapigrade` with a hosted pin is built in release mode and installed on the reference Android device
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: Test harness in a browser
- **WHEN** the test harness is built for web, with a release pin or a hosted pin, and opened in Chrome, Safari and Firefox on the reference Mac
- **THEN** in each browser the map appears in the widget, and style, camera, resize and dispose work as specified

#### Scenario: Web with a release pin
- **WHEN** an application that depends on `mapigrade` with a release pin and its browser modules is built for web and creates a map in desktop Chrome
- **THEN** `Mapigrade.isSupported` is true, and the map appears

#### Scenario: Web without browser modules
- **WHEN** an application that depends on a `mapigrade` without browser modules is built for web and creates a map
- **THEN** `Mapigrade.isSupported` is false, and the map reports a `MapigradeCreateException`

### Requirement: Maps sleep while the application is hidden
A map SHALL sleep while its application is hidden: on iOS while the application is in the background, on Android while the Flutter activity of the engine that created the map is stopped, and on macOS while the application is hidden or the window of the engine that created the map is minimized. While a map sleeps, the system SHALL NOT submit GPU work for it, and SHALL release its render session, its display buffers and, on macOS and iOS, its Flutter texture registrations. On iOS, the system SHALL also make Flutter release the display buffers that Flutter's texture cache keeps for the map; on macOS, Flutter's texture cache MAY keep them. A map created while it would sleep SHALL sleep from its creation. Dart commands sent while a map sleeps SHALL be accepted, and SHALL take effect when the map wakes. The map's style, sources, overlays, feature state and camera SHALL be kept while it sleeps, and the style SHALL NOT be loaded again when it wakes. When the application is shown again, the map SHALL wake, unless it is hidden in the application (requirement "Maps hidden in a shown application sleep"): the system SHALL attach a new render session, render a frame with the most recent camera, and display it. Until the first frame after the wake is displayed, the widget MAY show no map frame.

#### Scenario: Background during continuous camera changes
- **WHEN** the application is hidden while Dart changes the camera on every Flutter frame, and is shown again after 10 seconds
- **THEN** no map frames are rendered while the application is hidden, the application does not crash, no render error is reported, and frames resume after the application is shown

#### Scenario: Camera set while in the background
- **WHEN** Dart sets the camera while the map sleeps
- **THEN** after the map wakes, a frame reports that camera

#### Scenario: Overlays and feature state kept
- **WHEN** a map with a polyline overlay and a feature state sleeps and wakes
- **THEN** the first frame after the wake draws the overlay, feature queries report the feature state, and the style is not loaded again

#### Scenario: Dispose while in the background
- **WHEN** Dart disposes the map while it sleeps
- **THEN** the system releases the map's resources without deadlock, and no events follow the dispose

#### Scenario: Map created while the application is hidden
- **WHEN** Dart creates a map while the application is hidden, and the application is then shown
- **THEN** no GPU work is submitted for the map while the application is hidden, and after the application is shown the map displays a frame with its style

#### Scenario: Window minimized on macOS
- **WHEN** on macOS the window of the engine that created a map is minimized and then restored, while the application is shown
- **THEN** the map sleeps while the window is minimized, maps of engines whose windows are not minimized keep rendering, and the map displays a frame with the most recent camera after the window is restored

#### Scenario: Map memory released on the reference iPhone
- **WHEN** on the reference iPhone the test harness shows one full-screen map with a loaded style, and the application has been in the background for 12 seconds
- **THEN** the application's dirty shared memory, counted as `vm_map_freeze` counts it, is under 76 MB, and none of the map's display buffers is alive

#### Scenario: Application shown while the map is hidden in it
- **WHEN** the application is hidden while a page covers the map, and is shown again while the page still covers the map
- **THEN** the map stays asleep and keeps none of its display buffers, and when the page is removed the map wakes and displays a frame with the most recent camera

### Requirement: Memory warnings release cached renderer resources
When the operating system reports memory pressure (a memory warning on iOS; on Android, a trim memory level of `TRIM_MEMORY_BACKGROUND` or higher, or low memory), the system SHALL ask the renderer of each map that does not sleep to release cached resources that it can rebuild. A map that sleeps has no renderer, and the system SHALL release nothing for it. The map SHALL continue to render and display frames afterwards.

#### Scenario: Memory warning during use
- **WHEN** the operating system reports memory pressure while a map is displayed
- **THEN** the application does not crash, and a later camera change produces a frame with that camera

#### Scenario: Memory warning while in the background
- **WHEN** the operating system reports memory pressure while the map sleeps, and the application is then shown again
- **THEN** no GPU work is submitted for the map while it sleeps, the application does not crash, and a later camera change produces a frame with that camera

### Requirement: Copy-free rendering by default
By default the system SHALL render each map frame directly into the display buffer that Flutter shows, without a GPU copy. On macOS and iOS, the system SHALL provide an option, chosen when a map is created, to render each frame into a separate texture and copy it on the GPU into the display buffer. On Android, the system SHALL render every map directly into the display buffer, and on web directly into the map's canvas element; on both, the option SHALL have no effect. In every mode the system SHALL meet the requirements "Rendering on demand" and "No CPU readback on the frame path", and SHALL report the number of GPU copies, which is 0 for a copy-free map.

#### Scenario: Default map renders without copies
- **WHEN** a map is created without choosing a mode, and its style loads and a frame is displayed
- **THEN** the map has rendered at least one frame and reports 0 GPU copies

#### Scenario: Map with the copy
- **WHEN** on macOS or iOS, a map is created with the copy option, and its style loads and a frame is displayed
- **THEN** the map reports at least one GPU copy for each rendered frame

#### Scenario: Copy option on Android
- **WHEN** on Android, a map is created with the copy option, and its style loads and a frame is displayed
- **THEN** the map reports 0 GPU copies

#### Scenario: Idle copy-free map
- **WHEN** a copy-free map's style and tiles have loaded and Dart sends no further commands for 10 seconds
- **THEN** the system renders no new frames during that period

#### Scenario: Copy option on web
- **WHEN** on web, a map is created with the copy option, and its style loads and a frame is displayed
- **THEN** the map reports 0 GPU copies

#### Scenario: Colors in both modes
- **WHEN** the color check (`packages/test_harness/lib/color_check.dart`) runs in each mode the platform offers
- **THEN** the map's fill and background colors match the Flutter swatches of the same colors within 2/255 per channel

### Requirement: Maximum tile cache size
The system SHALL let Dart set the maximum size, in bytes, of the cache in which the renderer keeps downloaded resources (tiles, styles, glyphs and sprites). The value SHALL apply to every map that is created after it is set, in the whole process, and SHALL NOT change the limit of a map that already exists. A map SHALL apply its limit before it stores or evicts any cached resource. When Dart has not set a value, a map SHALL use a limit of 50 MiB. Zero SHALL be a valid value. When the cache holds more resources than a map's limit allows, the map SHALL evict resources, at the latest each time it stores a resource, until the cache holds at most its limit. A negative value SHALL be rejected with an error and SHALL leave the previous value in effect. When the system fails to apply the limit to a map, it SHALL report an error to Dart, and the map SHALL continue to load styles and render. On web, where the browser's HTTP cache holds the map's downloads, Dart SHALL be able to set and read the value with the same validation, and the value SHALL have no effect on the cache.

#### Scenario: Larger limit keeps the cache across restarts
- **WHEN** Dart sets a limit of 200 MiB before it creates a map, and the cache holds more than 50 MiB of resources from an earlier run of the application with the same limit
- **THEN** after the map has loaded its style and tiles, the cache still holds more than 50 MiB of resources

#### Scenario: Smaller limit evicts resources
- **WHEN** Dart sets a limit of 10 MiB before it creates a map, and the cache holds more than 10 MiB of resources
- **THEN** after the map has loaded its style and stored new tiles, the cache holds at most about 10 MiB of resources, and the map displays frames

#### Scenario: Default limit
- **WHEN** Dart creates a map without having set a limit, and the map loads more than 50 MiB of resources
- **THEN** the cache holds at most 50 MiB of resources

#### Scenario: Existing map keeps its limit
- **WHEN** Dart sets a limit while a map exists, and then creates a second map
- **THEN** the existing map keeps the limit it was created with, and the second map uses the new limit

#### Scenario: Negative limit is rejected
- **WHEN** Dart sets a limit of -1
- **THEN** the call fails with an error, and maps created afterwards use the value that was in effect before the call

#### Scenario: Limit on web
- **WHEN** on web Dart sets a limit of 10 MiB and creates a map
- **THEN** the value reads back as 10 MiB, the map loads its style and tiles, and no error is reported

### Requirement: Display of a cached view is independent of the cache's size
The time from a map's creation until it displays the first full frame of a view whose resources are all in the cache SHALL NOT increase with the number of resources in the cache. The first map that opens a cache file written by an earlier version of the package is excepted: it MAY take longer, once for that file.

#### Scenario: Large cache and small cache
- **WHEN** the same view, whose resources are all in the cache, is displayed by the first map of a new process once with a cache that holds at least 300 MiB of tiles and once with a cache that holds less than 10 MiB, with the same limit of 300 MiB
- **THEN** the times from the map's creation to its first full frame, measured over repeated loads on the same device, are in the same range for both caches

### Requirement: Surface replacement and removal on Android
On Android, when the application's Flutter activity stops, the system SHALL stop rendering into the surface whose buffers Flutter displays and release it, before the activity's stop callback returns. While the activity is stopped, the system SHALL NOT render. When the activity starts again, the system SHALL render the next frame into a new surface with the most recent camera, without recreating the map or loading its style again. After a resize, the system SHALL render the next frame into a surface of the new physical size, without recreating the map, its style or its loaded tiles. When a later resize or start replaces a surface before the system renders into it, the system SHALL NOT report a render error for the replaced surface. When a resize or start replaces a surface that the system renders into, the system SHALL keep the replaced surface usable until it has stopped rendering into it. The system SHALL release a replaced surface once it has stopped rendering into it and Flutter displays none of its frames.

#### Scenario: Surface removed under memory pressure
- **WHEN** Android reports a trim memory level of `TRIM_MEMORY_BACKGROUND` while the application is in the background, and the application then returns to the foreground
- **THEN** the application does not crash, no render error is reported, and after the return a frame with the most recent camera is displayed without the style being loaded again

#### Scenario: Activity stops and starts
- **WHEN** on Android the application's Flutter activity stops and starts again while the map shows a loaded style
- **THEN** no render error is reported, and after the start a frame with the most recent camera is displayed without the style being loaded again

#### Scenario: Resize replaces the surface
- **WHEN** the map widget is resized on Android
- **THEN** the map renders into a surface of the new physical size, and frames after the resize fill the widget without stretching

#### Scenario: Resizes in quick succession
- **WHEN** on Android Dart resizes the map several times in a row, without waiting for a frame between the resizes
- **THEN** no render error is reported, and the map renders the next frame into a surface of the last physical size

#### Scenario: Resize before the first frame of a surface
- **WHEN** on Android the map is resized, and is resized again before the first frame of the first resize's size arrives
- **THEN** the application does not crash, no render error is reported, and the map renders the next frame into a surface of the last physical size

#### Scenario: Resize during a surface replacement
- **WHEN** on Android the map is resized while the system makes the map render into the surface of an earlier resize
- **THEN** the application does not crash, no render error is reported, and the map renders the next frame into a surface of the last physical size

#### Scenario: Replaced surfaces are released
- **WHEN** on Android a map has been resized many times, and has then displayed several frames of the last physical size
- **THEN** the system has released every surface of the map except the current one

### Requirement: Display slots
On macOS, iOS and Android, each map SHALL have display slots: four on macOS and iOS, each with its own Flutter texture, and six on Android, which share one Flutter texture. In each Flutter frame that Dart builds, Dart SHALL ask the system to choose the newest finished frame that Dart hasn't chosen, and the system SHALL choose the frame that is finished at the time of the request. The system SHALL return the chosen frame's slot, identifier, camera, viewport size and camera sequence number, and Dart SHALL display the texture of that slot in the same Flutter frame. When no finished frame exists that Dart hasn't chosen, the system SHALL record nothing and SHALL tell Dart, and Dart SHALL keep displaying the frame it chose before. On macOS and iOS, the system SHALL NOT render into a slot from the time Dart chooses it until a Flutter frame that displays a later chosen slot has been rasterized. On Android, where Flutter doesn't report when it has finished with a frame, the system SHALL NOT render into a slot from the time Dart chooses it until Dart has chosen three later frames. A finished frame that Dart hasn't chosen MAY be replaced by a newer frame. While Dart displays a slot, the contents that Flutter displays for its texture SHALL be the frame that the system returned for the slot, including during a resize, until Dart chooses another frame, except that a map that sleeps while its application is hidden (requirement "Maps sleep while the application is hidden") releases the frame of the slot that Dart displays, and Flutter MAY display no map frame from the wake until Dart chooses a frame rendered after the wake. A map that sleeps while it is hidden in a shown application (requirement "Maps hidden in a shown application sleep") SHALL keep the frame of the slot that Dart displays, and Flutter SHALL display that frame from the wake until Dart chooses a frame rendered after the wake. The system SHALL meet the requirements "Rendering on demand", "No CPU readback on the frame path" and "Frame rate" with the slots.

#### Scenario: Displayed frame matches the chosen frame
- **WHEN** Dart asks the system to choose a frame, and displays the texture of the returned slot
- **THEN** the Flutter frame displays the returned frame, and the frame-displayed report for that Flutter frame has the identifier of that frame

#### Scenario: Chosen frame already replaced
- **WHEN** the map finishes a frame, reports it, and replaces it with a newer finished frame before Dart builds the next Flutter frame
- **THEN** in that Flutter frame the system chooses the newer frame and returns its identifier and camera, and Flutter displays the newer frame, not the frame Dart chose before

#### Scenario: Frame finished after the report Dart handled last
- **WHEN** the map finishes a frame and Dart builds a Flutter frame before it has handled the frame's finished-frame report
- **THEN** the system chooses that frame in that Flutter frame

#### Scenario: No new finished frame
- **WHEN** Dart asks the system to choose a frame, and every finished frame has been chosen already
- **THEN** the system records nothing and tells Dart, doesn't render into the slot of the frame Dart chose before, and Flutter keeps displaying that frame

#### Scenario: Chosen slot is not overwritten
- **WHEN** on macOS or iOS Dart chooses slot A in one Flutter frame and slot B in the next, while the map renders on every Flutter frame
- **THEN** the system doesn't render into slot A until the Flutter frame that displays slot B has been rasterized

#### Scenario: Chosen slot is not overwritten on Android
- **WHEN** on Android Dart chooses slot A in one Flutter frame and slots B, C and D in the following Flutter frames, while the map renders on every Flutter frame
- **THEN** the system doesn't render into slot A until Dart has chosen slot D

#### Scenario: Resize with a chosen slot
- **WHEN** the viewport is resized while Dart displays a slot
- **THEN** Flutter keeps displaying the frame that slot held until Dart chooses another frame, and no frame shows an empty or partially rendered buffer

#### Scenario: Frame rate with slots
- **WHEN** the frame-rate benchmark runs on the reference iPhone and the reference Mac with Dart asking the system to choose the newest finished frame in each Flutter frame
- **THEN** the median displayed frame rate is at least 30 frames per second, and the report compares it with the rate measured before slots

#### Scenario: Frame rate with slots on Android
- **WHEN** the frame-rate benchmark runs on the reference Android device with Dart asking the system to choose the newest finished frame in each Flutter frame
- **THEN** the median rendered frame rate is at least 30 frames per second, and the report compares it with the rate measured with one slot

#### Scenario: Displayed slot after a wake
- **WHEN** a map sleeps while Dart displays a slot, and then wakes
- **THEN** Dart displays the frames chosen after the wake with the map's current texture registrations, and no frame shows a buffer that was released while the map slept

#### Scenario: Displayed slot kept while hidden in the application
- **WHEN** a page covers the map while Dart displays a slot, the map sleeps, and the page is removed
- **THEN** Flutter displays the frame of that slot until Dart chooses a frame rendered after the wake, and every Flutter frame in between displays a map frame

### Requirement: Multiple Flutter engines
The system SHALL support more than one Flutter engine in a process. Each map SHALL register its Flutter textures with the engine whose Dart code created the map, so that the map displays in that engine. A map SHALL keep working when another engine registers the plugin, and when another engine detaches the plugin or is destroyed. Maps that an engine creates after another engine has registered the plugin SHALL display in the engine that created them. The system SHALL use only public Flutter API to identify the engine.

On Android and iOS, when an engine detaches the plugin, the system SHALL release the maps that Dart in that engine created and didn't dispose, with their render resources, threads and texture registrations, and SHALL NOT change the maps of other engines. The detach SHALL wait for the texture registrations of every map of that engine to be released, including maps that Dart disposed before the detach and whose release hasn't finished, but SHALL return after at most 1 second. The system SHALL release the texture registrations of the maps whose threads haven't stopped when the detach returns after their threads stop. On macOS, where Flutter doesn't report that an engine detaches the plugin, the maps that Dart in a destroyed engine created and didn't dispose MAY remain until the process ends, and SHALL NOT change the maps of other engines.

#### Scenario: A second engine starts after the first engine shows a map
- **WHEN** the application shows a map, then starts a second engine that registers every plugin, and then creates a new map in the first engine
- **THEN** both maps display in the first engine, and frames of the new map are reported to Dart in the first engine

#### Scenario: A second engine is destroyed
- **WHEN** a second engine registers the plugin and is then destroyed, and the first engine then creates a map
- **THEN** the new map displays in the first engine, and the maps that existed in the first engine before keep rendering

#### Scenario: Maps of a destroyed engine are released
- **WHEN** on Android or iOS a second engine creates a map, doesn't dispose it, and is then destroyed
- **THEN** the thread count returns to its value before the second engine created the map, and the maps of the first engine keep rendering

#### Scenario: Engine destroyed right after Dart disposes a map
- **WHEN** on Android or iOS a second engine creates a map, Dart in that engine disposes it, and the engine is destroyed before the map's release has finished
- **THEN** the application doesn't crash, no error is logged for the texture registration, and the thread count returns to its value before the second engine created the map

#### Scenario: Engine destroyed while a map's thread doesn't stop
- **WHEN** on Android or iOS an engine detaches the plugin while the render thread of one of its maps doesn't stop for 10 seconds
- **THEN** the detach returns within 1.5 seconds, the application doesn't crash, and the system releases the map's threads and texture registration after the render thread stops

#### Scenario: Map created in each of two engines
- **WHEN** two engines each create a map
- **THEN** each map registers its textures with the engine that created it, and each engine receives the frames and events of only its own map

### Requirement: Maps hidden in a shown application sleep
Dart SHALL be able to tell the system that a map is hidden in its application, and that it is shown again. While a map is hidden in its application and the application is shown, the map SHALL sleep: the system SHALL NOT submit GPU work for it, and SHALL release its render session and its display buffers, except the display buffer of the slot that Dart displays, whose frame and Flutter texture registration the system SHALL keep. On iOS, the system SHALL also make Flutter release the display buffers that Flutter's texture cache keeps for the released slots; on macOS, Flutter's texture cache MAY keep them. A map that Dart creates as hidden, or that Dart hides before it has displayed a frame, SHALL sleep with no display buffer. Dart commands sent while the map sleeps SHALL be accepted, and SHALL take effect when the map wakes. The map's style, sources, overlays, feature state and camera SHALL be kept while it sleeps, and the style SHALL NOT be loaded again when it wakes. When Dart tells the system that the map is shown and its application is shown, the map SHALL wake: the system SHALL attach a new render session, render a frame with the most recent camera, and display it. The kept frame MAY show a camera that Dart replaced while the map slept. When the application is hidden while the map sleeps, the system SHALL also release the kept display buffer and its texture registration, as the requirement "Maps sleep while the application is hidden" describes.

#### Scenario: Map covered by a page
- **WHEN** a page covers the map, and Dart tells the system that the map is hidden
- **THEN** no map frames are rendered while the page covers the map, and the map's render session and display buffers are released, except the buffer of the slot that Dart displays

#### Scenario: Page removed
- **WHEN** the page that covers a sleeping map is removed, and Dart tells the system that the map is shown
- **THEN** Flutter displays the kept frame, then a frame with the most recent camera, and the style is not loaded again

#### Scenario: Camera set while hidden in the application
- **WHEN** Dart sets the camera while the map is hidden in its application, and then shows the map
- **THEN** after the wake a frame reports that camera

#### Scenario: Application hidden while the map is hidden in it
- **WHEN** the application is hidden while the map sleeps because it is hidden in the application
- **THEN** the system releases the kept display buffer and its texture registration

#### Scenario: Dispose while hidden in the application
- **WHEN** Dart disposes the map while it is hidden in its application
- **THEN** the system releases the map's resources without deadlock, and no events follow the dispose

#### Scenario: One display buffer kept on the reference iPhone
- **WHEN** on the reference iPhone a map that has displayed a frame is hidden in its shown application, and 3 seconds pass
- **THEN** exactly one of the map's display buffers is alive

#### Scenario: Other maps keep rendering
- **WHEN** two maps are displayed and Dart hides one of them in the application
- **THEN** only the hidden map sleeps, and the other map keeps rendering

### Requirement: Complete frames after a wake
A complete frame is a frame for which MapLibre reports that every source the frame's camera needs has finished loading, including sources whose data failed to load. After a map wakes, the system SHALL NOT display a frame that is not complete, until it has displayed the first complete frame after the wake, or until 2 s have passed since the wake. After either, the system SHALL display frames as it renders them. Until the system displays the first frame after the wake, Flutter SHALL display the kept frame of a map that was hidden in its shown application, and no map frame otherwise. A feature query that Dart sends after the wake SHALL read a frame that the system displays.

#### Scenario: Overlay in the first frame after the wake
- **WHEN** a map with a polyline overlay sleeps and wakes, on a device on which laying out the overlay again takes longer than rendering a frame
- **THEN** the first frame that Flutter displays after the wake draws the overlay

#### Scenario: Kept frame until the first complete frame
- **WHEN** a map that is hidden in its shown application is shown again
- **THEN** Flutter displays the kept frame until the first complete frame after the wake, and displays no frame that the map rendered between the two

#### Scenario: Source that doesn't finish loading
- **WHEN** a map wakes, and a tile that its camera needs doesn't finish loading within 2 s after the wake
- **THEN** about 2 s after the wake, Flutter displays a frame with the most recent camera, drawn with the data the map has loaded

#### Scenario: Feature query right after the wake
- **WHEN** Dart sends a feature query at the position of a polyline overlay immediately after the map wakes
- **THEN** the result includes the overlay's feature

### Requirement: Failed render target replacement
When the system replaces the target that a map's render session renders into, after a resize or, on Android, for a new surface, and the replacement does not complete successfully, the system SHALL report a render error to Dart. A replacement that hasn't completed after 5 seconds SHALL count as a replacement that did not complete. The system SHALL NOT render into a surface or texture that it has released. When the render session accepted the replacement and the replacement did not complete successfully, the system SHALL end that render session and attach a new render session to the current target, without recreating the map or loading its style again. When the render session refused the replacement, the system SHALL keep the render session and the target it renders into. The application SHALL NOT crash in either case.

#### Scenario: Accepted replacement does not complete
- **WHEN** the map is resized, the render session accepts the replacement of its target, and the render session's work fails before the replacement has completed
- **THEN** one render error for the replacement is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Accepted replacement is still pending after 5 seconds
- **WHEN** the map is resized, the render session accepts the replacement of its target, and the replacement hasn't completed after 5 seconds while the render session's work doesn't fail
- **THEN** one render error for the replacement is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Accepted replacement completes with a failure
- **WHEN** the render session accepts the replacement of its target and the replacement completes with a failure status
- **THEN** a render error with the failure's message is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Refused replacement
- **WHEN** the render session refuses the replacement of its target
- **THEN** a render error is reported to Dart, and the render session keeps the target it rendered into before

### Requirement: Render session work that doesn't complete
The system SHALL wait at most 5 seconds for each operation that it starts on a map's render session: attaching the render session, detaching it, replacing its target, waiting for its pending frames, and a rendered-feature query. When an operation hasn't completed after 5 seconds, the system SHALL handle it as an operation that did not complete: an attach, detach or target replacement that didn't complete SHALL end the render session and SHALL be reported to Dart as a render error, and a query that didn't complete SHALL complete its `Future` with an error. An attach that didn't complete SHALL NOT leave the map with a render session that renders no frames. After Dart disposes a map, the system SHALL NOT wait for any operation of the map's render session except a detach, so that the map's threads stop without waiting for an operation that doesn't complete. The application SHALL NOT crash in any of these cases.

#### Scenario: Attach does not complete
- **WHEN** the map attaches a render session and the attach hasn't completed after 5 seconds
- **THEN** a render error is reported to Dart, the map ends the render session, and the map attaches a new render session at its next resize or wake

#### Scenario: Map disposed while a target replacement is pending
- **WHEN** Dart disposes a map while the replacement of its render session's target is pending and doesn't complete
- **THEN** the map's threads stop and its texture registration is released within 5 seconds, and no event of the map reaches Dart after the dispose

### Requirement: Frame choice on web
On web, a map SHALL have no display slots and no Flutter texture, and SHALL render on the page thread between Flutter frames. In each Flutter frame that Dart builds, Dart SHALL ask the system to choose the newest frame rendered into the map's canvas element that Dart hasn't chosen, and the system SHALL return its identifier, camera, viewport size and camera sequence number. When no rendered frame exists that Dart hasn't chosen, the system SHALL tell Dart, and Dart SHALL keep the frame it chose before. Dart SHALL draw the map's children and markers at the camera of the chosen frame. Where Flutter draws on the page thread, the browser SHALL show the chosen frame and the Flutter frame in the same rendering update, so that children and markers stay aligned with the map while the camera moves. Where Flutter's skwasm renderer draws on a Web Worker, as on a cross-origin isolated page, children and markers MAY be one frame behind the map while the camera moves.

#### Scenario: Markers aligned in a browser
- **WHEN** in Chrome, Safari or Firefox on the reference Mac, with Flutter drawing on the page thread, a screen recording is made while Dart pans the map on every Flutter frame, with markers drawn by MapLibre and by Flutter at the same coordinates
- **THEN** in each recorded frame with at least three marker pairs, the median distance between the two markers of a pair is at most 1 physical pixel

#### Scenario: No new rendered frame on web
- **WHEN** on web Dart asks the system to choose a frame, and every rendered frame has been chosen already
- **THEN** the system tells Dart, and Dart keeps drawing children and markers at the camera of the frame it chose before

#### Scenario: Resize on web
- **WHEN** on web the map widget is resized
- **THEN** the canvas element takes the new size times the pixel ratio, and the next chosen frame reports the new viewport size

### Requirement: Backends on web
On web, the system SHALL render every map of a page with one backend, which it SHALL choose when the page's first map is created: WebGPU when the browser gives a WebGPU adapter and isn't Safari, and WebGL2 otherwise. The system SHALL load the browser modules of only the chosen backend, once per page. When the browser has neither WebGPU nor WebGL2, or the modules fail to load, or the renderer fails to start, the map SHALL report a `MapigradeCreateException`.

#### Scenario: Chrome with WebGPU
- **WHEN** a map is created in desktop Chrome with a WebGPU adapter
- **THEN** the map renders with WebGPU, and the page loads no WebGL2 module

#### Scenario: Safari
- **WHEN** a map is created in Safari, whether or not it offers WebGPU
- **THEN** the map renders with WebGL2

#### Scenario: Second map on the page
- **WHEN** a page creates a second map after the first
- **THEN** the second map renders with the first map's backend, and the modules aren't loaded again

#### Scenario: Modules fail to load
- **WHEN** the browser can't download the browser modules
- **THEN** the map reports one `MapigradeCreateException`, and the application keeps running

### Requirement: Maps sleep on web
On web, a map SHALL sleep while the page is hidden, as Flutter reports with `AppLifecycleState.hidden`, and while Dart has told the system that the map is hidden in its application (requirement "Maps hidden in a shown application sleep"). While a map sleeps on web, the system SHALL NOT render frames for it, and SHALL keep its render session and canvas element. Dart commands sent while the map sleeps SHALL be accepted and SHALL take effect when the map wakes. When the page is shown and the map isn't hidden in its application, the map SHALL wake and render a frame with the most recent camera.

#### Scenario: Browser tab hidden
- **WHEN** on web the user switches to another browser tab while Dart changes the camera on every Flutter frame, and switches back after 10 seconds
- **THEN** no map frames are rendered while the tab is hidden, no error is reported, and after the tab is shown the map renders a frame with the most recent camera

#### Scenario: Map covered by a page on web
- **WHEN** on web a page covers the map, Dart tells the system that the map is hidden, and the page is removed
- **THEN** no map frames are rendered while the page covers the map, and after the page is removed the map renders a frame with the most recent camera without loading its style again

### Requirement: Size changes of a map with terrain
While a pitched map that displays terrain gets a new size in each Flutter frame, as when an application animates the height of the map widget, the system SHALL keep rendering the map, the application SHALL NOT crash, and the system SHALL NOT report a render error. After the last size change, the system SHALL display a frame of the last size. This applies on every platform, including Android devices with an Adreno GPU, whose driver crashed in `eglSwapBuffers` during such an animation.

#### Scenario: Height animation of a pitched map with terrain
- **WHEN** a map that displays terrain at a pitch of 60° gets a new height in each Flutter frame of an animation of 320 ms, first larger and then smaller
- **THEN** the application doesn't crash, no render error is reported, and after the animation the map displays a frame of the last size that shows the terrain

#### Scenario: Route playback on a Galaxy Z Flip8
- **WHEN** on a Galaxy Z Flip8 with Android 17 a map with terrain and hillshade at a pitch of 65° shrinks from the height of the page to 400 logical pixels in 320 ms, with a new size in each Flutter frame, 30 times in succession
- **THEN** the application doesn't crash

### Requirement: Render again after the GPU device is lost
When the operating system or the browser rejects a map's GPU work or takes its GPU device or context away, so that the map's render session can't render again, the system SHALL end that render session and attach a new one that doesn't use the lost GPU device, without recreating the map or loading its style again. While the map sleeps, the system SHALL attach the new render session when the map wakes. The map SHALL keep its camera, style, overlays and feature state. The application SHALL NOT crash.

#### Scenario: GPU work rejected in the background on iOS
- **WHEN** on an iPhone the system rejects the GPU work that a map submitted before the application went to the background, and the application is shown again
- **THEN** the map displays a frame with its most recent camera, and later camera changes are displayed, without the style being loaded again

#### Scenario: GPU device lost while the map is shown
- **WHEN** the render session of a shown map fails because its GPU device is lost
- **THEN** the map displays its next frame through a new render session on a GPU device that isn't the lost one

#### Scenario: WebGL2 context lost in a browser
- **WHEN** in a browser a map renders with WebGL2, and its canvas element loses its context and the browser restores it
- **THEN** the map displays a frame with its most recent camera

### Requirement: Texture release while Flutter reads a texture
On macOS, the system SHALL NOT crash the application when a map sleeps, stops keeping its displayed frame, or is disposed while Flutter reads one of its textures. From then on, the system SHALL give Flutter no further frame through the texture registrations that it releases, and SHALL release them after the reads that had started have finished, without waiting on the main thread. A map that wakes before that SHALL display its frames through new registrations.

#### Scenario: Map sleeps while Flutter reads its texture
- **WHEN** on macOS a map sleeps while Flutter's raster thread reads the texture of the map's displayed frame, 100 times in sequence with a wake after each sleep
- **THEN** the application doesn't crash, and after each wake Flutter displays a frame rendered after that wake

#### Scenario: Map disposed while Flutter reads its texture
- **WHEN** on macOS Dart disposes a map while Flutter's raster thread reads the texture of the map's displayed frame, for 50 maps in sequence
- **THEN** the application doesn't crash

#### Scenario: Kept frame released while Flutter reads its texture
- **WHEN** on macOS the application is hidden while a map that is hidden in it keeps its displayed frame, and Flutter's raster thread reads the texture of that frame
- **THEN** the application doesn't crash, and the system releases the registration of that texture

#### Scenario: Map wakes right after it sleeps
- **WHEN** on macOS a map sleeps and wakes before Flutter has finished a read that started before the sleep
- **THEN** Flutter displays the frames that the map renders after the wake, and the release of the earlier registrations doesn't remove a new one

#### Scenario: No registrations accumulate
- **WHEN** on macOS a map has slept and woken 100 times, and Flutter has finished its reads
- **THEN** the map has as many texture registrations as after its creation, and none after Dart disposes it

### Requirement: Events don't wait for Dart
On macOS, iOS and Android, sending an event of a map to Dart SHALL NOT wait for Dart code to run, for the Dart garbage collector, or for an isolate to start. The calls that Dart makes on the platform thread to choose a frame for display and to dispose a map SHALL NOT wait for a thread that sends an event. Events SHALL reach Dart in the order in which the system sent them.

#### Scenario: Frame choice while background isolates run Dart code
- **WHEN** on Android, background isolates of the application run Dart code that allocates without pause, while the map renders on every Flutter frame and Dart chooses a frame in every build
- **THEN** no frame choice waits for a thread that sends an event, and the map keeps displaying new frames

#### Scenario: Dispose while events are sent
- **WHEN** Dart disposes a map while the map's threads send events
- **THEN** dispose doesn't wait for Dart code, the garbage collector or an isolate start, and no event of the map reaches Dart after dispose returns

#### Scenario: Frame choice on Android sends no event
- **WHEN** on Android, Dart chooses a finished frame for display
- **THEN** the system sends no event for the choice, and Dart reports the chosen frame's camera, as requirement "Camera of each displayed frame" specifies, from the frame that the choice returns
