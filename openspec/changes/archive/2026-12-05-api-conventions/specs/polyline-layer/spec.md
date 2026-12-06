## MODIFIED Requirements

### Requirement: Polyline layer in the children of the map layer
The package SHALL provide `MapigradePolylineLayer`, a widget that takes a list of `MapigradePolyline` values and a placement. An application SHALL place it among the `children` of a `MapigradeLayer` or of a `MapigradeMap`, at any depth below a child. The polyline layer SHALL give its polylines to that widget's map, and the map SHALL draw them in the map frames it renders, so that the polylines are drawn exactly where the displayed map frame draws their coordinates, including while the camera moves. The polyline layer SHALL draw nothing in Flutter. A polyline layer that isn't below a `MapigradeLayer` or a `MapigradeMap` SHALL throw a `StateError` when it is inserted into the tree, in every build, which Flutter reports at the polyline layer. When that widget has no map, because the map isn't created yet or couldn't be created, the polyline layer SHALL NOT throw; when the map is created, it SHALL draw the polylines that the polyline layer has then.

#### Scenario: Route drawn by the map
- **WHEN** an application places a polyline layer with one polyline in the children of a `MapigradeLayer`, and the camera is at rest
- **THEN** the displayed map frame draws the polyline at the screen positions of its points, within 1 logical pixel

#### Scenario: Pan with polylines
- **WHEN** the `flutter_map` camera pans at 1,000 logical px/s
- **THEN** in each displayed map frame the polyline is drawn at the screen positions of its points in that frame, within 1 logical pixel

#### Scenario: Polyline layer inside another widget
- **WHEN** an application places a polyline layer inside a `ValueListenableBuilder` that is a child of a `MapigradeLayer`
- **THEN** the map draws the polylines of the polyline layer

#### Scenario: Polyline layer outside a map layer
- **WHEN** an application places a polyline layer directly among the children of a `flutter_map` map, in a debug or a release build
- **THEN** the polyline layer throws a `StateError` that states that the polyline layer must be below a map widget, and Flutter reports it

#### Scenario: Polylines given before the map exists
- **WHEN** an application places a `MapigradeLayer` with a polyline layer in its children, and the map is created after the polyline layer was built
- **THEN** the map draws the polylines when the style has loaded

#### Scenario: Route in a MapigradeMap
- **WHEN** an application places a polyline layer with one polyline in the children of a `MapigradeMap` with pitch 45, and the camera is at rest
- **THEN** the displayed map frame draws the polyline at the screen positions of its points, within 1 logical pixel

### Requirement: Polyline model
The package SHALL provide `MapigradePolyline`, an immutable value with these properties and defaults: `points`, a list of `LatLng`, required; `color`, default `0xFF00FF00`; `strokeWidth`, default 1.0; `useStrokeWidthInMeter`, default false; `borderStrokeWidth`, default 0.0; `borderColor`, default `0xFFFFFF00`; `strokeCap`, default `StrokeCap.round`; `strokeJoin`, default `StrokeJoin.round`; `dashes`, a list of numbers or null, default null; `gradientColors`, a list of `Color` or null, default null; and `gradientStops`, a list of numbers or null, default null. The names, types and defaults of the properties that `flutter_map`'s `Polyline` also has SHALL equal those of `Polyline`. Two `MapigradePolyline` values with equal properties SHALL be equal. In every build the constructor SHALL throw an `ArgumentError` that names the argument for a negative `strokeWidth` or `borderStrokeWidth`, for `dashes` with an odd number of entries, a negative entry or only zeros, for `gradientStops` that is given without `gradientColors`, whose length differs from that of `gradientColors`, or whose entries aren't in non-decreasing order from 0 to 1, and for `gradientColors` given together with `dashes`, because MapLibre can't draw a gradient on a dashed line.

#### Scenario: Defaults
- **WHEN** an application creates a `MapigradePolyline` with only `points`
- **THEN** its other properties have the defaults that `flutter_map`'s `Polyline` has for the same names, and `dashes`, `gradientColors` and `gradientStops` are null

#### Scenario: Equal polylines
- **WHEN** an application creates two `MapigradePolyline` values from equal lists of points and equal properties
- **THEN** the two values are equal and have the same hash code

#### Scenario: Invalid dashes
- **WHEN** an application creates a `MapigradePolyline` with `dashes` of three entries, in a debug or a release build
- **THEN** the constructor throws an `ArgumentError` that names `dashes`
