## MODIFIED Requirements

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
