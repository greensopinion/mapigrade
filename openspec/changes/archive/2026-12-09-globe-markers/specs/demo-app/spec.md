## MODIFIED Requirements

### Requirement: Gallery
The demo SHALL open at a gallery that lists its showcases in this order: "Flyover", "Inspect features", "Polylines", "Style overlay", "Pitch and markers", "Terrain" and "Globe". Each entry SHALL show the showcase's title and a sentence that states what the developer can try on its screen. Choosing an entry SHALL open the showcase's screen. Each showcase screen SHALL have its own map, which the screen creates when it opens and disposes when it closes. Each showcase screen SHALL have a control that goes back to the gallery, and the platform's back navigation SHALL also go back to the gallery. The gallery SHALL list only showcases of features that a user of an application sees or does; it SHALL NOT list settings such as HTTP headers, the layer's alignment or the tile cache size.

#### Scenario: Launch
- **WHEN** the demo starts without the recording mode
- **THEN** it shows the gallery with "Flyover", then "Inspect features", then "Polylines", then "Style overlay", then "Pitch and markers", then "Terrain", then "Globe", each with a sentence that states what to try, and no map

#### Scenario: Open and close a showcase
- **WHEN** the developer chooses "Inspect features", and then uses the screen's control to go back
- **THEN** the inspect screen shows its map, and after going back the gallery is shown and the inspect screen's map is disposed

#### Scenario: Platform back navigation
- **WHEN** the developer uses the Android back gesture on the flyover screen
- **THEN** the demo shows the gallery

### Requirement: Screenshot mode
The demo SHALL have a screenshot mode on macOS, which the environment variable `MAPIGRADE_DEMO_SCREENSHOT=<scene>` turns on when the demo starts. Without the variable, the demo SHALL behave as the other requirements state. On iOS and Android the demo SHALL ignore the variable. When the variable names no scene, or is set together with `MAPIGRADE_DEMO_RECORDING_SECONDS`, the demo SHALL write the reason and the scene names to standard error and exit with a non-zero status.

The scenes SHALL be:

- `pitch-and-markers`: the map of the Pitch and markers showcase in the VersaTiles Colorful style, with its wind arrows and with its pins scaled with perspective, at a camera chosen for the scene's portrait size;
- `terrain`: the map of the Terrain showcase at its initial camera, with terrain, hillshade and its summit pins;
- `polylines`: a `MapigradeMap` of downtown New York at a pitch, with the routes of the Polylines showcase drawn below the 3D buildings and the labels;
- `flyover`: the map of the flyover with the route, the pins and the bubble of stage 9, at a camera chosen for the scene's portrait size;
- `layer-polylines`: the map of the Polylines showcase with its routes drawn in the map;
- `inspect`: the map of the Inspect features showcase with one feature highlighted and its properties shown, without the list of the other features at the position;
- `globe`: the map of the Globe showcase in Liberty with the projection `globe` and its race pins, at a camera chosen for the scene's portrait size, at which the globe shows the pins on Emporia and on the European places, and hides the pin on Adelaide.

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

#### Scenario: Globe scene
- **WHEN** the demo starts on macOS with `MAPIGRADE_DEMO_SCREENSHOT=globe`
- **THEN** it writes a PNG of 780 × 1688 pixels that shows the globe with the pins on Emporia and on the European places, without a pin on Adelaide, and exits with status 0

### Requirement: README screenshots
A script in `packages/demo/tool/` SHALL make the screenshots that the READMEs show, from the screenshot mode, with no input from the user while it runs. It SHALL build the demo for macOS in release mode once, run each scene, and write one JPEG of 780 × 1688 pixels per scene: `pitch-and-markers.jpg`, `terrain.jpg`, `polylines.jpg` and `globe.jpg` to `packages/mapigrade/screenshots/`, and `flyover.jpg`, `layer-polylines.jpg` and `inspect.jpg` to `packages/flutter_mapigrade/screenshots/`. With scene names as arguments it SHALL make only those. Each file SHALL be at most 600,000 bytes. The script SHALL exit with a non-zero status, name the scene and keep the existing file when a scene fails or a file is larger. It SHALL need no Screen Recording permission.

The repository SHALL contain the seven files. The `mapigrade` README SHALL show its package's four screenshots in one row, and the `flutter_mapigrade` README its package's three screenshots, by URLs that resolve on GitHub and on pub.dev, each with a text alternative that states what the image shows.

#### Scenario: All screenshots
- **WHEN** a developer runs the script without arguments on a Mac
- **THEN** it writes the seven JPEG files, each 780 × 1688 pixels and at most 600,000 bytes, without input from the user

#### Scenario: One scene
- **WHEN** a developer runs the script with the argument `terrain`
- **THEN** it writes only `packages/mapigrade/screenshots/terrain.jpg`

#### Scenario: A scene fails
- **WHEN** the demo exits with a non-zero status for a scene
- **THEN** the script exits with a non-zero status, names the scene, and leaves the scene's existing file unchanged

## ADDED Requirements

### Requirement: Globe
The "Globe" screen SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on, drawn as a globe by the style's `projection` root property. When the screen opens, the map SHALL show the globe in Liberty at zoom 1.5, centered at about 35° N, 30° E, with the projection `globe`, so that Europe and the Middle East are in view and Australia is on the far side. The screen SHALL draw an upright pin with `MapigradeMarkers` at the place of each of these races, each labelled with the place's name:
- Santos Tour Down Under, Adelaide, Australia;
- UAE Tour Women, Abu Dhabi, United Arab Emirates;
- Paris-Roubaix Femmes, Roubaix, France;
- Strade Bianche Donne, Siena, Italy;
- La Vuelta Femenina, Madrid, Spain;
- Unbound Gravel, Emporia, Kansas, United States.

A tap on a pin SHALL show the race's name. A control SHALL switch the projection between `globe` and `vertical-perspective` through `MapigradeController.style`, without reloading the style, and the screen SHALL set the chosen projection again from `onStyleLoaded`. The screen SHALL show the camera's zoom, updated from the camera stream, and whether the displayed frame draws a globe, from `MapigradeFrame.globe`. The screen SHALL offer the styles of the requirement "Styles".

#### Scenario: Open the screen
- **WHEN** the developer chooses "Globe" in the gallery
- **THEN** the map shows a globe centered on the Mediterranean, with pins on Roubaix, Siena, Madrid and Abu Dhabi, and no pin on Adelaide or Emporia

#### Scenario: Turn the globe
- **WHEN** the developer drags the globe until Australia faces the camera
- **THEN** the pin on Adelaide appears on Adelaide when Adelaide comes into view, and the pins on the European places disappear when the globe hides them

#### Scenario: Tap a pin
- **WHEN** the developer taps the pin on Emporia
- **THEN** the screen shows "Unbound Gravel"

#### Scenario: Zoom past the handover
- **WHEN** the projection is `globe` and the developer zooms in on Siena from zoom 2 to zoom 13
- **THEN** the map changes from a globe to a flat map between zoom 11 and 12, the screen states that the frame draws a globe until the handover ends and that it doesn't after, and the pin stays on Siena

#### Scenario: Vertical perspective at every zoom
- **WHEN** the developer switches the projection to `vertical-perspective` and zooms in on Siena to zoom 13
- **THEN** the screen states at every zoom that the frame draws a globe, the pin stays on Siena, and the style doesn't reload

#### Scenario: Change style
- **WHEN** the projection is `vertical-perspective` and the developer chooses Positron
- **THEN** the map shows Positron as a globe with the projection `vertical-perspective`, and the pins stay on their places
