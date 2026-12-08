## MODIFIED Requirements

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
