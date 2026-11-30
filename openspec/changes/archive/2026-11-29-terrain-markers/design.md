## Context

See proposal.md for the motivation.

- Each frame that the map renders comes to Dart with the clip matrix that mln-rs drew it with (`map_texture_frame_view.matrix`), and `MapigradeFrame` converts with that matrix in Dart, without waiting for the map (design D241 of add-mapigrade-map). The matrix takes Web Mercator x and y and a height in meters; it knows nothing about terrain.
- `MapigradeMarkers` places each marker in every Flutter frame with `frame.clipOf(coordinate)`, at altitude 0. Tap coordinates come from `MapigradeFrame.unproject`, which meets the plane at altitude 0.
- The FFI's projection of a view (`mln_map_projection_create(map, view, …)`) converts "on the ground that the map drew", terrain included (`pixel_for_lat_lng`, `pixels_for_lat_lngs`, `lat_lng_for_pixel`, `get_terrain_elevation`). It is a snapshot call: it returns synchronously, from any thread.
- Polylines are GeoJSON sources with style layers that the map draws (`polyline_translation.dart`), so mln-rs drapes them like other style layers.
- A spike on 2026-11-29 (profile builds, map at rest at pitch 60 over Zermatt, medians of 20) measured the FFI projection: creating it took 3–19 µs on the iPhone 13 and 2–16 µs on the Mac; 1,000 coordinates with `pixels_for_lat_lngs` took 209–644 µs on the iPhone 13 and 114–191 µs on the Mac; 100 took 65–106 µs and 25–50 µs; creating, converting 1 coordinate and releasing took 3–15 µs on the iPhone 13. The iPhone 13's map thread renders a frame in about 11.3 ms at 60 Hz.

## Goals / Non-Goals

**Goals:**
- Markers, `MapigradeFrame`'s conversions and tap coordinates agree with the ground that the displayed frame draws, terrain included, on Android, iOS and macOS.
- Markers keep their alignment with the displayed frame during camera movement (D241).

**Non-Goals:**
- A public terrain API, occlusion by terrain, terrain for `MapigradeLayer` (whose `flutter_map` camera has no pitch).

## Decisions

### D260. Positions come from mln-rs's projection, not from a model of the ground in Dart

The ground that a frame draws depends on the DEM tiles that are loaded at the moment (coarse at low zoom), the interpolation across the terrain mesh, the style's exaggeration and the projection (mln-rs also draws the globe and registered projections). Dart can't know these, so it can't compute where mln-rs draws a coordinate. mln-rs's projection of the frame's view can, now and after later changes to how mln-rs draws terrain.

Alternative: cache each marker's elevation once from the FFI and project it with the frame's matrix in Dart. The elevation of the drawn ground at a point changes with the loaded DEM tiles and the exaggeration, so the cache would need refreshes that follow mln-rs's internals, and the matrix approach can't follow the globe.

### D261. The map thread keeps the markers and delivers their positions with each frame

Dart sends the map thread the coordinates of the markers of each `MapigradeMarkers` (a replacement of the whole list, in order, when the list changes). After each rendered frame, the map thread creates the projection of the frame's view, converts all marker coordinates with one `pixels_for_lat_lngs` call, also reads the drawn ground's elevation at each coordinate (`get_terrain_elevation`, for markers that lie on the map, D264), and keeps the results with the frame. It keeps the last 8 rendered frames, more than the display slots, keyed by frame ID. Dart reads the positions of the displayed frame by its frame ID with a synchronous call, so the positions that Dart uses belong to the displayed frame, as its camera and matrix do, and the frame events keep their fixed size. Each list carries a version, and the positions of a frame carry the version of the list they were computed from, so Dart can tell positions of an older list. Without terrain the positions equal today's matrix projections.

The spike's cost for 1,000 markers, about 0.6–0.8 ms per frame on the iPhone 13, is about 5% of a 60 Hz frame on the map thread; 100 markers cost about 0.1 ms. A map without markers does no extra work.

Alternatives: add the positions to the frame-ready and frame-displayed events, which would give the events a variable size, with a copy for each event even when no marker needs it; or compute the positions when Dart asks, which moves the cost of the conversion to the UI thread for each Flutter frame.

### D262. The map thread keeps the view of each frame that a slot holds, for synchronous lookups

