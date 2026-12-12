## MODIFIED Requirements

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
