## REMOVED Requirements

### Requirement: Camera model
**Reason**: FFI release v0.202612.5 replaced the camera's padding with a focus, and the requirement "Camera fields" replaces this one with `MapigradeCamera.focus` in place of `padding`. A MODIFIED requirement can't drop the scenario "Padding moves the center".
**Migration**: Replace `padding` with `focus`, as the CHANGELOG describes.

## ADDED Requirements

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
