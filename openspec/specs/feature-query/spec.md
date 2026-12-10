# feature-query Specification

## Purpose

Lets an application find the features that the map renders at a screen position or in a screen rectangle, such as the POI, trail or road the user tapped, and set per-feature state that the style reads, for example to highlight the feature the user tapped.

## Requirements

### Requirement: Map controller
`mapigrade` SHALL provide `MapigradeController`, which controls everything about a map except its camera: in this version, the feature queries, the feature state, the properties of the loaded style through its `style`, as the `style-properties` capability describes, and the attribution of the loaded style through its `attribution`, as the `attribution` capability describes. An application creates it and gives it to `MapigradeLayer` or to `MapigradeMap` through its `controller` parameter. A `MapigradeMap` SHALL take it alongside a `MapigradeCameraController`, without either controller extending the other. A controller SHALL be attached to at most one map widget at a time: it is attached while a widget that was given it is in the tree, and detached when that widget is removed from the tree or rebuilt with another controller or none. Giving one controller to a second widget while it is attached SHALL make the second widget throw a `StateError` from its build in the frame after the one in which it was inserted into the tree or rebuilt with the controller, when the first widget is still in the tree at the end of that frame, in every build. A controller that the application moves from one widget to another in one rebuild SHALL NOT make either widget throw. A query, feature-state or style call on a controller that is detached, or whose widget has no map because the map is not created yet or couldn't be created, SHALL fail with a `StateError`; a query or a style call SHALL fail by completing its `Future` with the error, and a feature-state call SHALL throw it. The `attribution` of such a controller SHALL be an empty list. A controller that is detached SHALL be attachable to a widget again.

#### Scenario: Query through the controller
- **WHEN** an application gives a controller to a `MapigradeLayer` whose map has displayed a frame, and calls a query on the controller
- **THEN** the query completes with the features of that layer's map

#### Scenario: Controller not attached
- **WHEN** an application calls a query on a controller that it hasn't given to a widget in the tree
- **THEN** the returned `Future` completes with a `StateError`

#### Scenario: Layer removed
- **WHEN** the layer that a controller is attached to is removed from the tree, and the application then calls a feature-state method on the controller
- **THEN** the call throws a `StateError`

#### Scenario: Controller moved to a new layer
- **WHEN** the application removes a layer and places a new layer with the same controller
- **THEN** queries on the controller return the features of the new layer's map

#### Scenario: Query through the controller of a MapigradeMap
- **WHEN** an application gives a controller to a `MapigradeMap` whose map has displayed a frame, and calls a query on the controller
- **THEN** the query completes with the features of that map

#### Scenario: Controller moved in one rebuild
- **WHEN** the application rebuilds the tree so that a `MapigradeMap` with a new key replaces one with the same controller
- **THEN** neither widget throws, and queries on the controller return the features of the new widget's map

#### Scenario: Controller given to two widgets
- **WHEN** a release build places two `MapigradeMap` widgets with the same controller
- **THEN** the widget that received the controller second throws a `StateError`, and Flutter reports it

### Requirement: Query at a point
The controller SHALL provide a query at a point that returns the features that the displayed map frame draws within a radius of the point. The point SHALL be a logical position relative to the top-left corner of the widget that displays the map: for `MapigradeLayer` the `flutter_map` map widget, the coordinate space of `flutter_map`'s `TapPosition.relative`, and for `MapigradeMap` the `MapigradeMap` widget, the coordinate space of `MapigradeTap.position`. The radius SHALL be in logical pixels, SHALL default to 8, and SHALL NOT be negative; a negative radius SHALL complete the query's `Future` with an `ArgumentError`, and the call SHALL NOT throw. A feature SHALL be returned when its rendered shape intersects the square of side twice the radius, centered on the point and aligned with the screen axes.

#### Scenario: Tap on a road
- **WHEN** the camera is at rest and the application queries at the screen position of a road that the map draws, with the default radius
- **THEN** the result contains the road's feature

#### Scenario: Thin line within the radius
- **WHEN** the camera is at rest and the application queries at a point 6 logical pixels from a line that the style draws 1 logical pixel wide, with the default radius
- **THEN** the result contains the line's feature

#### Scenario: Line outside the radius
- **WHEN** the camera is at rest and the application queries at a point 6 logical pixels from a line that the style draws 1 logical pixel wide, with a radius of 2
- **THEN** the result doesn't contain the line's feature

