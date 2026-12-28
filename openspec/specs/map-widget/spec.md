# map-widget Specification

## Purpose

Defines `MapigradeMap`, a widget that displays a MapLibre map without `flutter_map`, whose camera MapLibre owns: the widget, its camera controller, the camera model and limits, camera commands and the camera streams.

## Requirements

### Requirement: Map widget
`mapigrade` SHALL provide `MapigradeMap`, a widget that displays a map style in its full size, through a Flutter `Texture` on macOS, iOS and Android and through a canvas element on web, as the `map-texture` capability describes. It SHALL take a `StyleSource`, an initial camera, camera limits, gesture options, an optional `MapigradeController`, an optional `MapigradeCameraController`, header rules, an optional default `User-Agent`, an optional `MapigradeMetrics`, experimental options, callbacks for a loaded style and for failures, the tap callbacks of the `map-gestures` capability, and children drawn above the map. It SHALL NOT depend on `flutter_map`. Header rules, the default `User-Agent`, `asset://` URLs, the Android network security configuration, the terrain drape memory limit and the experimental options SHALL behave as the `map-layer` requirements "HTTP headers", "Default User-Agent", "Flutter assets", "Android network security configuration", "Terrain drape memory limit" and "Experimental map options" describe for `MapigradeLayer`. Failures SHALL be reported as the `map-layer` requirement "Failure reporting" describes, with the types `MapigradeLoadException`, `MapigradeRenderException`, `MapigradeCreateException` and `MapigradeOverlayException`. The metrics object SHALL behave as the `map-layer` requirement "Metrics" describes for the layer. On web, the map SHALL NOT send the default `User-Agent`, because the browser sets `User-Agent`, and the browser MAY replace a `User-Agent` that a header rule sets; the map SHALL send the headers of header rules with each request, and a request with such headers SHALL NOT follow a redirect. On web, an `asset://` URL SHALL load the Flutter asset of the web build.

#### Scenario: Map displayed
- **WHEN** an application places a `MapigradeMap` with a style URL and an initial camera
- **THEN** the widget shows the style at that camera once the style has loaded, and `onStyleLoaded` is called once

#### Scenario: Style changed
- **WHEN** the application rebuilds the widget with a different style URL
- **THEN** the map keeps its camera and shows the new style, and `onStyleLoaded` is called again

#### Scenario: Style fails to load
- **WHEN** the style URL can't be loaded
- **THEN** the failure callback receives one `MapigradeLoadException`, and the application keeps running

#### Scenario: Default User-Agent
- **WHEN** an application places a `MapigradeMap` with `defaultUserAgent: 'ExampleApp/1.2'` and no header rules
- **THEN** each HTTP request of the map has `User-Agent: ExampleApp/1.2`

#### Scenario: No flutter_map
- **WHEN** an application that depends only on `mapigrade` places a `MapigradeMap`
- **THEN** `flutter_map` isn't in the application's dependency graph

#### Scenario: Overlay failure in a MapigradeMap
- **WHEN** a `MapigradeMap` has a style overlay in its children with a layer that names a source that neither the style nor a style overlay has
- **THEN** the failure callback receives one `MapigradeOverlayException` with the failure `sourceMissing`

#### Scenario: Header rule on web
- **WHEN** on web an application places a `MapigradeMap` with the rule `https://tiles.example.com/**` and the header `X-Access-Key: k1`, and the tile server allows that header in its CORS preflight response
- **THEN** each tile request to `tiles.example.com` has `X-Access-Key: k1`, and the map displays the tiles

#### Scenario: Default User-Agent on web
- **WHEN** on web an application places a `MapigradeMap` with `defaultUserAgent: 'ExampleApp/1.2'`
- **THEN** the map displays its style, and its requests have the browser's `User-Agent`

#### Scenario: Asset style on web
- **WHEN** on web an application places a `MapigradeMap` with a style at `asset://assets/style.json` that the application lists as an asset
- **THEN** the map displays the style

#### Scenario: Default terrain drape memory limit
- **WHEN** an application places a `MapigradeMap` without `experimental`
- **THEN** the map is created with a terrain drape memory limit of 268,435,456 bytes

