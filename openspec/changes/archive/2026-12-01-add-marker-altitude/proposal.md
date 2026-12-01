## Why

A `MapigradeMarker` is always placed on the drawn ground. An application can't place a widget at a height above a point, such as a cloud or rain icon at the cloud base above a point of a route, so that the widget stays at that height when the map is tilted. `MapigradeFrame.project` already converts a coordinate at an altitude above the drawn ground, but an application that uses it has to place, order, hide and hit-test its widgets itself, and rebuild them for each displayed frame.

## What Changes

- `MapigradeMarker` gets `altitude`, a height in meters above the ground that the displayed frame draws, terrain included, with a default of 0. A marker with an altitude above 0 is placed at the position at which the frame draws the point at that height above its coordinate, as `MapigradeFrame.project` converts it.
- An upright marker stands at that point. A marker with the pitch alignment `map` lies in the horizontal plane at that height.
- The marker's order by distance, its scaling with perspective and its hiding behind the camera or beyond the ground that the frame draws use that point.
- Markers at the default altitude of 0 are placed, ordered and hidden as before.
- Markers above the ground aren't hidden behind terrain, as markers on the ground aren't.

Non-goals:

- A line or other widget that connects a marker to the ground below it. An application can draw one with a second marker at altitude 0.
- An altitude above sea level.
- Hiding markers behind terrain.
- Weather layers that cover an area, drawn by MapLibre or by a painter that receives the displayed frame.
- A demo-app showcase.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-markers`: markers get an altitude above the drawn ground, and the requirements on placement, alignment with the map, size, order and hiding apply at the point at that altitude.

## Impact

- `packages/mapigrade`: `MapigradeMarker` (public API, a new optional constructor parameter, not breaking) and the placement in `RenderMapigradeMarkers`. The native core and the FFI don't change: the map thread keeps delivering positions and elevations of the drawn ground, and Dart adds the altitude.
- `packages/mapigrade/README.md` and `CHANGELOG.md`.
- `packages/flutter_mapigrade` doesn't change.
