# demo-app Specification

## Purpose

Defines the demo app that developers build from source to try `flutter_mapigrade` on their own devices: a gallery of showcases, with styles, gestures, overlays, frame rates, a camera readout, a fixed flyover over stages of the Tour de France Femmes avec Zwift 2026, and feature inspection.

## Requirements

### Requirement: Demo app
The repository SHALL contain a demo app in `packages/demo/` that is a member of the pub workspace and is not published. The demo SHALL run on Android, iOS, macOS and web, on the versions, architectures and browsers the package supports. Its Dart code SHALL import only the main library of the package, `package:flutter_mapigrade/flutter_mapigrade.dart`, and no library under `package:flutter_mapigrade/src/`. Each showcase screen SHALL display the map with `MapigradeLayer` as the base layer of a `flutter_map` map, with the `flutter_map` gestures for panning, zooming and rotating enabled.

#### Scenario: Demo imports
- **WHEN** the demo's Dart files are inspected
- **THEN** they import `package:flutter_mapigrade/flutter_mapigrade.dart` and no other library of the package

#### Scenario: Demo runs on each platform
- **WHEN** the demo is built and run on macOS, on the iOS simulator and on the Android emulator, and each showcase is opened from the gallery
- **THEN** on each platform and on each showcase screen the map appears, and dragging, pinching and rotating with two fingers (or the equivalent mouse and trackpad input on macOS) move, zoom and rotate the map

#### Scenario: Device without the native library
- **WHEN** the demo runs where `MapigradeLayer.isSupported` is false
- **THEN** the demo states that the map isn't supported on this device instead of the gallery, and continues to run

#### Scenario: Map failure
- **WHEN** the layer reports a failure on a showcase screen, for example because a style can't be loaded
- **THEN** the demo shows the failure's message and continues to run

#### Scenario: Demo in a browser
- **WHEN** a developer runs the demo with `flutter run -d chrome` from `packages/demo` in a checkout with the browser modules of the pinned build, and opens each showcase
- **THEN** each showcase displays its map and overlays as on macOS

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

### Requirement: Flyover screen
The flyover screen SHALL be the screen that the requirements "Styles", "Metrics display", "Stage overlays", "Stage data", "Flyover", "Camera readout" and "Attribution" describe. It SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on, showing the chosen style with Mapterhorn's terrain (a `raster-dem` source and the style's `terrain` property, with an exaggeration of 1) and a hillshade of it. When the flyover screen opens, its camera SHALL be over Nice at the start of stage 9, north up at pitch 0, the flyover SHALL be stopped, and its settings SHALL be the settings at launch that those requirements state. Going back to the gallery SHALL stop the flyover. When the style can't be fetched, the screen SHALL show the failure's message and the demo SHALL continue to run.

#### Scenario: Open the flyover screen
- **WHEN** the developer chooses "Flyover" in the gallery
- **THEN** the map shows Nice in Liberty with the hillshade of the hills around it, the stage overlays, the camera readout and the metrics, and the flyover starts once the style and the stages have loaded

#### Scenario: Tilt the map
- **WHEN** the developer tilts the map with two fingers on the flyover screen
- **THEN** the hills around Nice rise from the map, and the route and the pins stay on the ground

#### Scenario: Go back during the flyover
- **WHEN** the developer goes back to the gallery while the flyover plays, and then chooses "Flyover" again
- **THEN** the flyover stops when the gallery is shown, and the screen opens again over Nice with the flyover stopped

### Requirement: Styles
Each showcase screen that offers a style SHALL let the developer choose one of these styles, none of which needs an API key: OpenFreeMap Liberty (`https://tiles.openfreemap.org/styles/liberty`), OpenFreeMap Bright (`https://tiles.openfreemap.org/styles/bright`), OpenFreeMap Positron (`https://tiles.openfreemap.org/styles/positron`) and MapLibre demo tiles (`https://demotiles.maplibre.org/style.json`). Liberty SHALL be the style each time a screen opens. The style that the developer chooses on one screen SHALL NOT change the style of another screen. On the flyover screen, choosing a style SHALL keep the camera, the overlays and the metrics, and the map SHALL draw the chosen style with the terrain and the hillshade. Where the chosen style has buildings, the hillshade SHALL be below them, and it SHALL be below the style's labels.

