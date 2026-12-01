## 1. API

- [x] 1.1 Add `altitude` (default 0) to `MapigradeMarker` in `packages/mapigrade/lib/src/map/markers.dart`, with API documentation that states it is in meters above the drawn ground, terrain included, and the comparison assertion of D282. Verify with unit tests in `packages/mapigrade/test/map/markers_test.dart` that the default is 0, that a negative altitude is accepted, and that `double.nan`, `double.infinity` and `double.negativeInfinity` fail the assertion ("Altitude that isn't finite").

## 2. Placement

- [x] 2.1 In `_placeMarker`, compute the clip coordinates at the drawn ground's elevation plus the altitude, and use them for the depth check, the distance, the perspective scale and the plane of a marker with the pitch alignment `map` (D281). Draw an upright marker at the position of that clip when the altitude isn't 0, and at the delivered x and y when it is 0 (D280). Verify that the existing tests in `markers_test.dart` pass unchanged ("Default altitude").
- [x] 2.2 Add unit tests to `markers_test.dart` with frames made for tests: a raised upright marker is at `MapigradeFrame.project` of its coordinate and altitude, within 1 logical pixel, and above its ground position under pitch 60 ("Raised pin under pitch"); the corners of a raised marker with the pitch alignment `map` are the projections of the plane at its height ("Raised marker on the map"); a raised marker whose ground position is below the widget and whose point is inside it is painted and hit ("Raised marker visible above an off-screen coordinate"); two raised markers are painted in the order of the distances of their points; perspective scaling uses the point. Verify with `flutter test` in `packages/mapigrade`.

## 3. Integration tests

- [x] 3.1 Add the scenarios "Raised pin over a summit", "Raised marker while the camera moves", "Raised marker added while the map is idle" and "Raised marker behind a ridge" to `packages/test_harness/integration_test/terrain_test.dart`, and the check of the design's first risk: at the summit, a marker with the altitude 1 is within 1 logical pixel of a marker with the altitude 0. Add "Raised pin under pitch" to `packages/test_harness/integration_test/mapigrade_map_test.dart`. Verify that both files pass on macOS.
- [ ] 3.2 (iPhone 13 passed; Pixel skipped by the user) Run both test files on the iPhone 13 (`flutter drive --profile`, one file per run) and on the Pixel, in parallel, and close the test app on each device after its runs. Verify that all tests pass on both devices.

## 4. Documentation

- [x] 4.1 In `packages/mapigrade/README.md`, add one sentence on `altitude` to the paragraph on markers. Verify that the README's marker example still compiles in `api_usage_test.dart`, if the test covers it, and that the sentence uses the README's wording for the drawn ground.
- [x] 4.2 Add an entry under `## Unreleased` at the top of `packages/mapigrade/CHANGELOG.md` (create the heading if it doesn't exist), written for library users: markers can be placed at a height above the ground with `MapigradeMarker.altitude`, for example to keep a widget above a point when the map is tilted. Verify that the entry names only public API.

## 5. Checks

- [x] 5.1 Run `flutter analyze --fatal-infos` at the repository root and `openspec validate add-marker-altitude --strict`. Verify that both report no issues.
