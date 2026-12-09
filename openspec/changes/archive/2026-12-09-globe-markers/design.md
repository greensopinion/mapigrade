## Context

See proposal.md for the motivation and specs/ for the behavior.

The marker layout and `MapigradeFrame` use two sources of positions:

```
 coordinate
     |
     +-- FrameGround (native, per kept frame) --> mln_map_projection of the frame's mln_map_view
     |     marker lists: x, y, elevation per marker     (follows the style's projection, globe included)
     |     Project / Unproject for one coordinate or position
     |
     +-- frame matrix (Dart) --------------------> mln_frame_projection.matrix
           altitude != 0, pitch alignment `map`,          (Mercator, also while the frame
           perspective scale, depth order,                 draws a globe)
           withinDepth / clip.w > 0 tests
```

`FrameGround` keeps an `mln_map_view` per frame, and that view includes the style's projection definition, so its positions are right on a globe. The matrix is not: the FFI documents that while `mln_frame_projection.globe` is true, `matrix` is the Mercator matrix and doesn't place points on the globe. Native code copies `globe` into `FrameProjection` (`buffer_state.h`), but doesn't pass it to Dart.

Two Mercator tests also apply to markers that are placed through `FrameGround`: `MapigradeFrame.project` returns null unless the matrix gives `clip.w > 0`, and the marker layout drops a marker that fails `withinDepth(clip)`. On a globe both tests can hide a visible marker or show a hidden one.

The pinned FFI build (`maplibre-native-ffi-6d1a5ed`) has `mln_map_projection_is_location_occluded()`, and its `mln_map_projection_create()` accepts globe views.

## Goals / Non-Goals

**Goals:**
- No matrix result decides anything about a marker or a conversion on a frame whose `globe` is true.
- Mercator frames take exactly the code paths they take today.

**Non-Goals:**
- A globe transform in Dart or in the FFI. A later change that adds one can replace the rule that markers with an altitude or the pitch alignment `map` aren't drawn on a globe.
- `MapigradeLayer` on a globe.
- `mln_map_set_globe_free_bearing_enabled()`: the default, which keeps the bearing during drags, is what the demo needs.

## Decisions

### D433: The frame's `globe` flag decides, not the style's projection

The conversions and the marker layout branch on `mln_frame_projection.globe` of the displayed frame, passed to Dart with the frame's matrix and clip depth range, and exposed as `MapigradeFrame.globe`. `globe` is true in the frames that MapLibre blends from the globe into Mercator between zoom 11 and 12, so the blend frames get the globe rules, under which the matrix is never used.

Alternative: read the style's `projection` root property in Dart. Rejected: the property doesn't say whether a given frame drew a globe (the `globe` type draws Mercator above zoom 12), and it changes asynchronously to the displayed frame.

`MapigradeFrame.==` already compares the matrix; it also compares `globe`. `MapigradeFrame.forTesting` gets a `globe` parameter, default false.

### D434: Occlusion in `FrameGround`, as NaN positions

`FrameGround` calls `mln_map_projection_is_location_occluded()` for each marker in `Record` and in `Project`, only when the view's projection definition isn't Mercator in both `from` and `to`. For an occluded coordinate it writes NaN as x and y, with the elevation as usual. The marker list keeps three doubles per marker, and the C API of `map_texture_frame_project` keeps its signature.

Alternatives: a fourth double per marker, or an `out_occluded` parameter. Rejected: they change the stride of the marker positions and the C API for a state that "no position" already represents, which is what Dart does with it.

### D435: Globe branch in `MapigradeFrame`

With `globe` true:
- `project(coordinate, altitude: 0)` returns the `FrameGround` position, or null when it is NaN or `FrameGround` gives none. It doesn't compute `clip`.
- `project` with another altitude returns null.
- `unproject(position)` returns `FrameGround.Unproject`'s coordinate, or null. It doesn't fall back to the plane at altitude 0.

