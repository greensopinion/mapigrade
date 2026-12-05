Paths are relative to `packages/demo/` unless they start with `packages/`. Run the Dart and Flutter tests as CONTRIBUTING.md states.

## 1. Preconditions

- [x] 1.1 Archive the change `readme-screenshots` with its specs synced, and verify that `openspec/specs/demo-app/spec.md` contains the requirement "Screenshot mode"
- [x] 1.2 Spike: on the Terrain screen's map, jump the camera along 2 km of stage 7's climb at pitch 65° and MapLibre zoom 15 with `centerAltitude` set by hand, and record in design.md whether the camera's height is steady and whether the pitch constant of D383 stands; remove the spike's code

## 2. Stage data with elevations

- [x] 2.1 Add to `tool/route_stages.dart` the reading of each route coordinate's elevation from Mapterhorn's tiles (D385), with the decoder as a dev dependency, and verify with a unit test of the tile decoding and the bilinear interpolation on a fixture tile
- [x] 2.2 Run the script and commit `assets/tdff_2026.geojson` with `[lon, lat, elevation]` positions; verify that a second run writes the same file
- [x] 2.3 Parse the elevation in `lib/src/flyover/stages.dart` and verify with `test/flyover/stages_test.dart`: the scenarios "Data file contents" and "Elevations"

## 3. Terrain style

- [x] 3.1 Move `fetchTerrainStyle` to `lib/src/common/`, with a `DemoStyle` and an exaggeration as parameters and the hillshade placement of D386, split so that the function that changes the style's JSON has no network access; verify with unit tests on fixtures with the layer IDs of Liberty, Bright, Positron, the MapLibre demo tiles and Colorful
- [x] 3.2 Use the moved function in `TerrainScreen` and verify that the Terrain screen and the `terrain` screenshot scene show the same map as before

## 4. Flyover camera

- [x] 4.1 Port the follow camera of `RouteFollow` into `_Follow` (D383): pitch, top padding, `centerAltitude`, bearing and MapLibre zoom, without `lookAhead`; verify with tests in `test/flyover/flyover_test.dart` for the pitch, the padding, the smoothed altitude on stage 7 and the unchanged turn-rate and drift limits
- [x] 4.2 Change `FlyoverCamera` to a `MapigradeCamera`, interpolate pitch, padding and altitude in the other segments (D384), and replace `MapCamera` and `CameraFit` in `flyover.dart`; verify with tests for the scenarios "Deterministic camera", "Stage order" and "Pitch during the turns"

## 5. Flyover screen

- [x] 5.1 Change `FlyoverPlayer` to a `MapigradeController`: one `jumpTo` in flight at a time, and stop on a camera change from a gesture (D388); verify with `test/flyover/flyover_player_test.dart`, including a skipped tick while a `jumpTo` is in flight
- [x] 5.2 Draw the stage overlays and the rider with `MapigradePolylineLayer` and `MapigradeMarkers` (D387), and verify with widget tests that the markers of stage 7, the loop stage's single pin and the rider are built
- [ ] 5.3 Change `FlyoverScreen` to a `MapigradeMap` with the style from task 3.1, the style picker, the pointer-down stop, Mapterhorn's attribution, and the readout with bearing and pitch; verify on macOS the scenarios of "Flyover screen", "Styles", "Stage overlays", "Camera readout" and "Stop by touch"
- [x] 5.4 Move the `flyover` screenshot scene to its own `FlutterMap` widget in `lib/src/screenshot/` (D390), remove `riderLayer` and the `screenshot` parameter of `FlyoverScreen`, and verify that `tool/capture_screenshots.sh flyover` writes an image that shows the same scene as `packages/flutter_mapigrade/screenshots/flyover.jpg`; don't commit the new image

## 6. Recording

- [x] 6.1 Open the recording mode's window on the display with the highest pixel ratio (D389) and end the recording when the style can't be fetched; verify that a capture of the window in the recording mode is 2560 × 1440 pixels on a MacBook with an external display
- [x] 6.2 Record with `tool/record_readme.sh`, check the video against the requirement "README recording" with `ffprobe`, view frames of it, and give David the file to upload

## 7. Devices and documents

- [x] 7.1 Play the whole flyover on macOS and record the displayed frame rates in design.md; lower the pitch constant if the Mac can't keep its rate, and update the spec's value with it. David skipped the runs on the iPhone 13 and the Pixel 4a (5G) for this change on 2026-12-05
- [x] 7.2 Update `packages/demo/README.md`: the Flyover entry, and the recording mode; verify that it names no behavior the demo doesn't have
- [x] 7.3 Run the demo's tests and `openspec validate flyover-terrain-pitch --strict`, and verify that both pass
