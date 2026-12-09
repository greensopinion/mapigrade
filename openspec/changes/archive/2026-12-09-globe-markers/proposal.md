## Why

An application can already draw a `MapigradeMap` as a globe, by setting the style's `projection` root property to `globe` or `vertical-perspective`. On a globe the markers of `MapigradeMarkers` are wrong: a marker on the far side of the globe is drawn through the planet, and the markers with an altitude above 0 or the pitch alignment `map` are placed with the frame's matrix, which MapLibre Native FFI documents as the Mercator matrix while the frame draws a globe. We want an application to be able to show pins on a globe, and the demo to show it.

## What Changes

- On a frame that draws a globe, alone or blending into Mercator, `MapigradeMarkers` places an upright marker with the altitude 0 where MapLibre's projection of the frame places its coordinate, and hides the marker when the globe hides its coordinate from the camera. A hidden marker stays mounted and receives no hit tests, as other hidden markers do.
- On such a frame, a marker with an altitude other than 0 or with the pitch alignment `map` isn't drawn and receives no hit tests. Perspective scaling draws markers at their child's size, and markers are ordered by list order.
- `MapigradeFrame` gets a `globe` getter that states whether the frame draws a globe, alone or blending into Mercator. On such a frame, `MapigradeFrame`'s conversion of a coordinate with an altitude other than 0 gives no position, and the conversion of a coordinate that the globe hides gives no position.
- The `mapigrade` CHANGELOG states the limitations above. The `flutter_mapigrade` CHANGELOG states, as a known limitation, that `MapigradeLayer` doesn't support a style whose projection draws a globe: the `flutter_map` camera and the children of the layer use Mercator.
- The demo gets a "Globe" showcase: a `MapigradeMap` drawn as a globe with six pins at places of top women's cycling races (Santos Tour Down Under in Adelaide, UAE Tour Women in Abu Dhabi, Paris-Roubaix Femmes in Roubaix, Strade Bianche Donne in Siena, La Vuelta Femenina in Madrid, and Unbound Gravel in Emporia, Kansas), a switch between the projections `globe` and `vertical-perspective`, and a tap on a pin that shows the race's name.
- The demo's screenshot mode gets a `globe` scene, and the `mapigrade` README shows its screenshot as a fourth image next to the other three.

No change breaks existing applications: a map drawn with the Mercator projection behaves as before.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-markers`: the requirement "Frame projection" gets the `globe` getter and the conversions on a globe; a new requirement "Markers on a globe" defines which markers are drawn on a globe, where, and when they are hidden.
- `demo-app`: the requirement "Gallery" lists the "Globe" showcase, and lists the existing "Style overlay" showcase that its list omits; a new requirement "Globe" defines the showcase; the requirements "Screenshot mode" and "README screenshots" add the `globe` scene and its screenshot in the `mapigrade` README.

## Impact

- `packages/mapigrade/src/core/frame_ground.h` and the C API of `map_texture`: the occlusion test with `mln_map_projection_is_location_occluded()`, and the frame's `globe` flag passed to Dart.
- `packages/mapigrade/lib/src/map/`: `MapigradeFrame`, the marker layout and hit testing.
- `packages/demo/`: the Globe screen, the gallery entry, the `globe` screenshot scene and the README.
- `packages/mapigrade/README.md` and `packages/mapigrade/screenshots/globe.jpg`.
- `README.md`, section "Choosing a package": the features that only `MapigradeMap` has, the globe among them.
- The CHANGELOGs of `mapigrade` and `flutter_mapigrade`.
- No new exported name, so the export lists of the package-api requirement "Exported names" don't change. The pinned MapLibre Native FFI build (`maplibre-native-ffi-6d1a5ed`) has every call this change needs.
