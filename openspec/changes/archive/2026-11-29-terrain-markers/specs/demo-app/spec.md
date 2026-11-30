## MODIFIED Requirements

### Requirement: Gallery
The demo SHALL open at a gallery that lists its showcases in this order: "Flyover", "Inspect features", "Polylines", "Pitch and markers" and "Terrain". Each entry SHALL show the showcase's title and a sentence that states what the developer can try on its screen. Choosing an entry SHALL open the showcase's screen. Each showcase screen SHALL have its own map, which the screen creates when it opens and disposes when it closes. Each showcase screen SHALL have a control that goes back to the gallery, and the platform's back navigation SHALL also go back to the gallery. The gallery SHALL list only showcases of features that a user of an application sees or does; it SHALL NOT list settings such as HTTP headers, the layer's alignment or the tile cache size.

#### Scenario: Launch
- **WHEN** the demo starts without the recording mode
- **THEN** it shows the gallery with "Flyover", then "Inspect features", then "Polylines", then "Pitch and markers", then "Terrain", each with a sentence that states what to try, and no map

#### Scenario: Open and close a showcase
- **WHEN** the developer chooses "Inspect features", and then uses the screen's control to go back
- **THEN** the inspect screen shows its map, and after going back the gallery is shown and the inspect screen's map is disposed

#### Scenario: Platform back navigation
- **WHEN** the developer uses the Android back gesture on the flyover screen
- **THEN** the demo shows the gallery

### Requirement: Attribution
Each showcase screen SHALL show on the map the attribution that the chosen style requires, and an OpenStreetMap attribution with a link to its copyright page. For the OpenFreeMap styles the attribution SHALL name OpenFreeMap, OpenMapTiles and OpenStreetMap. A screen that draws Mapterhorn's terrain SHALL also show Mapterhorn's attribution with a link to its attribution page.

#### Scenario: OpenFreeMap style
- **WHEN** the style is Liberty on either showcase screen
- **THEN** the map shows an attribution that names OpenFreeMap, OpenMapTiles and OpenStreetMap, and opening the OpenStreetMap entry leads to its copyright page

#### Scenario: Terrain attribution
- **WHEN** the developer opens the "Terrain" screen
- **THEN** the map shows the OpenFreeMap attribution and Mapterhorn's attribution, and opening the Mapterhorn entry leads to its attribution page

## ADDED Requirements

### Requirement: Terrain
The "Terrain" screen SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on, showing OpenFreeMap Liberty with Mapterhorn's terrain (a `raster-dem` source and the style's `terrain` property) and a hillshade of it. When the screen opens, the camera SHALL be over downtown Vancouver, BC, looking north across Burrard Inlet to the North Shore mountains, at a pitch at which the mountains rise against the sky. The screen SHALL draw upright pins with `MapigradeMarkers` at the summits of North Shore mountains, such as Grouse Mountain, Mount Seymour and Cypress Mountain, each labelled with the mountain's name. A tap on the map SHALL show the tap's coordinate.

#### Scenario: Open the screen
- **WHEN** the developer chooses "Terrain" in the gallery
- **THEN** the map shows downtown Vancouver in front and the North Shore mountains rising close behind Burrard Inlet, with pins on the named summits in view, and panning brings the pins on the other named summits into view

#### Scenario: Pins stay on the summits
- **WHEN** the developer pans, tilts and turns the map
- **THEN** each pin stays on its summit as the drawn terrain moves

#### Scenario: Tap a mountainside
- **WHEN** the developer taps a mountainside
- **THEN** the screen shows the coordinate on the mountainside at the tap
