## ADDED Requirements

### Requirement: Screenshot mode
The demo SHALL have a screenshot mode on macOS, which the environment variable `MAPIGRADE_DEMO_SCREENSHOT=<scene>` turns on when the demo starts. Without the variable, the demo SHALL behave as the other requirements state. On iOS and Android the demo SHALL ignore the variable. When the variable names no scene, or is set together with `MAPIGRADE_DEMO_RECORDING_SECONDS`, the demo SHALL write the reason and the scene names to standard error and exit with a non-zero status.

The scenes SHALL be:

- `pitch-and-markers`: the map of the Pitch and markers showcase in the VersaTiles Colorful style, with its wind arrows and with its pins scaled with perspective, at a camera chosen for the scene's portrait size;
- `terrain`: the map of the Terrain showcase at its initial camera, with terrain, hillshade and its summit pins;
- `polylines`: a `MapigradeMap` of downtown New York at a pitch, with the routes of the Polylines showcase drawn below the 3D buildings and the labels;
- `flyover`: the map of the flyover with the route, the pins and the bubble of stage 9, at a camera chosen for the scene's portrait size;
- `layer-polylines`: the map of the Polylines showcase with its routes drawn in the map;
- `inspect`: the map of the Inspect features showcase with one feature highlighted and its properties shown, without the list of the other features at the position.

In the screenshot mode the demo SHALL:

- show the scene at launch, without the gallery, without an app bar, and without the controls of the showcase, except the feature's properties in the `inspect` scene;
- show the entries of the attribution that the scene's showcase shows, without a control that opens them;
- lay the scene out at 390 × 844 logical pixels with a device pixel ratio of 2, whatever the size of the window and the pixel ratio of the display;
- when the style has loaded and the map is at rest, meaning that it renders no frame for 1 s, capture the scene with `RepaintBoundary.toImage` at a pixel ratio of 2, write the image as a PNG of 780 × 1688 pixels to a file in the system's temporary directory, write the line `screenshot <path>` to standard output, and exit with status 0.

The demo SHALL exit with a non-zero status and write the reason to standard error when the map isn't at rest within 30 s, or when the map reports a failure.

#### Scenario: A scene is captured
- **WHEN** the demo starts on macOS with `MAPIGRADE_DEMO_SCREENSHOT=terrain`, on a display with a device pixel ratio of 1 or of 2
- **THEN** it shows the terrain scene without the gallery and the controls, writes a PNG of 780 × 1688 pixels that contains the map and the summit pins, writes `screenshot <path>` to standard output, and exits with status 0

#### Scenario: Unknown scene
- **WHEN** the demo starts on macOS with `MAPIGRADE_DEMO_SCREENSHOT=moon`
- **THEN** it writes to standard error that `moon` isn't a scene, lists the scene names, and exits with a non-zero status

#### Scenario: The map reports a failure
- **WHEN** the map of a scene reports a failure before the capture, for example because the style can't be loaded
- **THEN** the demo writes the failure to standard error and exits with a non-zero status, and writes no `screenshot` line

#### Scenario: Without the variable
- **WHEN** the demo starts without `MAPIGRADE_DEMO_SCREENSHOT`
- **THEN** it shows the gallery, and each showcase shows its controls

#### Scenario: Other platforms
- **WHEN** the demo starts on iOS or Android with `MAPIGRADE_DEMO_SCREENSHOT` set
- **THEN** it shows the gallery

### Requirement: README screenshots
A script in `packages/demo/tool/` SHALL make the screenshots that the READMEs show, from the screenshot mode, with no input from the user while it runs. It SHALL build the demo for macOS in release mode once, run each scene, and write one JPEG of 780 × 1688 pixels per scene: `pitch-and-markers.jpg`, `terrain.jpg` and `polylines.jpg` to `packages/mapigrade/screenshots/`, and `flyover.jpg`, `layer-polylines.jpg` and `inspect.jpg` to `packages/flutter_mapigrade/screenshots/`. With scene names as arguments it SHALL make only those. Each file SHALL be at most 600,000 bytes. The script SHALL exit with a non-zero status, name the scene and keep the existing file when a scene fails or a file is larger. It SHALL need no Screen Recording permission.

