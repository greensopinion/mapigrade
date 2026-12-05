## MODIFIED Requirements

### Requirement: Layer properties
`MapigradeStyle` SHALL provide `setLayerProperty(layerId, name, value)`, which sets a property of a style layer without reloading the style, and `layerProperty(layerId, name)`, which reads one. `name` SHALL be one of the layer's layout or paint properties, `filter`, `minzoom`, `maxzoom`, `source` or `source-layer`, or an extension member named `<namespace>:<name>`. `value` SHALL be a JSON value as the requirement "Root properties" defines it. A null `value` SHALL reset the property to the default of the style specification, not to the value that the style document sets, except for `source` and `source-layer`. A `layerId` that the loaded style has no layer for SHALL fail with `notFound`. A name that isn't a property of the layer, or a value that MapLibre rejects, SHALL fail with `invalidValue`. `layerProperty` SHALL complete with the value as decoded JSON, which can differ in form from the value that was set, and with null when the layer doesn't set the property. The style layers that overlays add, those of polyline layers and those of style overlays, SHALL NOT be changed through `MapigradeStyle`: `setLayerProperty` with the ID of such a layer SHALL complete its `Future` with an `ArgumentError` whose message states that the layer belongs to an overlay, which the application changes by rebuilding it. `layerProperty` SHALL read the layers of style overlays as it reads style layers.

#### Scenario: Hide a layer
- **WHEN** the style draws a fill layer `water` in blue, and the application sets its `visibility` to `"none"`
- **THEN** after the `Future` completes, a later displayed map frame draws no blue where the water was, and `layerProperty('water', 'visibility')` completes with `"none"`

#### Scenario: Change a paint property
- **WHEN** the application sets the `fill-color` of `water` to `"#00ff00"`
- **THEN** a later displayed map frame draws the water in green

#### Scenario: Set a filter
- **WHEN** the application sets the `filter` of a line layer `roads` to `["==", ["get", "class"], "primary"]`
- **THEN** a later displayed map frame draws only the primary roads of that layer

#### Scenario: Reset a property
- **WHEN** the application has set the `fill-color` of `water` to green, and sets it to null
- **THEN** a later displayed map frame draws the water in the default color of the style specification, black, not in the color that the style sets

#### Scenario: Unknown layer
- **WHEN** the application sets a property of a layer ID that the loaded style doesn't have
- **THEN** the `Future` completes with a `MapigradeStyleException` whose failure is `notFound`

#### Scenario: Overlay layer
- **WHEN** the application calls `setLayerProperty` with the ID of a layer of a style overlay, or of a layer that a polyline layer added
- **THEN** the call's `Future` completes with an `ArgumentError`, the call doesn't throw, and the layer is unchanged

#### Scenario: Read a property of a style overlay's layer
- **WHEN** a style overlay has a `line` layer `route-line` with a `line-width` of 4, and the application calls `layerProperty('route-line', 'line-width')`
- **THEN** the `Future` completes with 4
