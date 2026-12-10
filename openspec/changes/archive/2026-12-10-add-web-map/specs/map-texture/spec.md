## MODIFIED Requirements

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

### Requirement: Camera of each displayed frame
The system SHALL report to Dart the camera (center, zoom, bearing and pitch, and for a `MapigradeMap` every field of the `map-widget` requirement "Camera model"), the viewport size and the projection that each frame was rendered with. The projection SHALL be the matrix with which the frame drew the map, so that Dart converts coordinates to the frame's screen positions as the frame drew them. The report SHALL identify the frame, so that Dart can tell which camera a frame corresponds to. On macOS and iOS, the system SHALL send the report when Flutter takes the frame for display, and the report SHALL include the time at which Flutter took it, on the same clock as Flutter's frame timings, so that Dart can match the frame to the Flutter frame that displayed it. On Android, the system SHALL send the report when Dart chooses the frame for display (requirement "Display slots"), and on web when Dart chooses the frame for display (requirement "Frame choice on web"); on both, the report SHALL have no display time. Each camera update from Dart SHALL carry a sequence number, and the report SHALL include the sequence number of the camera update that the frame was rendered with. The system SHALL also report each frame when it has finished rendering, before Flutter displays it, with the same camera, viewport size, identifier and sequence number, and, except on web, with the display slot that holds it.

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

### Requirement: Supported platforms
The system SHALL support macOS 14.3 or later on arm64, iOS 15.0 or later on arm64 devices, the iOS simulator on arm64 Macs, Android 10 (API level 29) or later on devices and emulators with the ABI `arm64-v8a`, `armeabi-v7a` or `x86_64`, and, with a hosted pin, the current desktop versions of Chrome, Safari and Firefox with WebGPU or WebGL2. With a release pin, the system SHALL NOT support web. With a hosted pin, as the `package-distribution` requirement "Native libraries from the pinned release" defines it, the system SHALL support Android only on the ABIs of the hosted build's Android presets, and only macOS and iOS when the hosted pin states no Android archives. The same Dart API SHALL work on every supported platform without platform-specific calls from the application.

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
- **WHEN** an application that depends on `mapigrade` with a hosted pin that states Android archives is built in release mode and installed on the reference Android device
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: Test harness in a browser
- **WHEN** the test harness is built for web with a hosted pin and opened in Chrome, Safari and Firefox on the reference Mac
- **THEN** in each browser the map appears in the widget, and style, camera, resize and dispose work as specified

#### Scenario: Web with a release pin
- **WHEN** an application that depends on `mapigrade` with a release pin is built for web and creates a map
- **THEN** `Mapigrade.isSupported` is false, and the map reports a `MapigradeCreateException`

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


## ADDED Requirements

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