#### Scenario: Query at a tap on a MapigradeMap
- **WHEN** the camera of a `MapigradeMap` is at rest with pitch 45, the user taps a road, and the application queries at the tap's position with the default radius
- **THEN** the result contains the road's feature

### Requirement: Query in a screen rectangle
The controller SHALL provide a query in a rectangle that returns the features that the displayed map frame draws in the rectangle. The rectangle SHALL be given in the coordinate space of the requirement "Query at a point", with its edges aligned with the screen axes. A rectangle that extends past the viewport SHALL be clipped to the viewport. A rectangle that lies entirely outside the viewport SHALL return no features.

#### Scenario: Whole viewport
- **WHEN** the camera is at rest and the application queries a rectangle that covers the viewport
- **THEN** the result contains a feature of each style layer that draws something in the viewport and that the query doesn't exclude

#### Scenario: Rectangle outside the viewport
- **WHEN** the application queries a rectangle that lies entirely outside the viewport
- **THEN** the result is empty

### Requirement: Queries aligned with the displayed map frame
The system SHALL run each query against the features at the positions where the displayed map frame draws them, including while the camera moves, the map renders ahead of the displayed frame, or camera prediction is on. The displayed map frame SHALL be the frame that the widget displayed in the last Flutter frame it built before the query was called. Before the map has displayed a frame, the system SHALL use the live `flutter_map` camera for `MapigradeLayer`, and the initial camera for `MapigradeMap`. For features that the style draws as lines, fills, circles or other non-symbol layers, the alignment SHALL be within 1 logical pixel. Symbol features (labels and icons) SHALL be matched where MapLibre placed them last, which can be behind the displayed frame while the camera moves.

#### Scenario: Query during a pan
- **WHEN** the `flutter_map` camera pans at 1,000 logical px/s, and in a Flutter frame the application queries with a radius of 2 at the screen position where the displayed map frame draws a line that the style draws 1 logical pixel wide
- **THEN** the result contains the line's feature

#### Scenario: Query beside a line during a pan
- **WHEN** the `flutter_map` camera pans at 1,000 logical px/s, and in a Flutter frame the application queries with a radius of 2 at a point 6 logical pixels from where the displayed map frame draws a line that the style draws 1 logical pixel wide
- **THEN** the result doesn't contain the line's feature

#### Scenario: Query with camera prediction
- **WHEN** the layer has camera prediction on with a lead of 1, the camera pans at 1,000 logical px/s, and the application queries with a radius of 2 at the screen position where the displayed map frame draws a line
- **THEN** the result contains the line's feature

#### Scenario: Rotated and zooming camera
- **WHEN** the `flutter_map` rotation is 30 degrees, the camera zooms in continuously, and the application queries with a radius of 2 at the screen position where the displayed map frame draws a line
- **THEN** the result contains the line's feature

#### Scenario: Antimeridian
- **WHEN** the camera pans across the antimeridian, and the application queries with a radius of 2 at the screen position where the displayed map frame draws a line
- **THEN** the result contains the line's feature

#### Scenario: Query during a pan of a MapigradeMap
- **WHEN** the user pans a `MapigradeMap` with pitch 45, and in a Flutter frame the application queries with a radius of 2 at the screen position where the displayed map frame draws a line that the style draws 1 logical pixel wide
- **THEN** the result contains the line's feature

### Requirement: Query options
Each query SHALL accept an optional list of style layer IDs and an optional filter. With a list, the query SHALL return only features drawn by those style layers; IDs that the style doesn't contain SHALL be ignored. The filter SHALL be a MapLibre style-spec filter expression given as a JSON value (lists, maps, strings, numbers, booleans and null), and the query SHALL return only features that match it. A filter that MapLibre rejects SHALL complete the query with a `MapigradeQueryException` whose message describes the cause. A filter that isn't a JSON value SHALL complete the query's `Future` with an `ArgumentError`, and the call SHALL NOT throw.

#### Scenario: Layer IDs
- **WHEN** the application queries a rectangle that covers roads and POIs, with the style layer IDs of the POI layers only
- **THEN** the result contains POI features and no road features

#### Scenario: Filter
- **WHEN** the application queries with the filter `["==", ["get", "class"], "primary"]`
- **THEN** each returned feature has the property `class` with the value `primary`

#### Scenario: Invalid filter
- **WHEN** the application queries with the filter `["no-such-operator"]`
- **THEN** the query completes with a `MapigradeQueryException`

