## MODIFIED Requirements

### Requirement: Frame projection
`mapigrade` SHALL provide `MapigradeFrame`, which a descendant of a `MapigradeMap` reads with `MapigradeFrame.of(context)`. It SHALL describe the frame that the map displays in the current Flutter frame: its camera, its logical size, whether it draws the map as a globe, a conversion of a coordinate, with an optional altitude in meters above the ground that the frame draws, to a logical position relative to the widget's top-left corner, and a conversion of a position to the coordinate where the position's line of sight meets the ground that the frame draws. The ground that the frame draws SHALL include the terrain of a style with a `terrain` property. The conversions SHALL use the projection that the frame was drawn with, so that they agree with the displayed frame including its pitch, its terrain and its globe, and SHALL NOT wait for the map to render. The conversion of a coordinate SHALL give no position for a coordinate behind the camera, and the conversion of a position SHALL give no coordinate for a position above the horizon. A widget that reads `MapigradeFrame.of(context)` SHALL be rebuilt when the displayed frame changes.

`MapigradeFrame.globe` SHALL be true when the frame draws the map as a globe, alone or blending into Mercator, and false when it draws Mercator. On a frame whose `globe` is true:
- the conversion of a coordinate with the altitude 0 SHALL give the position at which the frame draws the coordinate on the globe, and SHALL give no position when the globe hides the coordinate from the camera;
- the conversion of a coordinate with an altitude other than 0 SHALL give no position;
- the conversion of a position SHALL give the coordinate where the frame draws the globe at the position, and SHALL give no coordinate for a position outside the globe.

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

#### Scenario: Globe flag
- **WHEN** the style's projection is `vertical-perspective`, and then the application sets it to `mercator`
- **THEN** `MapigradeFrame.globe` is true in the frames drawn with `vertical-perspective` and false in the frames drawn with `mercator`

#### Scenario: Globe flag while blending
- **WHEN** the style's projection is `globe` and the camera is at rest at zoom 11.5, where MapLibre blends the globe into Mercator
- **THEN** `MapigradeFrame.globe` is true

#### Scenario: Coordinate on the near side of a globe
- **WHEN** the style's projection is `vertical-perspective`, the camera is at rest at zoom 2 over Europe, and a descendant converts the coordinate of Madrid
- **THEN** the position is where the displayed frame draws Madrid, within 1 logical pixel

#### Scenario: Coordinate on the far side of a globe
- **WHEN** the style's projection is `vertical-perspective`, the camera is at rest at zoom 2 over Europe, and a descendant converts the coordinate of Adelaide
- **THEN** the conversion gives no position

#### Scenario: Altitude on a globe
- **WHEN** the style's projection is `vertical-perspective` and a descendant converts the coordinate of Madrid with the altitude 1,000
- **THEN** the conversion gives no position

#### Scenario: Position outside the globe
- **WHEN** the style's projection is `vertical-perspective`, the camera is at rest at zoom 1, and a descendant converts a position in a corner of the widget outside the drawn globe
- **THEN** the conversion gives no coordinate

#### Scenario: Round trip on a globe
- **WHEN** the style's projection is `vertical-perspective` and a descendant converts a position on the drawn globe to a coordinate and back
- **THEN** the result is within 0.5 logical pixels of the position

## ADDED Requirements

### Requirement: Markers on a globe
On a frame whose `MapigradeFrame.globe` is true, `MapigradeMarkers` SHALL draw its markers as follows, instead of as the requirements "Marker alignment with the map", "Marker size", "Marker order and copies of the world", "Markers on the drawn ground" and "Marker altitude" describe:
- A marker with the pitch alignment `viewport` and the altitude 0 SHALL place the point of its child that its alignment names at the position that `MapigradeFrame.project` gives for its coordinate, and SHALL be drawn upright, facing the screen, at its child's size whatever its setting to scale with perspective. With the rotation alignment `map`, the child's top SHALL point in the direction of the camera's bearing.
- A marker whose coordinate the globe hides from the camera SHALL NOT be drawn and SHALL NOT receive hit tests.
- A marker with the pitch alignment `map`, or with an altitude other than 0, SHALL NOT be drawn and SHALL NOT receive hit tests.
- Markers that are drawn SHALL be drawn in list order, later above.

A marker that isn't drawn SHALL stay mounted, as the requirement "Hidden markers" describes. On a frame whose `MapigradeFrame.globe` is false, markers SHALL be drawn as the other requirements of this capability describe. Markers SHALL stay aligned with the displayed frame while the camera moves on a globe, as they do on Mercator.

#### Scenario: Pin on a globe during a rotation
- **WHEN** the style's projection is `vertical-perspective`, a marker with the alignment `bottomCenter` marks Madrid, and the camera's center moves east at zoom 2
- **THEN** in each displayed frame in which the globe doesn't hide Madrid, the bottom center of the marker's child is where that frame draws Madrid, within 1 logical pixel

#### Scenario: Pin turns to the far side
- **WHEN** the style's projection is `vertical-perspective`, a marker marks Adelaide, its child runs an animation, and the camera's center moves from Australia to Europe and back at zoom 2
- **THEN** the marker isn't drawn and receives no hit tests while the globe hides Adelaide, it is drawn again on Adelaide when Adelaide comes back into view, and its child's `State` is the same object

#### Scenario: Tap on a pin on a globe
- **WHEN** the style's projection is `globe`, the camera is at zoom 2, and the user taps the child of a marker on the near side of the globe
- **THEN** the child's tap callback is called

#### Scenario: Raised marker and ground marker on a globe
- **WHEN** the style's projection is `vertical-perspective`, one marker on the near side has the altitude 1,000, and another has the pitch alignment `map`
- **THEN** neither marker is drawn, and neither receives hit tests

#### Scenario: Perspective scaling on a globe
- **WHEN** the style's projection is `vertical-perspective` and two markers on the near side of the globe, one near the globe's edge and one near its center, have the setting to scale with perspective on
- **THEN** both are drawn at their children's size

#### Scenario: Globe hands over to Mercator
- **WHEN** the style's projection is `globe`, a marker with the altitude 1,000 marks a coordinate near the camera's center, and the camera zooms from 10 to 13
- **THEN** the marker isn't drawn in the frames whose `MapigradeFrame.globe` is true, and is drawn at its point, as the requirement "Marker altitude" describes, in the frames whose `MapigradeFrame.globe` is false
