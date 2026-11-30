## Why

Since FFI commit `b8074e8`, a style with a `terrain` property draws 3D terrain in `MapigradeMap`, but markers, `MapigradeFrame` and tap coordinates still assume the ground is the Mercator plane at altitude 0, so over terrain markers float or sink and taps resolve to the wrong coordinate. Our applications need markers on the drawn ground.

## What Changes

- Markers sit on the ground that the displayed frame draws. The map thread keeps the coordinates of the markers, converts them to positions with the FFI's projection of each rendered frame's view, and delivers the positions with the frame, so that markers stay aligned with the displayed frame. A marker added or moved before the next frame gets its position from a synchronous internal lookup. Markers that lie on the map (`MarkerAlignment.map`) are placed in the same way and keep their flat orientation.
- `MapigradeFrame`'s conversions use the FFI's projection of the displayed frame's view, so that over terrain a coordinate converts to where the frame draws it and a position converts to the coordinate on the drawn ground. Tap coordinates (`onTap`, `onLongPress`, `onSecondaryTap`) use the same conversion.
- `CameraLimits.maxPitch` defaults to 85 instead of 60. **BREAKING** for applications that rely on the default to keep the pitch at or below 60.
- The demo gets a "Terrain" showcase: a `MapigradeMap` with Mapterhorn's terrain under OpenFreeMap Liberty, its camera over downtown Vancouver, BC, looking north across Burrard Inlet to the North Shore mountains, with markers on the mountains.
- Terrain stays style-only: an application turns it on with the style's `terrain` property, and the package adds no terrain API.

Not in this change: hiding markers behind terrain (the `map-markers` requirement "Hidden markers" keeps "Markers SHALL NOT be hidden behind terrain"); the mln-rs fixes that wait for a newer FFI (the camera kept out of terrain at rest, feature queries that skip features hidden behind the ground, the style-switch defect in `docs/upstream-fixes/mln-rs-stale-data-driven-paint-after-style-load.md`); and frame rates at pitch 85, a risk the user accepted.

## Capabilities

### New Capabilities

### Modified Capabilities

- `map-markers`: "Frame projection" converts on the ground that the frame draws, terrain included, instead of the plane at altitude 0; markers are placed on that ground, including markers that lie on the map.
- `map-widget`: "Camera limits" states the default maximum pitch of 85.
- `map-gestures`: "Taps" gets a scenario for a tap over terrain; the requirement already gives the coordinate on the displayed frame's ground.
- `demo-app`: "Gallery" lists "Terrain"; a new requirement describes the terrain showcase; "Attribution" adds Mapterhorn's attribution for the terrain tiles.

## Impact

- Native core (`packages/mapigrade/src/core/`): a marker registry on the map thread, positions of the registered markers for each rendered frame, the view of each frame that a display slot holds, and synchronous lookups against a frame's view through `mln_map_projection_*`.
- Dart: the texture controller and its bindings, `MapigradeFrame`, `MapigradeMarkers` and the tap path of the gesture adapter in `packages/mapigrade/lib/src/`.
- `CameraLimits` and its API docs; `packages/mapigrade/CHANGELOG.md`.
- `packages/demo/`: the new showcase and one sentence in its `README.md`.
- `docs/limitations.md` and the CHANGELOG entry of update-ffi-b8074e8 state that polylines aren't on the drawn ground; polylines are style layers that the map draws, so this change checks whether mln-rs drapes them and corrects both if it does.
