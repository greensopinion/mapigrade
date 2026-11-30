## MODIFIED Requirements

### Requirement: Frame projection
`mapigrade` SHALL provide `MapigradeFrame`, which a descendant of a `MapigradeMap` reads with `MapigradeFrame.of(context)`. It SHALL describe the frame that the map displays in the current Flutter frame: its camera, its logical size, a conversion of a coordinate, with an optional altitude in meters above the ground that the frame draws, to a logical position relative to the widget's top-left corner, and a conversion of a position to the coordinate where the position's line of sight meets the ground that the frame draws. The ground that the frame draws SHALL include the terrain of a style with a `terrain` property. The conversions SHALL use the projection that the frame was drawn with, so that they agree with the displayed frame including its pitch and terrain, and SHALL NOT wait for the map to render. The conversion of a coordinate SHALL give no position for a coordinate behind the camera, and the conversion of a position SHALL give no coordinate for a position above the horizon. A widget that reads `MapigradeFrame.of(context)` SHALL be rebuilt when the displayed frame changes.

#### Scenario: Coordinate to position under pitch
- **WHEN** the camera is at rest with pitch 60 and bearing 30, and a descendant converts the coordinate of a road junction
- **THEN** the position is where the displayed frame draws the junction, within 1 logical pixel

#### Scenario: Round trip
- **WHEN** a descendant converts a position below the horizon to a coordinate and back
- **THEN** the result is within 0.5 logical pixels of the position

#### Scenario: Behind the camera
- **WHEN** the pitch is 80 and a descendant converts a coordinate behind the camera
- **THEN** the conversion gives no position

#### Scenario: Coordinate on terrain
- **WHEN** the style has terrain, the camera is at rest with pitch 60 looking at a mountainside, and a descendant converts the coordinate of a summit
- **THEN** the position is where the displayed frame draws the summit, within 1 logical pixel

#### Scenario: Position on terrain
- **WHEN** the style has terrain and a descendant converts the position where the displayed frame draws a summit
- **THEN** the coordinate is the summit's, within the distance that 1 logical pixel covers there

## ADDED Requirements

### Requirement: Markers on the drawn ground
A marker SHALL be placed at the position where the displayed frame draws its coordinate on the ground, terrain included, so that over terrain an upright marker stands on the drawn ground and a marker with the pitch alignment `map` lies at the height of the drawn ground at its coordinate. A marker with the pitch alignment `map` SHALL keep its orientation in a horizontal plane and SHALL NOT follow the slope of the terrain. A marker SHALL be placed on the drawn ground in the first Flutter frame that shows it, including a marker that the application adds or moves while the map renders no frame. Markers SHALL stay aligned with the displayed frame while the camera moves, as they do without terrain.

#### Scenario: Pin on a summit
- **WHEN** the style has terrain, the camera is at rest with pitch 60, and a marker with the default alignments has a summit's coordinate
- **THEN** the bottom center of the marker's child is where the displayed frame draws the summit, within 1 logical pixel

#### Scenario: Arrow on a slope
- **WHEN** the style has terrain and a marker with the pitch alignment `map` has a coordinate on a slope
- **THEN** the marker is drawn at the height of the drawn ground at its coordinate, in a horizontal plane

#### Scenario: Marker added while the map is idle
- **WHEN** the style has terrain, the map has rendered its last frame and is idle, and the application adds a marker at a summit's coordinate
- **THEN** the first Flutter frame that shows the marker draws it where the displayed frame draws the summit

#### Scenario: Camera moves over terrain
- **WHEN** the style has terrain and the camera pans and tilts over mountains with markers on them
- **THEN** in every Flutter frame each marker is where the displayed frame draws its coordinate, within 1 logical pixel