A frame without a map (`forTesting`) and with `globe` true converts nothing: every conversion returns null.

### D436: Off-globe positions in `Unproject`

The FFI doesn't document what `mln_map_projection_lat_lng_for_pixel()` returns for a position outside the drawn globe. Task 1.1 found that the pinned build returns `MLN_STATUS_OK` and a coordinate whose position is on the globe's edge: at zoom 1, the corner (2, 2) of a 512 × 512 view gave a coordinate that projects to (127.2, 127.2). A position on the globe gives a coordinate that projects back to the same position. On a globe, `FrameGround::Unproject` therefore projects the coordinate back to a position and returns false when that position is more than 1 logical pixel from the given one.

### D437: Globe branch in the marker layout

In the marker layout (`markers.dart`), with `globe` true, each marker:
- with the pitch alignment `map` or an altitude other than 0 gets no placement;
- whose position is NaN or missing gets no placement;
- otherwise gets the translation to its `FrameGround` position, the rotation by the camera's bearing for the rotation alignment `map`, scale 1, and the anchor offset, as the upright path builds them today.

All placements get the same distance, so the existing sort orders them by index. No `clipOf`, `withinDepth` or `centerW` is computed. The overlap test with the widget (`_overlaps`) stays.

The rotation alignment `map` turns the child by the camera's bearing, which is north at the camera's center only. On a globe, north at a marker far from the center differs from it. We accept this, because an upright pin with the rotation alignment `map` is rare. The spec states it.

### D438: Demo pins at city centers

The Globe screen's pins are at the city centers, not at start or finish lines. At the zooms the screen shows, the difference isn't visible, and a race's start and finish move from year to year.

| Race | Place | Latitude | Longitude |
|---|---|---|---|
| Santos Tour Down Under | Adelaide | -34.9285 | 138.6007 |
| UAE Tour Women | Abu Dhabi | 24.4539 | 54.3773 |
| Paris-Roubaix Femmes | Roubaix | 50.6942 | 3.1746 |
| Strade Bianche Donne | Siena | 43.3188 | 11.3308 |
| La Vuelta Femenina | Madrid | 40.4168 | -3.7038 |
| Unbound Gravel | Emporia | 38.4039 | -96.1817 |

The projection switch calls `MapigradeController.style.setRootProperty('projection', {'type': ...})`, and `onStyleLoaded` sets the chosen type again, as the Terrain screen does for its exaggeration. The "globe" readout reads `MapigradeFrame.globe` in a descendant of the map, so it changes with the displayed frame.

### D439: The globe screenshot scene

The `globe` scene is the Globe screen with a `Screenshot`, as the Pitch and markers and Terrain screens take one. Its camera is centered at 40° N, 24° W at zoom 1, at which the globe is about 326 logical pixels wide in the scene's 390-pixel width. That center lies between Emporia and Abu Dhabi, so that both pins and their labels are inside the scene, and the four European places are between them. The far side has Adelaide. The screen sets the projection in `Screenshot.ready`'s `prepare`, so that the capture waits for the map's rest after the projection changes. The `mapigrade` README shows the four screenshots in one row at 23% width each.

## Risks / Trade-offs

- [The gesture recognizer of the FFI may behave differently on a globe, for example at the poles or when a drag starts outside the globe] → The demo's device runs try drags, pinches and rotations on a globe. A defect there is an FFI or mln-rs report, not part of this change.
- [`is_location_occluded` and the drawn globe may disagree at the globe's edge, so a pin can disappear one frame early or late] → Accepted. The pin's child extends past its coordinate anyway.
- [One more FFI call per marker per frame on a globe] → Only on a globe, and the demo has six markers. Mercator frames make no extra call.
- [A marker that an application gives an altitude disappears on a globe] → The CHANGELOG states it, and `MapigradeFrame.globe` lets the application tell why.

## Migration Plan

None: Mercator behavior doesn't change, and no exported name changes.