`MapigradeFrame.project` and `unproject` take any coordinate or position, not only markers. The map thread keeps the `mln_map_view` of the last 8 rendered frames (D261), keyed by frame ID, under a mutex, and the core exports synchronous lookups that create the projection of a frame's view (cached per frame until the slot is reused), convert, and return. `MapigradeFrame` calls them with its frame ID. A lookup for a frame that is no longer kept returns no result, and `MapigradeFrame` then uses the newest kept frame's view; this happens only for a `MapigradeFrame` that is kept beyond its display.

The FFI refuses to write a projection into a variable that holds another handle (`out_handle` requires the null handle, `mln_c/src/handles.rs`), so each create starts from `MLN_HANDLE_NULL`.

### D263. An altitude in `MapigradeFrame.project` is above the drawn ground

`project(coordinate, altitude:)` gives the position of the point `altitude` meters above the drawn ground at the coordinate: the lookup reads the drawn ground's elevation, and the frame's matrix moves the point by `altitude` meters from there. Altitude 0 then means on the ground, with or without terrain, as it does today without terrain.

Alternative: altitude above sea level. A marker at altitude 0 would then be under the ground over terrain, and the application would need the ground's elevation to place anything above it.

### D264. Markers that lie on the map lie in a horizontal plane at the drawn ground's height

A marker with the pitch alignment `map` is drawn in the ground plane through its position. Over terrain, that plane is horizontal at the drawn ground's elevation at the coordinate (D261 delivers it), transformed with the frame's matrix as today. The marker doesn't follow the slope, which would need the terrain's normal at the coordinate.

### D265. A marker that is new or moved gets its position from a synchronous lookup

When the application adds or moves a marker, the next rendered frame brings its position, but while the map is idle no frame comes. `MapigradeMarkers` then uses the lookup of D262 for the displayed frame until a frame with the marker's position arrives. The spike measured 3–15 µs per lookup on the iPhone 13. The lookup is internal; the package's public API doesn't change for it.

### D266. `CameraLimits.maxPitch` defaults to 85

Terrain shows at high pitch, and 85 is the maximum that `CameraLimits` allows. At high pitch the map shows more tiles toward the horizon; the user accepted the risk to frame rates (on the Pixel, pitch 60 already lowered the `MapigradeMap` benchmark to 25–35 frames per second). Applications that want the old behavior pass `CameraLimits(maxPitch: 60)`.

### D267. The terrain showcase builds its style from Liberty

As the inspect screen does, the terrain screen fetches the Liberty style JSON, adds Mapterhorn's `raster-dem` source (`https://tiles.mapterhorn.com/tilejson.json`), a hillshade layer before Liberty's `building` layer, and `terrain` with the exaggeration of mln-rs's "Liberty 3D" example (1.3), and gives the result to `MapigradeMap` as `styleJson`. The camera looks north across Burrard Inlet from downtown Vancouver: center 49.2968, -123.1220, zoom 13.45, bearing 13.1 and pitch 75.9, the view that the user set by gesture on the Mac and read from a temporary camera readout (2026-11-29), so that the North Shore mountains rise close behind the inlet. The pins of the summits outside the first view come into view when the map is panned.

### D268. Polylines: check, then correct the documentation

mln-rs drapes style layers on terrain, so polylines are probably on the drawn ground already, and the update-ffi-b8074e8 change's notes in `docs/limitations.md` and `packages/mapigrade/CHANGELOG.md` would be wrong. A task checks it on screen first and corrects both notes if polylines drape.

## Risks / Trade-offs

- [The cost of `get_terrain_elevation` per marker wasn't measured] → The benchmark task measures the map thread's time per frame with 1,000 markers over terrain on the iPhone 13; if the elevation reads cost too much, they run only for markers that lie on the map.
- [The positions of a frame are computed after the frame renders, before it is ready, so they add to the latency of each frame] → Measured with the `MapigradeMap` benchmark's latency phase, with and without markers.
- [Android: the core is shared, but the Android frame path chooses frames differently (synchronous-frame-choice)] → The integration tests of the new scenarios run on Android too.
- [Snapshot calls from Dart's thread while the map thread renders] → The FFI defines snapshot calls as safe from any thread; `ProjectForTesting` already calls the projection from the caller's thread.
- [A frame's positions and view use memory per slot] → At most 6 slots, and the positions are two doubles and an elevation per marker.
- [The mln-rs fixes for the camera at rest inside terrain and for feature queries behind the ground aren't in the FFI yet] → Not in scope; the change works with the current FFI and gets the fixes with a later pin.
