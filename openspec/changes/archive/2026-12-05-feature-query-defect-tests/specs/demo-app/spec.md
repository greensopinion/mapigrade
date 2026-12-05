## MODIFIED Requirements

### Requirement: Inspect features
The inspect screen SHALL display the map with `MapigradeLayer` as the base layer of a `flutter_map` map, with the `flutter_map` gestures for panning, zooming and rotating enabled. A tap on the map SHALL query the features that the style's own layers draw at the tap, with `MapigradeController`'s query at a point and its default radius, and SHALL select a feature of the topmost style layer that draws a feature at the tap; the highlight layers of the requirement "Inspect highlight" SHALL NOT be queried. Among the features of that layer, the demo SHALL select the first that the query returns. The demo SHALL query each of the style's own layers separately, because query results don't name the style layer that drew a feature, and the panel states it. The screen SHALL show a panel that states the ID of the style layer that draws the selected feature, and the feature's source ID, source-layer ID, ID, geometry type, number of parts for a multi geometry, its feature state, and properties, with the properties as key and value rows sorted by key. After it sets the feature state of a newly selected feature, the demo SHALL query the selected feature's style layer again at the tap and show the feature state that this query returns, so that the panel shows `selected: true` without a second tap, for features of every layer type, including symbol layers. Below the selected feature, the panel SHALL list the other features at the tap, topmost style layer first, each with its style layer ID, source-layer ID and ID. Choosing an entry of the list SHALL select that feature as a tap selects one, and the list SHALL then contain the other features of the same tap, including the feature that was selected before. The demo SHALL deselect the feature that was selected before by removing its feature state key `selected`. When the newly selected feature has an ID, the demo SHALL then set the feature state `selected: true` on it. When it has no ID, the panel SHALL state that the feature has no ID and so can't be highlighted. A tap where the query returns no feature SHALL deselect the feature that was selected before and clear the panel. A query that fails SHALL show the failure's message and keep the selection. The screen SHALL state that a tap selects the topmost feature.

#### Scenario: Tap a road
- **WHEN** the developer taps a road in Liberty
- **THEN** the road is highlighted, and the panel states the ID of the style layer that draws the road, source `openmaptiles`, source layer `transportation`, the road's ID, and its properties, such as `class`, sorted by key

#### Scenario: Building in a park
- **WHEN** the developer taps a building in Liberty that lies inside a park
- **THEN** the building is selected and highlighted, not the park, because Liberty draws buildings above parks

#### Scenario: Merged buildings
- **WHEN** the developer taps a building in Liberty that the tiles merge with other buildings of the same height into one multi-polygon feature
- **THEN** the panel states geometry type MultiPolygon and the number of polygons, and every polygon of that feature is highlighted

#### Scenario: Choose another feature at the tap
- **WHEN** a building inside a park is selected and the developer chooses the park in the list of the other features at the tap
- **THEN** the park is highlighted and the building isn't, the panel states the park, and the list contains the building

#### Scenario: Feature state read back
- **WHEN** the developer taps a building in Liberty
- **THEN** the building is highlighted and the panel states the feature state `selected: true`, without a second tap

#### Scenario: Feature state of a label
- **WHEN** the developer taps a POI label in Liberty
- **THEN** a circle is highlighted at the label's point, and the panel states the feature state `selected: true`

#### Scenario: Select features of one source layer in turn
- **WHEN** a building is selected and the developer chooses another building of the same tap in the list, and then the first building again
- **THEN** after each choice exactly the chosen building is highlighted

#### Scenario: Tap another feature
- **WHEN** a road is selected and the developer taps a building
- **THEN** the building is highlighted, the road isn't, and the panel states the building's style layer, source, source layer, ID and properties

#### Scenario: Tap where no feature is drawn
- **WHEN** a feature is selected and the developer taps where the query returns no feature
- **THEN** no feature is highlighted and the panel shows no feature

#### Scenario: Feature without an ID
- **WHEN** the topmost feature at the tap has no ID
- **THEN** the panel states its style layer, source, source layer and properties, and that it has no ID and so can't be highlighted, and no feature is highlighted
