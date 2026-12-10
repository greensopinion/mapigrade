# style-properties Specification

## Purpose

Lets an application change and read root, layer and global-state properties of the style that a map has loaded, without reloading the style, through the map's `MapigradeController`.

## Requirements

### Requirement: Style access
`MapigradeController` SHALL have a `style` getter that returns a `MapigradeStyle`. A `MapigradeStyle` SHALL act on the style that the controller's attached map has loaded when each call runs. `MapigradeStyle` SHALL have no public constructor. Every method of `MapigradeStyle` SHALL return a `Future`. A call on a controller that is detached, or whose widget has no map, SHALL complete its `Future` with a `StateError`, as the `feature-query` requirement "Map controller" describes. When the map is disposed before a call's result arrives, the call SHALL complete its `Future` with a `StateError`. The calls of one map SHALL take effect in the order in which the application made them.

#### Scenario: Same controller on a MapigradeLayer
- **WHEN** an application gives a controller to a `MapigradeLayer` whose style has loaded, and sets a layer property through `controller.style`
- **THEN** the change applies to that layer's map

#### Scenario: Detached controller
- **WHEN** an application calls `controller.style.setRootProperty` on a controller that it hasn't given to a widget in the tree
- **THEN** the returned `Future` completes with a `StateError`

#### Scenario: Map disposed during a call
- **WHEN** the widget is removed from the tree before the result of a style call arrives
- **THEN** the call's `Future` completes with a `StateError`

#### Scenario: Calls in order
- **WHEN** the application sets the terrain exaggeration to 2 and then to 3 without awaiting the first call
- **THEN** after both `Future`s complete, reading `terrain` returns an exaggeration of 3

