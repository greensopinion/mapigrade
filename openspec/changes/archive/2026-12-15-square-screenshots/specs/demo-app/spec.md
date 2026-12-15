# Spec Delta

## MODIFIED Requirements

### Requirement: Screenshot mode
The demo SHALL have a screenshot mode on macOS, which the environment variable `MAPIGRADE_DEMO_SCREENSHOT=<scene>` turns on when the demo starts. Without the variable, the demo SHALL behave as the other requirements state. On iOS and Android the demo SHALL ignore the variable. When the variable names no scene, or is set together with `MAPIGRADE_DEMO_RECORDING_SECONDS`, the demo SHALL write the reason and the scene names to standard error and exit with a non-zero status.

The scenes SHALL be:

- `pitch-and-markers`: the map of the Pitch and markers showcase in the VersaTiles Colorful style, with its wind arrows and with its pins scaled with perspective, at a camera chosen for the scene's square size;
- `terrain`: the map of the Terrain showcase with terrain, hillshade and its summit pins, at a camera at which the scene shows the summit pins;
- `polylines`: a `MapigradeMap` of downtown New York at a pitch, with the routes of the Polylines showcase drawn below the 3D buildings and the labels;
- `flyover`: the map of the flyover with the route, the pins and the bubble of stage 9, at a camera chosen for the scene's square size;
- `layer-polylines`: the map of the Polylines showcase with its routes drawn in the map;
- `inspect`: the map of the Inspect features showcase with one feature highlighted and its properties shown, without the list of the other features at the position;
- `globe`: the map of the Globe showcase in Liberty with the projection `globe` and its race pins, on a black background, at a camera chosen for the scene's square size, at which the globe shows the pins on Emporia and on the European places, and hides the pin on Adelaide.

In the screenshot mode the demo SHALL:

- show the scene at launch, without the gallery, without an app bar, and without the controls of the showcase, except the feature's properties in the `inspect` scene;
- show the entries of the attribution that the scene's showcase shows, without a control that opens them;
- lay the scene out at 480 × 480 logical pixels with a device pixel ratio of 2, whatever the size of the window and the pixel ratio of the display;
- when the style has loaded and the map is at rest, meaning that it renders no frame for 1 s, capture the scene with `RepaintBoundary.toImage` at a pixel ratio of 2, write the image as a PNG of 960 × 960 pixels to a file in the system's temporary directory, write the line `screenshot <path>` to standard output, and exit with status 0.

The demo SHALL exit with a non-zero status and write the reason to standard error when the map isn't at rest within 30 s, or when the map reports a failure.

#### Scenario: A scene is captured
- **WHEN** the demo starts on macOS with `MAPIGRADE_DEMO_SCREENSHOT=terrain`, on a display with a device pixel ratio of 1 or of 2
- **THEN** it shows the terrain scene without the gallery and the controls, writes a PNG of 960 × 960 pixels that contains the map and the summit pins, writes `screenshot <path>` to standard output, and exits with status 0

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
- **THEN** it writes a PNG of 960 × 960 pixels that shows the globe on a black background with the pins on Emporia and on the European places, without a pin on Adelaide, and exits with status 0

#### Scenario: Globe showcase background
- **WHEN** the developer opens the Globe showcase from the gallery
- **THEN** the area around the globe has the demo's background, as before this change

### Requirement: README screenshots
A script in `packages/demo/tool/` SHALL make the screenshots that the READMEs show, from the screenshot mode, with no input from the user while it runs. It SHALL build the demo for macOS in release mode once, run each scene, and write one JPEG of 960 × 960 pixels per scene: `pitch-and-markers.jpg`, `terrain.jpg`, `polylines.jpg` and `globe.jpg` to `packages/mapigrade/screenshots/`, and `flyover.jpg`, `layer-polylines.jpg` and `inspect.jpg` to `packages/flutter_mapigrade/screenshots/`. With scene names as arguments it SHALL make only those. Each file SHALL be at most 600,000 bytes. The script SHALL exit with a non-zero status, name the scene and keep the existing file when a scene fails or a file is larger. It SHALL need no Screen Recording permission.

The repository SHALL contain the seven files. The `mapigrade` README SHALL show its package's four screenshots in one row, and the `flutter_mapigrade` README its package's three screenshots, by URLs that resolve on GitHub and on pub.dev, each with a text alternative that states what the image shows.

#### Scenario: All screenshots
- **WHEN** a developer runs the script without arguments on a Mac
- **THEN** it writes the seven JPEG files, each 960 × 960 pixels and at most 600,000 bytes, without input from the user

#### Scenario: One scene
- **WHEN** a developer runs the script with the argument `terrain`
- **THEN** it writes only `packages/mapigrade/screenshots/terrain.jpg`

#### Scenario: A scene fails
- **WHEN** the demo exits with a non-zero status for a scene
- **THEN** the script exits with a non-zero status, names the scene, and leaves the scene's existing file unchanged