#### Scenario: Change style
- **WHEN** the developer chooses Positron on the flyover screen while the camera is over Nice
- **THEN** the map shows Positron with the terrain and the hillshade, the camera stays over Nice, and the overlays and the metrics display continue

#### Scenario: Style per screen
- **WHEN** the developer chooses Positron on the flyover screen, goes back to the gallery and opens the inspect screen
- **THEN** the inspect screen shows Liberty

### Requirement: Metrics display
The demo SHALL display, updated once per second: the map's displayed frames per second, the map's rendered frames per second, the map's average render time per rendered frame in milliseconds, and the Flutter UI frames per second. The map values SHALL come from two consecutive snapshots of one `MapigradeMetrics` given to the layer: each rate is the difference of the count divided by the difference of the time. The average render time SHALL be the difference of the render time divided by the difference of the rendered frames, and SHALL be shown as unavailable when no frame was rendered in the interval. The UI rate SHALL come from the frame timings that Flutter reports. The display SHALL state that the map renders no frames while it is at rest.

#### Scenario: Camera moves
- **WHEN** the developer drags the map continuously for several seconds
- **THEN** the displayed and rendered frame rates and the average render time are shown and change from one second to the next

#### Scenario: Map at rest
- **WHEN** the map has loaded its tiles and the camera hasn't moved for a second
- **THEN** the displayed and rendered frame rates are 0, the average render time is shown as unavailable, and the display states that the map is at rest

### Requirement: Stage overlays
The demo SHALL draw, for each stage in the stage data, a polyline along the route, a green pin at the start and a red pin at the finish. The polyline SHALL be drawn in the map with `MapigradePolylineLayer`, so that it lies on the terrain, and the pins with `MapigradeMarkers`. The start pin SHALL have a bubble that states the race, the stage number, the start and finish, the distance in kilometres and the stage winner. When a stage's start and finish are less than 500 m apart, the demo SHALL draw one pin for both, whose bubble states that the stage starts and finishes there. Pins and bubbles SHALL stay upright, with the pin's tip on its coordinate on the ground, when the map rotates and tilts. The developer SHALL be able to hide and show the overlays.

#### Scenario: Stage 7 overlays
- **WHEN** the camera shows stage 7
- **THEN** a polyline runs from a green pin at La Voulte-sur-Rhône to a red pin at Mont Ventoux, and the green pin's bubble states "Tour de France Femmes avec Zwift 2026", "Stage 7", "La Voulte-sur-Rhône – Mont Ventoux", "146.8 km" and "Katarzyna Niewiadoma-Phinney"

#### Scenario: Loop stage
- **WHEN** the camera shows stage 9, Nice to Nice
- **THEN** one pin marks the start and the finish, and its bubble states that the stage starts and finishes in Nice

#### Scenario: Rotated map
- **WHEN** the developer rotates the map by 90 degrees
- **THEN** the polylines rotate with the map, and the pins and bubbles stay upright at their coordinates

#### Scenario: Tilted map over terrain
- **WHEN** the developer tilts the map to 60 degrees over the climb of Mont Ventoux
- **THEN** the polyline follows the road on the mountainside, and the finish pin stands upright with its tip on the ground at the finish

### Requirement: Stage data
The demo SHALL read the stages from an asset file that contains, for each stage, its number, date, start, finish, distance, type, winner, the winner's team, and the route coordinates, each with its elevation in metres above sea level. The file SHALL contain these stages of the Tour de France Femmes avec Zwift 2026, in this order, with the facts that the race's official site, letourfemmes.fr, states:

| Stage | Date | Start | Finish | Distance | Type | Winner | Team |
|---|---|---|---|---|---|---|---|
| 9 | 9 August 2026 | Nice | Nice | 99.2 km | Mountain | Demi Vollering | FDJ United–Suez |
| 7 | 7 August 2026 | La Voulte-sur-Rhône | Mont Ventoux | 146.8 km | Mountain | Katarzyna Niewiadoma-Phinney | Canyon//SRAM |
| 4 | 4 August 2026 | Gevrey-Chambertin | Dijon | 21 km | Individual time trial | Marlen Reusser | Movistar Team |