#### Scenario: No terrain drape memory limit
- **WHEN** an application places a `MapigradeMap` with `experimental: ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)`
- **THEN** the map is created without a terrain drape memory limit

### Requirement: Process-wide settings
`mapigrade` SHALL provide `Mapigrade`, a class with only static members: `isSupported`, which states whether a map can be created in this process, and `maximumCacheSizeBytes`, the maximum size of the tile cache as the `map-texture` requirement "Maximum tile cache size" describes. `MapigradeLayer.isSupported` and `MapigradeLayer.maximumCacheSizeBytes` SHALL read and write the same values. On web, `Mapigrade.isSupported` SHALL be true when the package contains browser modules, as the `package-distribution` requirement "Browser modules of the pinned build" describes, and the browser has WebGPU or WebGL2, and false otherwise. Where `Mapigrade.isSupported` is false, a `MapigradeMap` SHALL report one `MapigradeCreateException`, draw nothing, and still build its children.

#### Scenario: Unsupported platform
- **WHEN** an application runs in a browser with neither WebGPU nor WebGL2 and places a `MapigradeMap`
- **THEN** `Mapigrade.isSupported` is false, the failure callback receives one `MapigradeCreateException`, and the children are built

#### Scenario: Shared cache setting
- **WHEN** an application sets `Mapigrade.maximumCacheSizeBytes` to 10 MiB
- **THEN** `MapigradeLayer.maximumCacheSizeBytes` is 10 MiB

#### Scenario: Supported browser
- **WHEN** an application that depends on `mapigrade` runs in desktop Chrome, and the package contains browser modules
- **THEN** `Mapigrade.isSupported` is true, and a `MapigradeMap` displays its style

### Requirement: Camera limits
The widget SHALL take `CameraLimits` with a minimum and a maximum zoom, a minimum and a maximum pitch, and optional `GeoBounds` that the camera's center stays within. The default maximum pitch SHALL be 85, so that the camera can look across terrain. The maximum pitch SHALL apply at every zoom, and the limits SHALL NOT restrict the bearing at any zoom. Camera commands and the initial camera SHALL NOT take the camera outside the limits. A gesture MAY take the camera past a limit of the zoom, the pitch or the bounds while it moves the camera, by at most 0.75 zoom levels, 12 degrees of pitch and 120 logical pixels, with a resistance that increases with the distance. When the gesture and its glide end, the camera SHALL return to the nearest camera within the limits. While the camera is past a limit, the camera that the widget reports SHALL be the camera of the displayed frame, so its zoom, pitch or center can be outside the limits and its pitch can be negative. When the application rebuilds the widget with different limits, a camera outside them SHALL move to the nearest camera within them.

#### Scenario: Maximum pitch
- **WHEN** the limits have a maximum pitch of 60 and a gesture tilts the map past it
- **THEN** the camera's pitch never exceeds 72, and is 60 when the camera has come to rest

#### Scenario: Default maximum pitch
- **WHEN** the widget has no limits and a gesture tilts the map as far as it goes
- **THEN** the camera's pitch is 85 when the camera has come to rest

#### Scenario: Pitch at low zoom
- **WHEN** the widget has no limits and the application jumps to a camera with zoom 2, pitch 50 and bearing 90
- **THEN** a displayed frame has zoom 2, pitch 50 and bearing 90, within 0.001

#### Scenario: Pinch past the minimum zoom
- **WHEN** the limits have a minimum zoom of 4 and the user pinches the map at zoom 4 to zoom out, and lifts the fingers
- **THEN** the zoom decreases to no less than 3.25 while the fingers move, and returns to 4 after they lift

#### Scenario: Command past a limit
- **WHEN** the limits have a maximum zoom of 16 and the application eases to a camera with zoom 18
- **THEN** no displayed frame of the ease has a zoom above 16

#### Scenario: Bounds
- **WHEN** the limits have bounds and a camera command targets a center outside them
- **THEN** the camera's center stays within the bounds

