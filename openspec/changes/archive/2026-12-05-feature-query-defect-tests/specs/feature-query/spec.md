## MODIFIED Requirements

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
The controller SHALL provide a method that sets feature state on one feature, and a method that removes feature state. The feature SHALL be selected by its source ID, its source-layer ID for a source with layers, and its ID. Setting state SHALL merge the given keys into the feature's state. The application SHALL be able to remove one key of a feature, all state of a feature, or all state of a source or source layer. An ID SHALL be an `int`, a `double` with an integral value, or a `String`, and an integral value SHALL select the same feature whether it is given as an `int` or a `double`. A null ID, a `double` ID that isn't integral, an empty source ID, or a state that isn't a JSON object SHALL throw an `ArgumentError`, and the message for a null ID SHALL state that the source's `promoteId` can give features IDs. State SHALL be a JSON object: a map with string keys and JSON values. The methods SHALL return without waiting for the map. A later displayed map frame SHALL show the effect of the change on the style's `feature-state` expressions, and a later query SHALL return the changed state. Calls SHALL take effect in the order the application made them, also when several calls reach the map before the same render. Feature state SHALL belong to the layer's map, not to its style: when the application gives the layer a different style, the state SHALL be kept, and SHALL apply to the features of the new style that have the same source ID, source-layer ID and ID. The documentation of the feature-state methods SHALL state this.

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