The route coordinates SHALL be approximate: a script in `packages/demo/tool/` SHALL compute them from waypoints stored in the repository, with a router that uses OpenStreetMap data, SHALL read the elevation of each coordinate from Mapterhorn's elevation tiles, and the repository SHALL contain the script's output. Where the router goes to a waypoint and back along the same road, the script SHALL remove that spur, because the race doesn't ride it. Running the script again with the same waypoints SHALL write the same file, unless the router's data or the elevation tiles have changed. The demo SHALL state that the routes are approximate.

#### Scenario: Data file contents
- **WHEN** the demo's tests read the asset file
- **THEN** it contains stages 9, 7 and 4 in that order, with the facts in the table above, and each route starts within 1 km of its stage's start and ends within 1 km of its stage's finish

#### Scenario: Elevations
- **WHEN** the demo's tests read the asset file
- **THEN** every route coordinate has an elevation, the first coordinate of stage 9 in Nice is below 50 m, and the highest coordinate of stage 7 is above 1,000 m

#### Scenario: Routes are labelled approximate
- **WHEN** the overlays are shown
- **THEN** the demo states that the routes are approximate

### Requirement: Flyover
The demo SHALL play a flyover when the flyover screen has loaded its style and its stages, and on request. For each stage in the order of the stage data, the flyover SHALL show the start north up at pitch 0 and MapLibre zoom 13, then follow the route from start to finish at MapLibre zoom 15 and a pitch of 65° like a drone behind a rider, then turn the map back to north up at pitch 0 and zoom 13 at the finish, and then move to the next stage's start by zooming out, panning and zooming in. The pitch SHALL change gradually during the turns between a hold and the route, and SHALL be the same throughout the follow of a route; the flyover SHALL NOT change the pitch to keep the rider visible where terrain hides it. For a stage whose start and finish share one pin, the flyover SHALL not hold at the finish. While it follows a route, the flyover SHALL show a rider marker on the route, SHALL move like a drone that rounds tight bends rather than turning with every corner of the road, SHALL turn the map so that the direction of travel points up the screen, and SHALL keep the rider near a point 0.2 of the viewport's height below its middle, so that the view shows the road and the terrain ahead. The altitude of the camera's center SHALL be the route's elevation there, smoothed so that the camera rises and descends gradually. The map SHALL turn no faster than 25° per second, and its turn rate and the camera's speed SHALL change gradually; where the road turns faster, the camera SHALL slow down. The rider marker SHALL be shown only while the flyover follows a route. The camera SHALL be a function of the time since the flyover started, of the stage data and of the viewport size when it started, so that two runs in the same viewport show the same camera at the same time. The developer SHALL be able to choose a warm-up pass, which plays the whole flyover once before the run that starts from the beginning again, so that the run shows tiles that are already loaded. A touch, click or scroll on the map, or the stop control, SHALL stop the flyover and leave the camera where it is.

#### Scenario: Deterministic camera
- **WHEN** the flyover's camera is computed twice for the same viewport size at the same time since the start
- **THEN** both computations give the same center, center altitude, zoom, bearing, pitch and padding

#### Scenario: Stage order
- **WHEN** the flyover plays to the end
- **THEN** it shows stage 9, then stage 7, then stage 4, and ends north up at pitch 0 at the finish of stage 4 in Dijon

#### Scenario: Following a route
- **WHEN** the flyover follows the route of stage 7
- **THEN** the zoom is 15, the pitch is 65°, a rider marker moves along the route below the middle of the viewport, the rider moves up the screen, Mont Ventoux rises ahead with its hillshade, and the map turns smoothly with the road on the climb, rounding the hairpins without spinning or jerking

#### Scenario: Pitch during the turns
- **WHEN** the flyover turns from the hold at a start to the route
- **THEN** the pitch increases from 0° to 65° without a jump, and at the finish it decreases to 0° in the same way

#### Scenario: Altitude on a climb
- **WHEN** the flyover follows the climb of Mont Ventoux
- **THEN** the altitude of the camera's center increases with the route's elevation, without a jump from one frame to the next

#### Scenario: Rider marker outside the follow
- **WHEN** the flyover holds at a start or moves between stages, or is stopped
- **THEN** no rider marker is shown

#### Scenario: Warm-up pass
- **WHEN** the developer starts the flyover with the warm-up pass chosen
- **THEN** the flyover plays once while the demo states that it is warming up, then starts again from the start of stage 9