### Requirement: Camera controller
`mapigrade` SHALL provide `MapigradeCameraController`, which an application creates and gives to `MapigradeMap`. It SHALL be attached to at most one `MapigradeMap` at a time, as the `feature-query` requirement "Map controller" describes for `MapigradeController`, and calls on a detached controller, or before the map exists, SHALL fail with a `StateError`. It SHALL NOT extend or be extended by `MapigradeController`. Its `camera` SHALL be the camera of the frame that the widget displayed in the last Flutter frame it built, and SHALL be the initial camera before the first displayed frame.

#### Scenario: Camera of the displayed frame
- **WHEN** a gesture moves the camera and the application reads `camera` in a build
- **THEN** it equals the camera of the frame that the widget displays in that build

#### Scenario: Detached controller
- **WHEN** an application calls a camera command on a controller that isn't given to a widget in the tree
- **THEN** the returned `Future` completes with a `StateError`

#### Scenario: Camera controller given to two widgets
- **WHEN** a release build places two `MapigradeMap` widgets with the same `MapigradeCameraController`
- **THEN** the widget that received the controller second throws a `StateError`, and Flutter reports it

### Requirement: Camera commands
The camera controller SHALL provide commands that jump to a camera, ease to a camera, fly to a camera, fit the camera to `GeoBounds` with optional padding, bearing and pitch, and cancel running transitions. A camera given to a command MAY omit fields, which keep their values. Each command except cancel SHALL return a `Future` that completes with a `CameraTransitionOutcome` when its transition ends: `completed` when it reached its target, `cancelled` when a cancel or a gesture stopped it, and `replaced` when a later command set every field it was still animating. Ease and fly SHALL take an optional duration.

#### Scenario: Jump
- **WHEN** the application jumps to a camera with zoom 12
- **THEN** the `Future` completes with `completed`, and a displayed frame after it has zoom 12

#### Scenario: Gesture interrupts a fly
- **WHEN** a fly is running and the user starts a pan
- **THEN** the fly's `Future` completes with `cancelled`, and the pan moves the map

#### Scenario: Fit to bounds
- **WHEN** the application fits the camera to the bounds of a route with 20 logical pixels of padding
- **THEN** every point of the route is at least 20 logical pixels inside the widget's edges in the frame after the transition

### Requirement: Camera streams
The camera controller SHALL provide a stream of `CameraChange` values, one for each displayed frame whose camera differs from the previous displayed frame's, each with the frame's camera and a `CameraChangeSource` that states whether a gesture or a command moved it. It SHALL also provide a stream that emits each time the camera comes to rest: when no gesture, glide, snap, return to the camera limits or camera transition is moving it. A return to the camera limits SHALL have the source `gesture`.

#### Scenario: Pan reports gesture changes
- **WHEN** the user pans the map
- **THEN** the stream emits `CameraChange` values with the source `gesture`, and the rest stream emits once after the pan and its glide end

#### Scenario: Command reports command changes
- **WHEN** the application eases to a camera
- **THEN** the stream emits `CameraChange` values with the source `command`, and the rest stream emits once after the ease ends

#### Scenario: Rest after a return to the limits
- **WHEN** the user pinches the map past its minimum zoom and lifts the fingers
- **THEN** the changes while the zoom returns have the source `gesture`, and the rest stream emits once, when the zoom is the minimum zoom

### Requirement: Map hidden in the application
`MapigradeMap` SHALL tell the system that its map is hidden in the application while Flutter disables tickers for the widget, as for a route that an opaque route covers, or while `Visibility.of` reports the widget's context as not visible, as for a child of an `IndexedStack` that the stack doesn't show. It SHALL tell the system that its map is shown when neither applies. The map then sleeps and wakes as the `map-texture` requirement "Maps hidden in a shown application sleep" describes. The widget SHALL NOT have an option that turns this off. A route that doesn't cover the widget's route opaquely, such as a dialog, SHALL NOT make the map hidden.

#### Scenario: Page pushed over the map
- **WHEN** the application pushes an opaque page over the route that contains a `MapigradeMap`, and the push transition ends
- **THEN** the map sleeps, and when the page is popped the widget displays the frame it displayed before the push until the map displays a frame with the most recent camera

