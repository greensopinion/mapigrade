## Context

See proposal.md for the motivation.

- After each rendered frame, the map thread converts the coordinates of the markers with the FFI's projection of the frame's view and reads the drawn ground's elevation at each coordinate. Dart reads the x, y and elevation of each marker by frame ID, and uses a synchronous lookup for a marker that the frame has no position for (D261, D262, D265 of terrain-markers).
- `_placeMarker` in `markers.dart` computes the clip coordinates of the coordinate at the drawn ground's elevation. That clip position decides whether the marker is between the near and far planes, its distance for the order, and its scale with perspective. An upright marker is drawn at the x and y that the map thread delivered, and a marker with the pitch alignment `map` is drawn with a transform of the horizontal plane at the elevation (D264).
- `MapigradeFrame.project(coordinate, altitude:)` adds the altitude to the drawn ground's elevation and converts with the frame's matrix (D263).

## Goals / Non-Goals

**Goals:**
- Raised markers agree with `MapigradeFrame.project` at the same coordinate and altitude, within 1 logical pixel, on Android, iOS and macOS.
- Markers at altitude 0 keep their current code path and accuracy.

**Non-Goals:**
- Changes to the native core or the FFI.

## Decisions

### D279. The altitude is above the drawn ground

`MapigradeMarker.altitude` is in meters above the ground that the displayed frame draws, terrain included, as the altitude of `MapigradeFrame.project` is (D263). An application then places a widget at a height above the ground without knowing the ground's elevation, which mapigrade has no public API for. Reports of the cloud base give it as a height above the ground.

Alternative: altitude above sea level. The application would need the drawn ground's elevation to place a marker above the ground, and the drawn elevation changes with the loaded DEM tiles and the exaggeration.

### D280. Dart adds the altitude; the map thread keeps delivering positions on the ground

The map thread keeps converting coordinates only. For a marker with an altitude other than 0, `_placeMarker` computes the clip coordinates at the drawn ground's elevation plus the altitude, and an upright marker is drawn at the position of that clip, as `MapigradeFrame.project` computes it. A marker with the altitude 0 keeps using the x and y that the map thread delivered. Changing a marker's altitude doesn't change the list of coordinates that Dart sends to the map thread, so it doesn't send the list again.

Alternative: send the altitudes to the map thread and convert the points there. The FFI's projection converts coordinates on the drawn ground only, so the map thread would also use the frame's matrix, and the list sent to the map thread would change with each change of an altitude.

### D281. The marker's point decides depth, order and scale

The clip coordinates at the marker's point replace those at the ground in every use: the check between the near and far planes, the distance for the order, the scale of `scaleWithPerspective`, and the height of the horizontal plane of a marker with the pitch alignment `map`. A raised marker is then ordered and scaled as a widget at that point in space, and is hidden by where that point is.

Alternative: keep these at the ground and only move the drawn position up. Two raised markers would then be ordered and scaled by points that aren't where they are drawn.

### D282. The constructor asserts a finite altitude with comparisons

`MapigradeMarker` has a `const` constructor, and `double.isFinite` isn't a constant expression, so the assertion is `altitude > -double.infinity && altitude < double.infinity`, which also fails for NaN. Negative altitudes are allowed, as they are in `MapigradeFrame.project`.

## Risks / Trade-offs

- [A raised marker's position comes from the frame's matrix and the elevation that the map thread read, not from the FFI's projection of the point. If the elevation differs from the drawn ground, for example with an exaggeration, the marker is offset] → `MapigradeFrame.project` with an altitude already depends on this. An integration test in the terrain style, with its exaggeration, checks that a marker at the summit with the altitude 1, which is placed with the matrix, is within 1 logical pixel of a marker at the summit with the altitude 0, which is placed at the position that the map thread delivered.
- [Raised markers aren't hidden behind terrain, so a marker above a valley can be drawn in front of a ridge that hides the valley] → Accepted. The proposal excludes hiding behind terrain.
