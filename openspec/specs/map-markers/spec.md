# map-markers Specification

## Purpose

Defines how Flutter widgets are drawn over a `MapigradeMap` at coordinates: the projection of each displayed frame, `MapigradeFrame`, and the markers that `MapigradeMarkers` places, aligns, scales, orders and hides.

## Requirements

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

### Requirement: Markers
`mapigrade` SHALL provide `MapigradeMarkers`, a widget that a `MapigradeMap` takes among its children, with a list of `MapigradeMarker` values, each with a coordinate, an altitude, an alignment, a pitch alignment, a rotation alignment, a setting to scale with perspective, and a child widget. Each marker SHALL place the point of its child that its alignment names at the position of its point, as the requirement "Marker altitude" defines it, in the displayed frame, in every displayed frame, including while the camera moves. The child SHALL choose its own size. Moving the markers to a new frame SHALL NOT rebuild the markers' children. A marker's child SHALL receive hit tests where it is drawn. A `MapigradeMarkers` that isn't below a `MapigradeMap` SHALL throw a `StateError` that states that it must be below a `MapigradeMap` when it is inserted into the tree, in every build.

#### Scenario: Pin at a coordinate during a pan
- **WHEN** a marker with the alignment `bottomCenter` marks a coordinate and the camera pans at 1,000 logical px/s
- **THEN** in each displayed frame, the bottom center of the marker's child is where that frame draws the coordinate, within 1 logical pixel

#### Scenario: No rebuild per frame
- **WHEN** the camera pans for 2 seconds
- **THEN** the build method of a marker's child isn't called

#### Scenario: Tap on a marker
- **WHEN** a marker's child has a `GestureDetector` and the user taps the child where it is drawn
- **THEN** the child's tap callback is called

#### Scenario: Markers outside a MapigradeMap
- **WHEN** a debug or a release build places a `MapigradeMarkers` that isn't below a `MapigradeMap`
- **THEN** it throws a `StateError` when it is inserted into the tree, and Flutter reports it

### Requirement: Marker alignment with the map
A marker's pitch alignment and rotation alignment SHALL each be a `MarkerAlignment`, `viewport` or `map`, as MapLibre's `icon-pitch-alignment` and `icon-rotation-alignment` define them, with `viewport` as the default of both. With the pitch alignment `viewport`, the child SHALL be drawn upright, facing the screen. With the pitch alignment `map`, the child SHALL be drawn on the ground plane at its coordinate, so that the frame's perspective shortens and shrinks it as it does the map. With the rotation alignment `viewport`, the child's top SHALL point to the top of the screen. With the rotation alignment `map`, the child's top SHALL point to the map's north. A marker drawn on the ground plane SHALL receive hit tests where it is drawn.

#### Scenario: Pin upright under pitch
- **WHEN** a marker has the default alignments and the pitch is 60
- **THEN** the marker's child is drawn upright and unrotated

#### Scenario: Wind arrow on the ground
- **WHEN** a marker with the pitch alignment `map` and the rotation alignment `map` draws an arrow that points up, the bearing is 90 and the pitch is 60
- **THEN** the arrow is drawn on the ground pointing to the map's north, and shorter on the screen than it is wide

### Requirement: Marker size
An upright marker SHALL be drawn at its child's size by default. With the setting to scale with perspective on, an upright marker SHALL be scaled by the frame's perspective at its coordinate, by 1 at the camera's center. A marker drawn on the ground plane SHALL be scaled by the frame's perspective whatever the setting.

#### Scenario: Constant size
- **WHEN** two upright markers with the default setting are near the horizon and near the bottom edge with pitch 60
- **THEN** both are drawn at their children's size

#### Scenario: Perspective scaling
- **WHEN** the same markers have the setting to scale with perspective on
- **THEN** the marker near the horizon is drawn smaller than the marker near the bottom edge

### Requirement: Marker order and copies of the world
Markers SHALL be drawn with markers farther from the camera behind nearer ones, and markers at the same distance in list order, later above. Each marker SHALL be drawn once, in the copy of the world nearest the camera's center.

#### Scenario: Far behind near
- **WHEN** two markers overlap on the screen with pitch 60, and the farther one is later in the list
- **THEN** the nearer marker is drawn above the farther one

#### Scenario: One copy
- **WHEN** the map is zoomed out so that two copies of the world are visible
- **THEN** each marker is drawn once, in the copy nearest the camera's center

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

### Requirement: Marker altitude
A marker SHALL have an altitude: a finite number of meters above the ground that the displayed frame draws at its coordinate, terrain included, with 0 as the default. A marker's point SHALL be the point at its altitude above its coordinate. A marker SHALL be placed at the position at which the displayed frame draws its point, which is the position that `MapigradeFrame.project` gives for the marker's coordinate and altitude. An upright marker SHALL place the point of its child that its alignment names at that position. A marker with the pitch alignment `map` SHALL lie in the horizontal plane through its point. A marker's scaling with perspective and its order by distance from the camera SHALL use its point instead of its coordinate on the ground. A marker with an altitude SHALL be placed at its point in the first Flutter frame that shows it, including a marker that the application adds or moves while the map renders no frame, and SHALL stay at its point in every displayed frame while the camera moves. A marker with the altitude 0 SHALL be placed as the requirement "Markers on the drawn ground" describes. A `MapigradeMarkers` with a marker whose altitude isn't finite SHALL throw an `ArgumentError` that names `altitude` and the marker's index when it is inserted into the tree or rebuilt with the marker, in every build.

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
- **WHEN** a debug or a release build places a `MapigradeMarkers` with a marker whose altitude is `double.nan` or `double.infinity`
- **THEN** the `MapigradeMarkers` throws an `ArgumentError` that names `altitude`, and Flutter reports it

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