#### Scenario: Dialog over the map
- **WHEN** the application shows a dialog over the route that contains a `MapigradeMap`
- **THEN** the map doesn't sleep

#### Scenario: Tab not shown
- **WHEN** a `MapigradeMap` is a child of an `IndexedStack`, and the application shows another child of the stack
- **THEN** the map sleeps, and wakes when the application shows its child again

### Requirement: Camera fields
A camera SHALL be a `MapigradeCamera` value with every field of MapLibre's camera, in MapLibre's conventions: a center as a `LatLng`, the center's altitude in meters above sea level, the zoom of 512-pixel tiles, the bearing in degrees clockwise from north, the pitch in degrees from looking straight down, the roll in degrees, the vertical field of view in degrees, and the focus as a `FractionalOffset`, which is the point of the widget where the center is drawn: (0, 0) is the top-left corner, (1, 1) the bottom-right corner, and (0.5, 0.5) the middle. An initial camera that omits the altitude, roll, field of view or focus SHALL get MapLibre's defaults for them; the default focus is the middle. The map SHALL start at the initial camera, limited by the camera limits.

#### Scenario: Initial camera with pitch
- **WHEN** an application places a `MapigradeMap` with an initial camera of zoom 14, bearing 30, pitch 45, roll 10 and field of view 50
- **THEN** the first displayed frame's camera has zoom 14, bearing 30, pitch 45, roll 10 and field of view 50, within 0.001

#### Scenario: Focus moves the center
- **WHEN** an application places a `MapigradeMap` 800 logical pixels tall with an initial camera whose focus is (0.5, 0.75)
- **THEN** the camera's center coordinate is drawn 200 logical pixels below the widget's vertical middle, within 0.5 logical pixels, and the camera of the first displayed frame has the focus (0.5, 0.75), within 0.001

#### Scenario: Default focus
- **WHEN** an application places a `MapigradeMap` with an initial camera that has no focus
- **THEN** the camera's center coordinate is drawn in the widget's middle, within 0.5 logical pixels, and the camera of the first displayed frame has the focus (0.5, 0.5)

#### Scenario: Zoom convention
- **WHEN** a `MapigradeMap` and a `MapigradeLayer` in a `flutter_map` map show the same center, the map at zoom 10 and the `flutter_map` camera at zoom 11
- **THEN** both show the map at the same scale

### Requirement: Focus argument errors
A focus whose `dx` or `dy` isn't between 0 and 1 SHALL be an argument error. `MapigradeMap` SHALL throw an `ArgumentError` that names `focus` when it is inserted into the tree or rebuilt with such an initial camera. A camera command given such a camera SHALL complete with an `ArgumentError` that names `focus`, and SHALL NOT move the camera.

#### Scenario: Focus outside the widget
- **WHEN** a release build places a `MapigradeMap` with an initial camera whose focus is (0.5, 1.5)
- **THEN** the widget throws an `ArgumentError` that names `focus` when it is inserted into the tree, and Flutter reports it at the `MapigradeMap`

#### Scenario: Command with a focus outside the widget
- **WHEN** the application eases to a camera whose focus is (-0.1, 0.5)
- **THEN** the `Future` completes with an `ArgumentError` that names `focus`, and the camera doesn't move

### Requirement: Fit placement
A fit of the camera to `GeoBounds` SHALL place the area in the widget less the fit's padding, centered in what remains. After the fit, the camera's focus SHALL be the middle of what remains.

#### Scenario: Fit with uneven padding
- **WHEN** the map is 800 logical pixels tall, and the application fits the camera at pitch 0 to the bounds of a route with padding of 400 logical pixels at the top and 20 elsewhere
- **THEN** in the frame after the transition every point of the route is in the lower half of the widget, at least 20 logical pixels inside its edges, the middle of the route's bounds is drawn 190 logical pixels below the widget's vertical middle, within 1 logical pixel, and the camera's focus is (0.5, 0.7375), within 0.001