The repository SHALL contain the six files. Each README SHALL show its package's three screenshots, by URLs that resolve on GitHub and on pub.dev, each with a text alternative that states what the image shows.

#### Scenario: All screenshots
- **WHEN** a developer runs the script without arguments on a Mac
- **THEN** it writes the six JPEG files, each 780 × 1688 pixels and at most 600,000 bytes, without input from the user

#### Scenario: One scene
- **WHEN** a developer runs the script with the argument `terrain`
- **THEN** it writes only `packages/mapigrade/screenshots/terrain.jpg`

#### Scenario: A scene fails
- **WHEN** the demo exits with a non-zero status for a scene
- **THEN** the script exits with a non-zero status, names the scene, and leaves the scene's existing file unchanged

## MODIFIED Requirements

### Requirement: Pitch and markers
The "Pitch and markers" screen SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on. When the screen opens, the map SHALL show San Francisco Bay in Liberty at pitch 50. The screen SHALL draw upright pins at points of interest and wind arrows that lie on the water and point in the wind's direction, with `MapigradeMarkers`. A control SHALL turn perspective scaling of the pins on and off. A tap on the map SHALL show the tap's coordinate and the name of the topmost feature at the tap, and a long press SHALL drop a pin at its coordinate. Buttons SHALL fly the camera to a flat view and back to a pitched one. The screen SHALL show the camera's center, zoom, bearing and pitch, updated from the camera stream, and SHALL offer the styles of the requirement "Styles".

#### Scenario: Open the screen
- **WHEN** the developer chooses "Pitch and markers" in the gallery
- **THEN** the map is pitched, the pins stand upright, and the wind arrows lie on the water

#### Scenario: Tilt and turn
- **WHEN** the developer tilts and turns the map with two fingers
- **THEN** the pins stay upright at their coordinates, the arrows turn with the map, and the camera readout follows

#### Scenario: Tap and long press
- **WHEN** the developer taps a road and then long-presses another place
- **THEN** the screen shows the road's coordinate and name, and a pin appears at the long-pressed place

### Requirement: Terrain
The "Terrain" screen SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on, showing VersaTiles Colorful (`https://tiles.versatiles.org/assets/styles/colorful/style.json`) with Mapterhorn's terrain (a `raster-dem` source and the style's `terrain` property) and a hillshade of it. When the screen opens, the camera SHALL be over downtown Vancouver, BC, looking north across Burrard Inlet to the North Shore mountains, at a pitch at which the mountains rise against the sky. The screen SHALL draw upright pins with `MapigradeMarkers` at the summits of North Shore mountains, such as Grouse Mountain, Mount Seymour and Cypress Mountain, each labelled with the mountain's name. A tap on the map SHALL show the tap's coordinate. The screen's panel SHALL have a slider for the terrain exaggeration, from 0 to 3, and a switch for the hillshade. Both SHALL change the loaded style through `MapigradeController.style`, without reloading the style, and the screen SHALL set both again from `onStyleLoaded`.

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

### Requirement: Attribution
Each showcase screen SHALL show on the map the attribution that the chosen style requires, and an OpenStreetMap attribution with a link to its copyright page. For the OpenFreeMap styles the attribution SHALL name OpenFreeMap, OpenMapTiles and OpenStreetMap. For VersaTiles Colorful the attribution SHALL name VersaTiles, ESA WorldCover 2021 and OpenStreetMap. A screen that draws Mapterhorn's terrain SHALL also show Mapterhorn's attribution with a link to its attribution page.

#### Scenario: OpenFreeMap style
- **WHEN** the style is Liberty on either showcase screen
- **THEN** the map shows an attribution that names OpenFreeMap, OpenMapTiles and OpenStreetMap, and opening the OpenStreetMap entry leads to its copyright page

#### Scenario: Terrain attribution
- **WHEN** the developer opens the "Terrain" screen
- **THEN** the map shows the attribution of VersaTiles Colorful and Mapterhorn's attribution, and opening the Mapterhorn entry leads to its attribution page
