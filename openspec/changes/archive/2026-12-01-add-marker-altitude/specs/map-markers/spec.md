## ADDED Requirements

### Requirement: Marker altitude
A marker SHALL have an altitude: a finite number of meters above the ground that the displayed frame draws at its coordinate, terrain included, with 0 as the default. A marker's point SHALL be the point at its altitude above its coordinate. A marker SHALL be placed at the position at which the displayed frame draws its point, which is the position that `MapigradeFrame.project` gives for the marker's coordinate and altitude. An upright marker SHALL place the point of its child that its alignment names at that position. A marker with the pitch alignment `map` SHALL lie in the horizontal plane through its point. A marker's scaling with perspective and its order by distance from the camera SHALL use its point instead of its coordinate on the ground. A marker with an altitude SHALL be placed at its point in the first Flutter frame that shows it, including a marker that the application adds or moves while the map renders no frame, and SHALL stay at its point in every displayed frame while the camera moves. A marker with the altitude 0 SHALL be placed as the requirement "Markers on the drawn ground" describes. An altitude that isn't finite SHALL fail an assertion in debug builds.

#### Scenario: Raised pin under pitch
- **WHEN** the camera is at rest with pitch 60, and a marker with the alignment `bottomCenter` has a road junction's coordinate and the altitude 1,000
- **THEN** the bottom center of the marker's child is at the position that `MapigradeFrame.project` gives for the junction at the altitude 1,000, within 1 logical pixel, and above the position of the junction on the drawn ground

#### Scenario: Raised pin over a summit
- **WHEN** the style has terrain, the camera is at rest with pitch 60, and a marker with the alignment `bottomCenter` has a summit's coordinate and the altitude 500
- **THEN** the bottom center of the marker's child is at the position that `MapigradeFrame.project` gives for the summit at the altitude 500, within 1 logical pixel

#### Scenario: Raised marker on the map
- **WHEN** a marker with the pitch alignment `map` has the altitude 1,000 and the pitch is 60
- **THEN** each corner of the marker's child is drawn at the position of the corresponding point of the horizontal plane 1,000 meters above the drawn ground at the marker's coordinate

#### Scenario: Raised marker while the camera moves
- **WHEN** the style has terrain, markers have the altitude 1,000, and the camera pans and tilts over mountains
- **THEN** in every Flutter frame each marker is at the position at which the displayed frame draws its point, within 1 logical pixel

#### Scenario: Raised marker added while the map is idle
- **WHEN** the style has terrain, the map has rendered its last frame and is idle, and the application adds a marker at a summit's coordinate with the altitude 500
- **THEN** the first Flutter frame that shows the marker draws it at the position at which the displayed frame draws the point 500 meters above the summit

#### Scenario: Default altitude
- **WHEN** a marker doesn't set its altitude
- **THEN** the marker is placed where the displayed frame draws its coordinate on the ground, as the requirement "Markers on the drawn ground" describes

#### Scenario: Raised marker visible above an off-screen coordinate
- **WHEN** the pitch is 60, a marker has the altitude 1,000, its coordinate on the drawn ground is below the bottom edge of the widget, and its point is drawn inside the widget
- **THEN** the marker is drawn and receives hit tests where it is drawn

#### Scenario: Altitude that isn't finite
- **WHEN** a debug build creates a marker with the altitude `double.nan` or `double.infinity`
- **THEN** the constructor fails an assertion

## MODIFIED Requirements

### Requirement: Markers
`mapigrade` SHALL provide `MapigradeMarkers`, a widget that a `MapigradeMap` takes among its children, with a list of `MapigradeMarker` values, each with a coordinate, an altitude, an alignment, a pitch alignment, a rotation alignment, a setting to scale with perspective, and a child widget. Each marker SHALL place the point of its child that its alignment names at the position of its point, as the requirement "Marker altitude" defines it, in the displayed frame, in every displayed frame, including while the camera moves. The child SHALL choose its own size. Moving the markers to a new frame SHALL NOT rebuild the markers' children. A marker's child SHALL receive hit tests where it is drawn.

#### Scenario: Pin at a coordinate during a pan
- **WHEN** a marker with the alignment `bottomCenter` marks a coordinate and the camera pans at 1,000 logical px/s
- **THEN** in each displayed frame, the bottom center of the marker's child is where that frame draws the coordinate, within 1 logical pixel

#### Scenario: No rebuild per frame
- **WHEN** the camera pans for 2 seconds
- **THEN** the build method of a marker's child isn't called

#### Scenario: Tap on a marker
- **WHEN** a marker's child has a `GestureDetector` and the user taps the child where it is drawn
- **THEN** the child's tap callback is called

### Requirement: Hidden markers
A marker whose point, as the requirement "Marker altitude" defines it, is behind the camera or farther than the ground that the frame draws, or whose drawn area doesn't overlap the widget, SHALL NOT be drawn and SHALL NOT receive hit tests. Hidden markers SHALL stay mounted, so that their children keep their `State`. Markers SHALL NOT be hidden behind terrain, at any altitude.

#### Scenario: Marker leaves and returns
- **WHEN** a marker's child runs an animation, the camera pans until the marker is off screen and pans back
- **THEN** the animation continued while the marker was hidden, and the child's `State` is the same object

#### Scenario: Beyond the visible ground
- **WHEN** the pitch is 85 and a marker's coordinate is farther than the ground that the frame draws
- **THEN** the marker isn't drawn

#### Scenario: Raised marker behind a ridge
- **WHEN** the style has terrain, and a marker with the altitude 500 has a coordinate in a valley that a ridge hides from the camera
- **THEN** the marker is drawn