### Requirement: Query results
A query SHALL complete with a list of `QueriedFeature`, with the features of the topmost style layer first and those of the bottom style layer last, also when the query gives `layerIds` in another order. Among the features of one style layer, the order SHALL be as MapLibre returns them. The features of `fill-extrusion` layers SHALL be an exception: among themselves they SHALL be ordered by their distance from the camera, nearest first, and a feature of a `fill-extrusion` layer SHALL come after the features of every style layer above its own layer. Each `QueriedFeature` SHALL provide:

- `id`: the feature's ID as an `int`, a `double` or a `String`, or null when the feature has none;
- `properties`: the feature's properties, with values as `jsonDecode` returns them;
- `geometry`: the feature's geometry as a decoded GeoJSON geometry object;
- `sourceId`: the ID of the style source that contains the feature;
- `sourceLayerId`: the source layer that contains the feature, or null for a source without layers, such as a GeoJSON source;
- `state`: the feature's feature state, empty when none is set, for features of every layer type, including symbol layers (labels and icons).

A query SHALL complete with an empty list when the map renders no feature at the position, including before the map has rendered a frame. Queries on one controller SHALL complete in the order the application called them. A query SHALL NOT block the Flutter UI thread while the map thread runs it, and decoding a large result SHALL NOT block the Flutter UI thread for longer than decoding a small one.

#### Scenario: Feature of a vector source
- **WHEN** the application queries at a POI of a vector tile source
- **THEN** the result's feature has the POI's properties, a GeoJSON `Point` geometry, the source's ID as `sourceId`, and the tile's layer name as `sourceLayerId`

#### Scenario: Feature of a GeoJSON source
- **WHEN** the application queries at a line of a GeoJSON source
- **THEN** the result's feature has the line's properties and ID, a GeoJSON `LineString` or `MultiLineString` geometry, and a null `sourceLayerId`

#### Scenario: Nothing rendered there
- **WHEN** the application queries at a position where the map draws only the background
- **THEN** the result is empty, unless the query includes a style layer that draws there

#### Scenario: Order of completion
- **WHEN** the application calls a rectangle query that covers the viewport and then a point query, without waiting
- **THEN** the rectangle query completes first

#### Scenario: Several layers at one point
- **WHEN** the style has ten fill layers that each draw one polygon over the same point, with layer IDs whose alphabetical order differs from their style order, and the application queries at that point without `layerIds`
- **THEN** the result has one feature of each layer, ordered from the topmost layer to the bottom one

#### Scenario: Layer IDs in another order
- **WHEN** the application queries at the point of the previous scenario with the ten layer IDs in an order that is neither the style order nor its reverse
- **THEN** the result is ordered from the topmost layer to the bottom one

#### Scenario: Overlapping extrusions
- **WHEN** the style draws, at the same point, a `fill-extrusion` layer with a low extrusion above a `fill-extrusion` layer with a tall extrusion, and the application queries at that point
- **THEN** the feature of the tall extrusion, which is nearer the camera, comes before the feature of the low extrusion

#### Scenario: State of a label
- **WHEN** the application sets `{"selected": true}` on a feature that a symbol layer draws as a label, and then queries at the label with that layer's ID
- **THEN** the returned feature's `state` contains `selected` with the value `true`

### Requirement: Feature state
The controller SHALL provide a method that sets feature state on one feature, and a method that removes feature state. The feature SHALL be selected by its source ID, its source-layer ID for a source with layers, and its ID. Setting state SHALL merge the given keys into the feature's state. The application SHALL be able to remove one key of a feature, all state of a feature, or all state of a source or source layer. An ID SHALL be an `int`, a `double` with an integral value, or a `String`, and an integral value SHALL select the same feature whether it is given as an `int` or a `double`. A null ID, a `double` ID that isn't integral, an empty source ID, or a state that isn't a JSON object SHALL throw an `ArgumentError`, and the message for a null ID SHALL state that the source's `promoteId` can give features IDs. State SHALL be a JSON object: a map with string keys and JSON values. The methods SHALL return without waiting for the map. A later displayed map frame SHALL show the effect of the change on the style's `feature-state` expressions, and a later query SHALL return the changed state. Calls SHALL take effect in the order the application made them, also when several calls reach the map before the same render. Feature state SHALL belong to the layer's map, not to its style: when the application gives the layer a different style, the state SHALL be kept, and SHALL apply to the features of the new style that have the same source ID, source-layer ID and ID. The same SHALL hold for the sources of style overlays: the map SHALL apply the state to a style overlay's source when it adds the source after a style load, and when it replaces the source because its options changed. The documentation of the feature-state methods SHALL state this.