#### Scenario: Stop by touch
- **WHEN** the developer touches the map during the flyover
- **THEN** the flyover stops, the camera stays where it was, and the gestures move the map

### Requirement: Camera readout
The demo SHALL display the latitude and longitude of the map's center, in degrees to 5 decimal places, the map's MapLibre zoom, to 2 decimal places, and the map's bearing and pitch, in degrees to 1 decimal place. The display SHALL update with every camera change, whether a gesture or the flyover moves the camera.

#### Scenario: Readout during a pan
- **WHEN** the developer drags the map
- **THEN** the displayed center changes with the map while the drag continues, and the zoom stays the same

#### Scenario: Readout during the flyover
- **WHEN** the flyover follows a route
- **THEN** the displayed center changes on every frame, the displayed zoom is 15.00 and the displayed pitch is 65.0

### Requirement: Attribution
Each showcase screen SHALL show on the map the attribution that the chosen style requires, and an OpenStreetMap attribution with a link to its copyright page. For the OpenFreeMap styles the attribution SHALL name OpenFreeMap, OpenMapTiles and OpenStreetMap. For VersaTiles Colorful the attribution SHALL name VersaTiles, ESA WorldCover 2021 and OpenStreetMap. A screen that draws Mapterhorn's terrain SHALL also show Mapterhorn's attribution with a link to its attribution page.

#### Scenario: OpenFreeMap style
- **WHEN** the style is Liberty on either showcase screen
- **THEN** the map shows an attribution that names OpenFreeMap, OpenMapTiles and OpenStreetMap, and opening the OpenStreetMap entry leads to its copyright page

#### Scenario: Terrain attribution
- **WHEN** the developer opens the "Terrain" screen
- **THEN** the map shows the attribution of VersaTiles Colorful and Mapterhorn's attribution, and opening the Mapterhorn entry leads to its attribution page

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

### Requirement: Inspect highlight
The inspect screen SHALL offer the styles of the requirement "Styles", with Liberty at the screen's opening. For each style, the demo SHALL fetch the style's JSON from its URL, add highlight layers to it, and give the result to the layer. The highlight layers SHALL be drawn above the style's own layers, and SHALL draw, in one color, every feature whose feature state has `selected: true` in every source layer that the style's layers draw: a fill and its outline for a polygon, a line wider than the style's lines for a line, and a circle for a point, including the point of a label or icon. The highlight layers SHALL draw nothing for a feature without that state. Choosing another style SHALL keep the camera, the selection and the panel, and the new style SHALL highlight the selected feature when it has a feature with the same source ID, source-layer ID and ID. When the style's JSON can't be fetched or isn't a style, the demo SHALL show the failure's message and continue to run.

#### Scenario: Highlight a polygon
- **WHEN** the developer taps a building in Liberty
- **THEN** the building is filled and outlined in the highlight color, above the style's layers

#### Scenario: Highlight a label
- **WHEN** the topmost feature at the tap is a place label
- **THEN** a circle in the highlight color is drawn at the label's point

#### Scenario: Change style with a selection
- **WHEN** a road is selected in Liberty and the developer chooses Positron
- **THEN** the map shows Positron with the camera where it was, the panel still states the road, and the road is highlighted in Positron

#### Scenario: Style can't be fetched
- **WHEN** the device has no network connection and the developer opens the inspect screen
- **THEN** the demo shows the failure's message and continues to run

### Requirement: Recording mode
The demo SHALL have a recording mode on macOS, which the environment variable `MAPIGRADE_DEMO_RECORDING_SECONDS=<L>` turns on when the demo starts, where L is the clip length in whole seconds and is greater than 0. Without the variable, the demo SHALL behave as the other requirements state. On iOS and Android the demo SHALL ignore the variable. When the variable is set to a value that isn't a whole number greater than 0, the demo SHALL write the reason to standard error and exit with a non-zero status.

In the recording mode the demo SHALL:

