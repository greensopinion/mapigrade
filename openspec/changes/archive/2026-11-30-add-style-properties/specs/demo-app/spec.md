## MODIFIED Requirements

### Requirement: Terrain
The "Terrain" screen SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on, showing OpenFreeMap Liberty with Mapterhorn's terrain (a `raster-dem` source and the style's `terrain` property) and a hillshade of it. When the screen opens, the camera SHALL be over downtown Vancouver, BC, looking north across Burrard Inlet to the North Shore mountains, at a pitch at which the mountains rise against the sky. The screen SHALL draw upright pins with `MapigradeMarkers` at the summits of North Shore mountains, such as Grouse Mountain, Mount Seymour and Cypress Mountain, each labelled with the mountain's name. A tap on the map SHALL show the tap's coordinate. The screen's panel SHALL have a slider for the terrain exaggeration, from 0 to 3, and a switch for the hillshade. Both SHALL change the loaded style through `MapigradeController.style`, without reloading the style, and the screen SHALL set both again from `onStyleLoaded`.

#### Scenario: Open the screen
- **WHEN** the developer chooses "Terrain" in the gallery
- **THEN** the map shows downtown Vancouver in front and the North Shore mountains rising close behind Burrard Inlet, with pins on the named summits in view, and panning brings the pins on the other named summits into view

#### Scenario: Pins stay on the summits
- **WHEN** the developer pans, tilts and turns the map
- **THEN** each pin stays on its summit as the drawn terrain moves

#### Scenario: Tap a mountainside
- **WHEN** the developer taps a mountainside
- **THEN** the screen shows the coordinate on the mountainside at the tap

#### Scenario: Change the exaggeration
- **WHEN** the developer moves the exaggeration slider from 1.3 to 3
- **THEN** the mountains rise higher while the map keeps its camera and markers, and the style doesn't reload

#### Scenario: Hide the hillshade
- **WHEN** the developer turns the hillshade switch off
- **THEN** the map draws the terrain without the hillshade's shading