#### Scenario: Highlight a tapped feature
- **WHEN** the style draws a road layer with a color that depends on `["feature-state", "selected"]`, the application queries at a road, and sets `{"selected": true}` on the returned feature with its `sourceId`, `sourceLayerId` and `id`
- **THEN** a later displayed map frame draws that road in the selected color, and other roads in the default color

#### Scenario: Remove the highlight
- **WHEN** the application removes the key `selected` from the feature of the previous scenario
- **THEN** a later displayed map frame draws the road in the default color

#### Scenario: Query returns state
- **WHEN** the application has set `{"selected": true}` on a feature, and then queries at that feature
- **THEN** the returned feature's `state` contains `selected` with the value `true`

#### Scenario: Integral ID as a double
- **WHEN** a query returns a feature whose `id` is `42`, and the application sets state with the ID `42.0`
- **THEN** the state applies to that feature

#### Scenario: Feature without an ID
- **WHEN** the application sets state with a null ID
- **THEN** the call throws an `ArgumentError` whose message mentions `promoteId`

#### Scenario: State kept when switching from a dark to a light style
- **WHEN** the application has set `{"selected": true}` on a road in a dark style, and then, as it does when the platform switches from dark to light mode, gives the layer a light variant of the style with the same sources and a road layer whose color depends on `["feature-state", "selected"]`
- **THEN** after the new style has loaded, a displayed map frame draws that road in the selected color, and a query at the road returns `selected` with the value `true` in its `state`

#### Scenario: Remove all state of a source layer
- **WHEN** the application has set state on several features of a source layer, and removes state with only the source ID and the source-layer ID
- **THEN** a later query returns those features with empty `state`

#### Scenario: Move a selection before one render
- **WHEN** feature A of a source has `{"selected": true}`, and the application, without waiting between the calls, removes the key `selected` from A and sets `{"selected": true}` on feature B of the same source and source layer
- **THEN** a later displayed map frame draws B in the selected color and A in the default color

#### Scenario: Removal and then a change of one feature before one render
- **WHEN** feature A has `{"other": 1}` and is drawn in the default color, and the application, without waiting between the calls, removes all state of A and sets `{"selected": true}` on A
- **THEN** a later displayed map frame draws A in the selected color, and a later query returns A's `state` as `{"selected": true}`

#### Scenario: Two key removals in one source layer before one render
- **WHEN** features A and B of one source and source layer have `{"selected": true}`, and the application, without waiting between the calls, removes the key `selected` from A and from B
- **THEN** a later displayed map frame draws A and B in the default color

#### Scenario: Removal of a source's state and then a change before one render
- **WHEN** features A and B of one source have `{"selected": true}`, and the application, without waiting between the calls, removes all state of the source and sets `{"selected": true}` on B
- **THEN** a later displayed map frame draws B in the selected color and A in the default color

#### Scenario: State on a style overlay's source kept across a style switch
- **WHEN** a style overlay has a GeoJSON source `points` with `promoteId` and a `circle` layer whose color depends on `["feature-state", "selected"]`, the application has set `{"selected": true}` on one point, and the application gives the map widget a different style
- **THEN** after the new style has loaded and the map has added the style overlay, a displayed map frame draws that point in the selected color

#### Scenario: State on a replaced overlay source
- **WHEN** the application has set `{"selected": true}` on a point of a style overlay's GeoJSON source, and rebuilds the style overlay with different `options` for that source
- **THEN** after the map has replaced the source, a displayed map frame draws that point in the selected color

### Requirement: Queries and feature state on web
On web, `MapigradeController` SHALL meet the requirements "Query at a point", "Query in a screen rectangle", "Queries aligned with the displayed map frame", "Query options", "Query results" and "Feature state" as on the other platforms, for a `MapigradeMap`.

#### Scenario: Tap query on web
- **WHEN** in Chrome the user taps a POI of the style, and the application queries the features at the tap's position
- **THEN** the result contains the POI's feature with its source and source layer

#### Scenario: Feature state kept across a style load on web
- **WHEN** in Chrome the application sets a feature state and the style is loaded again
- **THEN** a query of the feature reports the state, and the style draws the feature with it