- show the flyover screen at launch, without the gallery and without the control that goes back to the gallery;
- show its window without a title bar and with square corners, with a content size of 1280 × 720 points, at launch, on the display with the highest pixel ratio, so that the capture has the most pixels;
- show the panel with the settings section collapsed, and keep the flyover status, the camera readout, the metrics and the statement that the routes are approximate;
- when the style has loaded and the stages have loaded, play a warm-up pass that covers the flyover from its start to L + 1 s, with the panel stating that it is warming up;
- after the warm-up pass, move the camera to the flyover's camera at time 0 and hold it there until the map is at rest, meaning that it renders no frame for 1 s;
- then write the line `ready` to standard output, and start the run, the flyover from time 0, when it reads the line `go` on standard input.

The run SHALL be the flyover that the other requirements describe, with the same camera at the same time for the same viewport size. The demo SHALL exit with a non-zero status and write the reason to standard error when the map isn't at rest within 30 s after the warm-up pass, when `go` doesn't arrive within 30 s after `ready`, when the style can't be fetched, or when the map reports a failure.

#### Scenario: Launch in the recording mode
- **WHEN** the macOS demo is started with `MAPIGRADE_DEMO_RECORDING_SECONDS=30`
- **THEN** it shows the flyover screen without the gallery and without the control that goes back, its window's content area is 1280 × 720 points, the settings section is collapsed, and the warm-up pass starts once the style and stages have loaded, without input

#### Scenario: Display with the highest pixel ratio
- **WHEN** the macOS demo is started in the recording mode on a MacBook with an external display of pixel ratio 1
- **THEN** its window opens on the built-in display

#### Scenario: Warm-up length
- **WHEN** the recording mode runs with L = 30
- **THEN** the warm-up pass plays the flyover from 0 s to 31 s and then moves the camera back to the start of stage 9 in Nice

#### Scenario: Ready and go
- **WHEN** the map is at rest at the start after the warm-up pass
- **THEN** the demo writes `ready` to standard output and doesn't move the camera until it reads `go` on standard input, and then it plays the flyover from time 0

#### Scenario: Go doesn't arrive
- **WHEN** 30 s pass after `ready` without `go` on standard input
- **THEN** the demo writes the reason to standard error and exits with a non-zero status

#### Scenario: Style can't be fetched
- **WHEN** the style can't be fetched in the recording mode
- **THEN** the demo writes the reason to standard error and exits with a non-zero status

#### Scenario: Normal launch
- **WHEN** the demo is started without the variable
- **THEN** the demo shows the gallery, the flyover screen behaves as before when it is opened, and the demo neither writes `ready` nor reads standard input

### Requirement: README recording
A script in `packages/demo/tool/` SHALL make the video that `README.md` shows, from the recording mode, with no input from the user while it runs, and SHALL write it to `packages/demo/build/readme_demo.mp4`. The script SHALL take the clip length L from one value in the script, 20 s, and pass it to the recording mode. The video SHALL be an H.264 MP4 without sound, 1280 × 720 pixels, 60 frames per second and L seconds long, made from a capture of the demo window's content area at the display's pixel size, and SHALL be at most 10,000,000 bytes, so that GitHub accepts it as an attachment on its free plan. The capture SHALL start before the run, and the run SHALL start when the capture has its first frame, so that the video starts with the still camera at the start and the camera starts to move at the same time in every video. The capture SHALL record the demo's window even when other windows cover it.

The video SHALL start with a title card over the map that shows the Mapigrade logo, the title "Mapigrade demo" and the subtitle "Flyover of the Tour de France Femmes avec Zwift 2026, stage 9, Nice", in Helvetica Neue. The card SHALL be fully shown until about 2.5 s and fade out by about 3.5 s.

Before it builds or starts the demo, the script SHALL check that the tools it needs are installed and that the app running it has Screen Recording permission. When one is missing, it SHALL state what is missing and how to get it, and exit with a non-zero status without changing the video file. The script SHALL replace the video file only when every step succeeded, and SHALL stop the demo when it exits. The script SHALL NOT upload the video.

#### Scenario: Make the video
- **WHEN** the script runs on a Mac that has the tools and the permission
- **THEN** it writes `packages/demo/build/readme_demo.mp4`, an H.264 MP4 of 1280 × 720 pixels, 20 s at 60 frames per second, at most 10,000,000 bytes, without input from the user

#### Scenario: Title card
- **WHEN** the first frame of the video is viewed
- **THEN** it shows the logo, "Mapigrade demo" and "Flyover of the Tour de France Femmes avec Zwift 2026, stage 9, Nice" over the map at the start of stage 9, and by 3.5 s the card is gone

