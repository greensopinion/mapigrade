## MODIFIED Requirements

### Requirement: Flyover screen
The flyover screen SHALL be the screen that the requirements "Styles", "Metrics display", "Stage overlays", "Stage data", "Flyover", "Camera readout" and "Attribution" describe. It SHALL display a `MapigradeMap`, without `flutter_map`, with every gesture of the `map-gestures` capability on, showing the chosen style with Mapterhorn's terrain (a `raster-dem` source and the style's `terrain` property, with an exaggeration of 1) and a hillshade of it. When the flyover screen opens, its camera SHALL be over Nice at the start of stage 9, north up at pitch 0, the flyover SHALL be stopped, and its settings SHALL be the settings at launch that those requirements state. Going back to the gallery SHALL stop the flyover. When the style can't be fetched, the screen SHALL show the failure's message and the demo SHALL continue to run.

#### Scenario: Open the flyover screen
- **WHEN** the developer chooses "Flyover" in the gallery
- **THEN** the map shows Nice in Liberty with the hillshade of the hills around it, the stage overlays, the camera readout and the metrics, and the flyover isn't playing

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
The demo SHALL play a flyover on request. For each stage in the order of the stage data, the flyover SHALL show the start north up at pitch 0 and MapLibre zoom 13, then follow the route from start to finish at MapLibre zoom 15 and a pitch of 65° like a drone behind a rider, then turn the map back to north up at pitch 0 and zoom 13 at the finish, and then move to the next stage's start by zooming out, panning and zooming in. The pitch SHALL change gradually during the turns between a hold and the route, and SHALL be the same throughout the follow of a route; the flyover SHALL NOT change the pitch to keep the rider visible where terrain hides it. For a stage whose start and finish share one pin, the flyover SHALL not hold at the finish. While it follows a route, the flyover SHALL show a rider marker on the route, SHALL move like a drone that rounds tight bends rather than turning with every corner of the road, SHALL turn the map so that the direction of travel points up the screen, and SHALL keep the rider near a point 0.2 of the viewport's height below its middle, so that the view shows the road and the terrain ahead. The altitude of the camera's center SHALL be the route's elevation there, smoothed so that the camera rises and descends gradually. The map SHALL turn no faster than 25° per second, and its turn rate and the camera's speed SHALL change gradually; where the road turns faster, the camera SHALL slow down. The rider marker SHALL be shown only while the flyover follows a route. The camera SHALL be a function of the time since the flyover started, of the stage data and of the viewport size when it started, so that two runs in the same viewport show the same camera at the same time. The developer SHALL be able to choose a warm-up pass, which plays the whole flyover once before the run that starts from the beginning again, so that the run shows tiles that are already loaded. A touch, click or scroll on the map, or the stop control, SHALL stop the flyover and leave the camera where it is.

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
