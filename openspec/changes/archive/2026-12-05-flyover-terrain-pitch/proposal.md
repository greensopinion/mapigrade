## Why

The video in `README.md` is a recording of the demo's flyover, which shows a flat map from straight above because the flyover screen uses `MapigradeLayer` in a `flutter_map` map. The map can draw pitch, 3D terrain and hillshade through `MapigradeMap`, and the first thing a reader of the README sees doesn't show it.

## What Changes

- The flyover screen displays a `MapigradeMap` instead of `MapigradeLayer` in a `flutter_map` map. Its style is the chosen style with Mapterhorn's terrain and a hillshade of the terrain added.
- The flyover follows each route at a pitch of 65°, with the rider below the middle of the viewport and the camera's center at the route's elevation. The holds at a start and a finish stay north up at pitch 0, and the turns between a hold and the route change the pitch gradually.
- The follow camera is the algorithm of the Epic Ride Weather app's route playback (`RouteFollow`), which is the demo's algorithm extended for a pitched map. We don't take its choice of zoom for a target duration, and we don't take its adjustment of the pitch where terrain hides the rider.
- The stage overlays are drawn with `MapigradePolylineLayer` and `MapigradeMarkers`. The route is drawn in the map, on the terrain.
- The stage data has an elevation for each route point, which the script in `packages/demo/tool/` reads from Mapterhorn's elevation tiles.
- The camera readout also shows the bearing and the pitch, and shows the zoom as a MapLibre zoom.
- The recording mode opens its window on the display with the highest pixel ratio. The README's video stays a recording of stage 9 from Nice, made again with the new flyover.
- The `flyover` scene of the screenshot mode stays a `MapigradeLayer` in a `flutter_map` map, because it is a screenshot of `flutter_mapigrade`'s README.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `demo-app`: the requirements "Flyover screen", "Styles", "Stage overlays", "Stage data", "Flyover", "Camera readout" and "Recording mode" change as described above.

## Impact

- `packages/demo/lib/src/flyover/`: the screen, the flyover's camera, the player and the overlays.
- `packages/demo/lib/src/terrain/terrain_screen.dart` and `lib/src/common/`: the code that adds terrain and hillshade to a style moves to a place both screens use.
- `packages/demo/lib/src/screenshot/`: the `flyover` scene gets its own widget, which keeps the `flutter_map` overlays.
- `packages/demo/tool/route_stages.dart` and `assets/tdff_2026.geojson`: elevations. The script gets a dependency that decodes the elevation tiles.
- `packages/demo/macos/Runner/MainFlutterWindow.swift`: the display of the recording mode's window.
- `packages/demo/README.md` and the video in `README.md`.
- No change to the published packages `mapigrade` and `flutter_mapigrade`, and no exported API changes.
- Order: archive `readme-screenshots` before this change, because both change `demo-app` and this change's `flyover` scene depends on its "Screenshot mode" requirement.
