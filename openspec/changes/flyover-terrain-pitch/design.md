## Context

See proposal.md for the motivation. Paths are relative to `packages/demo/` unless they start with `packages/`.

The flyover screen (`lib/src/flyover/flyover_screen.dart`) is a `FlutterMap` with `MapigradeLayer` as its base layer. `Flyover` (`flyover.dart`) is a list of segments per stage (`holdAtStart`, `turnToRoute`, `followRoute`, `turnToNorth`, `holdAtFinish`, `toNextStart`) and gives a camera of center, zoom and rotation as a function of time. Its `_Follow` precomputes the rider's times along the route and the drone's frames. `FlyoverPlayer` moves a `flutter_map` `MapController` on each tick. `stage_layers.dart` draws the routes, pins, bubbles and the rider with `flutter_map` layers.

`RouteFollow` in the Epic Ride Weather app (`lib/widgets/map/route_follow.dart`) is a port of `_Follow` with the same constants. It returns a `MapigradeCamera` with a pitch, a top padding that places the rider below the middle, and a `centerAltitude` from the route's elevations. Its player sends one `jumpTo` at a time.

`fetchTerrainStyle` in `lib/src/terrain/terrain_screen.dart` fetches VersaTiles Colorful and adds Mapterhorn's `raster-dem` source, a hillshade layer and the `terrain` property.

The stage routes in `assets/tdff_2026.geojson` are `[lon, lat]` positions without elevations.

The change `readme-screenshots` is complete and not archived. Its `flyover` scene is `FlyoverScreen(screenshot:)`, and its design states that the screenshots of `flutter_mapigrade`'s README come from `MapigradeLayer`.

## Goals / Non-Goals

**Goals:**
- The flyover shows pitch, terrain and hillshade, in the gallery and in the recording.
- The camera stays a function of the time, the stages and the viewport size.

**Non-Goals:**
- A pitch that changes to keep the rider visible behind terrain. David excluded it.
- A zoom chosen so that a route lasts a target duration (`RouteFollow.forDuration`).
- A second flyover showcase on `flutter_map`.
- A recording of another stage. David chose stage 9 from Nice for the README's video on 2026-12-05, before the two recordings were compared, so the recording has no start option.
- Changes to `mapigrade` or `flutter_mapigrade`.

## Decisions

### D382: the flyover screen is a `MapigradeMap`

`MapigradeLayer` takes the center, the zoom and the rotation of the `flutter_map` camera and has no pitch. The screen becomes a `MapigradeMap` with a `MapigradeController`, as `TerrainScreen` and `PitchScreen` are. The gallery then has two `flutter_map` showcases, Inspect features and Polylines.

Alternative: keep the `flutter_map` flyover and add a second one. Two sets of overlays and two players for one route. Rejected.

### D383: port `RouteFollow`'s follow camera, without `forDuration` and the pitch adjustment

`_Follow` takes these parts of `RouteFollow`:

- a fixed pitch of 65°;
- the camera's center is the drone, and a top padding of `2 * riderBelowCenter * height` with `riderBelowCenter` 0.2 places it below the middle. This replaces `lookAhead`, which moved the center along the heading by a distance in pixels that is only right from straight above;
- `centerAltitude`, the route's elevation at the drone, smoothed with the Gaussian that smooths the drone's position;
- the bearing is the heading; the camera's zoom is a MapLibre zoom, which is the `flutter_map` zoom minus 1.

The path, speed, drift and smoothing constants are equal in both, and stay. `followZoom` stays 16 as a `flutter_map` zoom (MapLibre 15), and `streetZoom` 14 (MapLibre 13), so the ground speed and the scale at the camera's center are unchanged.

We don't port `forDuration`, `courseSmoothing`, `turnRate`, `timeAtDistance`, `gradeAt`, `roadBearingAt` and the elevation getters, which serve the app's forecast panel and tuning page, nor the `PitchController`.

`FlyoverCamera` becomes a `MapigradeCamera` with center, `centerAltitude`, zoom, bearing, pitch and padding set. `flyover.dart` keeps `Epsg3857` from `flutter_map` for the Mercator projection and replaces `MapCamera` and `CameraFit` (used for the viewport size and the zoom dip of a move) with its own computation from the viewport size, so that the file depends on `flutter_map` only for the projection.

### D384: the other segments interpolate pitch, padding and altitude

A hold is north up at pitch 0 with no padding, with `centerAltitude` the route's elevation at that end. `turnToRoute` and `turnToNorth` interpolate every field between the hold's camera and the follow's first or last camera, with the easing they have. `toNextStart` keeps pitch 0 and interpolates the altitude linearly.

Alternative: pitch 65° during the holds. The bubble and the pin are read best from above, and the tilt during the turn shows the terrain rising. Rejected.

### D385: the stage data has elevations, from Mapterhorn's tiles