### Requirement: Root properties
`MapigradeStyle` SHALL provide `setRootProperty(name, value)`, which sets a [root property](https://maplibre.org/maplibre-style-spec/root/) of the loaded style without reloading it, and `rootProperty(name)`, which reads one. `value` SHALL be a JSON value: null, a `bool`, a `num`, a `String`, a `List` of JSON values or a `Map` with `String` keys and JSON values. The properties that change SHALL be `light`, `sky`, `terrain`, `projection`, `transition` and `state`, and extension members named `<namespace>:<name>`. A null `value` SHALL reset the property to its default, as if the style didn't set it. Setting `state` SHALL set every global-state property to its new default. Setting a root property that only takes effect as a style loads, such as `center`, `zoom`, `sprite`, `glyphs` or `metadata`, SHALL fail with `unsupported`. Setting `sources`, `layers`, or a name that isn't a root property, or a value that MapLibre rejects for the property, SHALL fail with `invalidValue`. `rootProperty` SHALL complete with the property's value as decoded JSON, which can differ in form from the value that was set, and with null when neither the style nor MapLibre sets the property.

#### Scenario: Change terrain exaggeration without a reload
- **WHEN** the loaded style draws terrain from a `raster-dem` source `dem`, and the application sets `terrain` to `{"source": "dem", "exaggeration": 2}`
- **THEN** the `Future` completes without an error, `onStyleLoaded` isn't called again, and `rootProperty('terrain')` completes with a map whose `exaggeration` is 2

#### Scenario: Turn terrain off
- **WHEN** the loaded style draws terrain, and the application sets `terrain` to null
- **THEN** `rootProperty('terrain')` completes with null

#### Scenario: Value read back in another form
- **WHEN** the application sets `sky` to `{"sky-color": "#ff0000"}` and reads `sky`
- **THEN** the value's `sky-color` is a color that MapLibre encodes, such as `"rgba(255,0,0,1)"`, not the string `"#ff0000"`

#### Scenario: Property that only a style load sets
- **WHEN** the application sets `sprite`
- **THEN** the `Future` completes with a `MapigradeStyleException` whose failure is `unsupported`

#### Scenario: Invalid value
- **WHEN** the application sets `terrain` to the string `"dem"`
- **THEN** the `Future` completes with a `MapigradeStyleException` whose failure is `invalidValue`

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

### Requirement: Global-state properties
`MapigradeStyle` SHALL provide `setGlobalStateProperty(name, value)`, which sets a value that the style's `["global-state", name]` expressions read, and `globalState()`, which completes with every global-state property of the loaded style as a map from names to decoded JSON values. `value` SHALL be a JSON value as the requirement "Root properties" defines it, and a null `value` SHALL set the property to null.

#### Scenario: Switch a theme
- **WHEN** the style draws a layer whose color is `["case", ["==", ["global-state", "theme"], "dark"], "#000000", "#ffffff"]`, and the application sets the global-state property `theme` to `"dark"`
- **THEN** a later displayed map frame draws the layer in black, and `globalState()` completes with a map whose `theme` is `"dark"`

#### Scenario: Default from the style
- **WHEN** the style's root `state` gives `theme` the default `"light"`, and the application hasn't set `theme`
- **THEN** `globalState()` completes with a map whose `theme` is `"light"`

### Requirement: Lifetime of style changes
A property that the application sets through `MapigradeStyle` SHALL belong to the style that was loaded when the call ran. When the map loads a style, the new style SHALL have only the properties that its style document sets, and SHALL NOT have properties that the application set on an earlier style. Mapigrade SHALL NOT store these properties or set them again after a style load. A call that runs while the map has no loaded style, before the first style has loaded or while a new style loads, SHALL fail with `styleNotLoaded`. The documentation of `MapigradeStyle` SHALL state this lifetime, SHALL tell the application to set its properties again from `onStyleLoaded`, and SHALL contrast it with feature state and overlays, which the map keeps across style loads.

#### Scenario: Properties discarded by a style change
- **WHEN** the application has hidden the layer `water`, and then rebuilds the widget with a different style URL whose style also has a visible layer `water`
- **THEN** after `onStyleLoaded` is called, a displayed map frame draws the water, and `layerProperty('water', 'visibility')` doesn't complete with `"none"`

#### Scenario: Set again from onStyleLoaded
- **WHEN** the application sets a property in `onStyleLoaded` each time it is called, and changes the style
- **THEN** after the new style has loaded, a displayed map frame shows the property's effect

#### Scenario: Call before the style has loaded
- **WHEN** the application sets a root property after the map is created and before `onStyleLoaded` is first called
- **THEN** the `Future` completes with a `MapigradeStyleException` whose failure is `styleNotLoaded`

### Requirement: Style failures
`mapigrade` SHALL provide `MapigradeStyleException`, a subclass of `MapigradeException` with which a `MapigradeStyle` call completes its `Future` when the map rejects the call, and `MapigradeStyleFailure`, an enum with the values `styleNotLoaded`, `invalidValue`, `unsupported` and `notFound`. The exception SHALL have a `failure` with one of these values and a `message` that MapLibre's diagnostic describes. These failures SHALL complete only the call's `Future`, and SHALL NOT be passed to the widget's `onError`. A `name` or `layerId` that is empty, or a `value` that isn't a JSON value, SHALL complete the call's `Future` with an `ArgumentError`, without a call to the map, and the call SHALL NOT throw.

#### Scenario: Failure kind
- **WHEN** a call fails because the style has no layer with the given ID
- **THEN** the `Future` completes with a `MapigradeStyleException` whose `failure` is `notFound` and whose `message` names the layer ID, and `onError` isn't called

#### Scenario: Ignore a load in progress
- **WHEN** the application catches `MapigradeStyleException` and rethrows every failure other than `styleNotLoaded`, and calls a setter while a new style loads
- **THEN** the call raises no error

#### Scenario: Value that isn't JSON
- **WHEN** the application sets a root property to a `DateTime`
- **THEN** the call's `Future` completes with an `ArgumentError`, and the call doesn't throw

### Requirement: Style access on web
On web, `MapigradeController` SHALL meet the requirements "Style access", "Root properties", "Layer properties", "Global-state properties", "Lifetime of style changes" and "Style failures" as on the other platforms, for a `MapigradeMap`.

#### Scenario: Layer property on web
- **WHEN** in Chrome the application sets the `visibility` of a style layer to `none` and reads it back
- **THEN** the map no longer draws the layer, and the value read back is `none`

#### Scenario: Rejected property on web
- **WHEN** in Chrome the application sets a property that the layer doesn't have
- **THEN** the call fails with the same exception type as on the other platforms