#### Scenario: Covered window
- **WHEN** another window covers the demo's window during the run
- **THEN** the video shows the demo's window without the other window

#### Scenario: Permission missing
- **WHEN** the app that runs the script doesn't have Screen Recording permission
- **THEN** the script states which app needs it and where to grant it, exits with a non-zero status before it builds the demo, and leaves the video file as it was

#### Scenario: Tool missing
- **WHEN** ffmpeg isn't installed
- **THEN** the script states that ffmpeg is missing and the command to install it, exits with a non-zero status, and leaves the video file as it was

#### Scenario: Video too large
- **WHEN** the encoded video is over 10,000,000 bytes at every quality the script tries
- **THEN** the script states the sizes, exits with a non-zero status, and leaves the video file as it was

### Requirement: Polylines
The polyline screen SHALL display the map with `MapigradeLayer` as the base layer of a `flutter_map` map, with the `flutter_map` gestures for panning, zooming and rotating enabled. When the screen opens, the map SHALL show downtown New York in Liberty at zoom 16, with the camera over the Financial District. The screen SHALL draw these routes with one `MapigradePolylineLayer` in the layer's children, each along the streets or the water it names:

- a solid route along Broadway from Bowling Green to City Hall Park, with a border;
- a dashed route of the Staten Island Ferry from the Whitehall Terminal into the Upper Bay;
- a route along West Street from the Battery to Chambers Street, with a gradient from its start to its end;
- a route along Wall Street with a width in meters, which gets wider on the screen as the map zooms in.

The screen SHALL have a control that chooses the routes' placement: "Below buildings and labels", which is `OverlayPlacement.belowLabels()` and is chosen when the screen opens, and "On top", which is `OverlayPlacement.top()`. The screen SHALL offer the styles of the requirement "Styles", and choosing another style SHALL keep the camera, the routes and the chosen placement. The screen SHALL show a legend that names each route and how it is drawn.

#### Scenario: Open the polyline screen
- **WHEN** the developer chooses "Polylines" in the gallery
- **THEN** the map shows the Financial District in Liberty with its 3D buildings and the four routes, and the placement "Below buildings and labels" is chosen

#### Scenario: Buildings hide the routes
- **WHEN** the placement is "Below buildings and labels" and a tall building stands beside Broadway on the screen
- **THEN** the building hides the part of the route that it stands in front of, and street labels are drawn above the routes

#### Scenario: Routes on top
- **WHEN** the developer chooses "On top"
- **THEN** the routes are drawn above the buildings and the labels, and no building or label hides any part of them

#### Scenario: Width in meters
- **WHEN** the developer zooms in from zoom 16 to zoom 18
- **THEN** the Wall Street route is about four times as wide on the screen, and the other routes keep their width

#### Scenario: Change style on the polyline screen
- **WHEN** the placement is "On top" and the developer chooses Positron
- **THEN** the map shows Positron with the camera where it was, the four routes are drawn, and the placement is still "On top"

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

### Requirement: Public web demo
A build of the demo for web SHALL be published at `https://greensopinion.github.io/mapigrade/demo/` from the newest release tag whose pinned build has browser modules, or from `main` when a maintainer deploys by hand. A workflow SHALL build and deploy it on each push of a release tag, and SHALL fail without changing the published demo when it can't get the browser modules of the tag's pinned build. The page SHALL NOT be cross-origin isolated. The demo SHALL use only tile and style hosts whose terms allow a public demo and that answer its requests from the page's origin. The READMEs of `mapigrade`, `flutter_mapigrade` and the demo SHALL link to it and name the browsers it supports.

#### Scenario: Release deploys the demo
- **WHEN** a maintainer pushes a release tag, with a release pin or a hosted pin, whose pinned build has browser modules
- **THEN** the workflow deploys the demo of that tag, and the page opens the gallery in desktop Chrome, Safari and Firefox

#### Scenario: Release without browser modules
- **WHEN** a maintainer pushes a release tag whose pinned build has no browser modules
- **THEN** the workflow fails with a message that the pinned build has no browser modules, and the published demo doesn't change

#### Scenario: Markers aligned in the public demo
- **WHEN** a user pans the pitch-and-markers showcase of the public demo in Chrome
- **THEN** the markers stay on their coordinates while the map moves