`tool/route_stages.dart` adds an elevation in metres as the third number of each position, which is GeoJSON's place for it. It reads the elevation from Mapterhorn's tiles at zoom 12 (about 14 m per pixel at the stages' latitudes), with bilinear interpolation, and rounds to 0.1 m. `Stage.route` becomes a list of points with an elevation. The script needs a decoder for the tiles' image format; add it as a dev dependency of the demo, and state the tile URL and encoding in the script from Mapterhorn's documentation.

The line is simplified in three dimensions, with an elevation difference counted twice, so that it keeps the route's elevation to 5 m. `Stage` has the elevations in a list parallel to `route`.

With elevations in the asset, the camera that the flyover computes is a function of the stage data and is smooth.

Result of the spike (task 1.2, macOS, 2026-12-05): the map doesn't keep the `centerAltitude` that a `jumpTo` sends while the style has terrain. The camera it displays has the elevation of its own terrain at the center: with the route's altitude sent, the displayed altitude differed from it by 14 m on average and at most 62 m on the Ventoux climb, and with 0 sent the displayed altitude was the same terrain elevation. The displayed altitude changed by at most 6 m from one frame to the next (99th percentile 4 m), which is at most 4 logical pixels at this zoom, and the view was steady at 65°. So the sent altitude only starts the camera near the ground, and the height of the displayed camera follows the map's terrain under the drone. The pitch of 65° of D383 stands. An API that keeps the sent altitude would need a change to `mapigrade`, which is out of scope.

Alternative: no `centerAltitude`, so that MapLibre keeps the center on the terrain it has loaded. The camera's height then follows the unsmoothed terrain and changes when a tile loads. Rejected.

Alternative: query the elevation from the map at run time. `mapigrade` has no such API, and the result would depend on loaded tiles. Rejected.

### D386: one function adds terrain and hillshade to any demo style

`fetchTerrainStyle` moves to `lib/src/common/` and takes a `DemoStyle` and an exaggeration. It inserts the hillshade layer before the first layer whose ID starts with `building`; without one, before the first `symbol` layer; without one, at the end. The flyover uses an exaggeration of 1, so that the map's ground and `centerAltitude` agree; the Terrain screen keeps 1.3.

The flyover screen fetches the style when it opens and on each choice of a style, and gives the map `StyleSource.json`. While a fetch runs, the map keeps the previous style. A failed fetch is shown as the map's failures are, and in the recording mode it ends the demo as a map failure does.

Alternative: one fixed style on the flyover screen. The style picker is a feature of the screen, and the four styles are the ones the README names. Rejected.

### D387: overlays with `MapigradePolylineLayer` and `MapigradeMarkers`

- Routes: one `MapigradePolylineLayer` with the colors and widths of today. The map draws it on the terrain, and terrain in front of it hides it.
- Pins and bubbles: `MapigradeMarkers`, upright, with the bottom center on the coordinate, not scaled with perspective.
- Rider: one `MapigradeMarker` in its own `MapigradeMarkers`, rebuilt from the player's `ValueListenable`.

Markers aren't hidden by terrain (`packages/mapigrade/README.md`, limitations), so a far pin shows through a mountain at 65°. We accept it.

The `flutter_map` overlays (`stageLayers`) stay for the screenshot scene (D390), without `riderLayer`.

### D388: the player sends one `jumpTo` at a time, and stops on a gesture

On each tick `FlyoverPlayer` calls `MapigradeCameraController.jumpTo`, which it gets as a function so that its tests need no map, with the flyover's camera at the time since the start, unless the previous `jumpTo` hasn't completed; then it skips the tick. The camera at a time doesn't depend on which ticks were skipped.

The screen stops the player when `cameraChanges` reports a change with `CameraChangeSource.gesture`, and on a pointer down or a scroll on the map through a `Listener`, so that a touch that doesn't move the camera also stops it. A resize doesn't stop it.

The screen's readout and the recording's rest detection read `cameraChanges` and `MapigradeMetrics` as before.

### D389: the recording mode's window opens on the display with the highest pixel ratio

`MainFlutterWindow.swift` places the recording mode's window on the display with the highest `backingScaleFactor`, as it does for the screenshot mode. On a MacBook with an external display of pixel ratio 1 that is the built-in display, where the capture is 2560 × 1440 pixels, twice the video's size in each direction. David asked for it on 2026-12-05.

We planned a start option for the recording (a stage, and a distance along its route) to compare stage 9 with the Ventoux climb of stage 7. David chose stage 9 before the comparison, so we removed the option.

### D390: the `flyover` screenshot scene gets its own widget

`readme-screenshots` shows the `flyover` scene in `flutter_mapigrade`'s README as a `MapigradeLayer` screenshot. The scene becomes a widget in `lib/src/screenshot/`, a `FlutterMap` with `MapigradeLayer` and `stageLayers` at the scene's camera, as `PitchedPolylinesScene` is the `MapigradeMap` scene of the Polylines showcase. `FlyoverScreen` loses its `screenshot` parameter. The image stays as it is.

## Risks / Trade-offs

- [At 65° the far ground is drawn at lower zooms and more tiles are in view, so a frame costs more] → Measured on macOS on 2026-12-05 (MacBook built-in display at 120 Hz, window of 1280 × 720 points at pixel ratio 2, release build, the whole flyover of 430 s without a warm-up pass): while following a route at 65° the map displayed a median of 112 frames per second, with a median render time of 6.5 ms per frame and a maximum of 11.7 ms in a second. The lowest second was 76 frames per second, 12 s into stage 9 over Nice while tiles loaded; every other second was above 92. The iPhone 13 and the Pixel 4a (5G) weren't measured: David skipped those runs for this change. If a device can't keep its rate, lower the pitch constant.
- [A ridge between the camera and the rider hides the road, most likely in Ventoux's hairpins] → The rider's marker stays visible. If the recording looks wrong, lower the fixed pitch; no adjustment per frame.
- [The video has more detail per frame and may exceed 10,000,000 bytes] → The script already tries lower qualities and fails with the sizes.
- [The route is drawn below the style's labels and 3D buildings, so buildings hide parts of it in Nice] → Accepted; the rider's marker shows where the route is.
- [The elevation tiles and the route can disagree by a few metres, so `centerAltitude` differs from the drawn ground] → The altitude is smoothed and only sets the height of the camera's center; a few metres aren't visible at this zoom.
- [The hillshade's place in a style we don't control can change when the style changes] → The fallback order of D386, and a test of the function with each style's layer IDs as fixtures.
- [`readme-screenshots` isn't archived] → Archive it first; this change's deltas are written against the main spec and don't modify the requirements that it modifies.
