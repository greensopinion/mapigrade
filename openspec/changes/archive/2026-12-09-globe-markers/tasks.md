Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root, and `packages/demo/`, `packages/flutter_mapigrade/` and `packages/test_harness/`. Work on a branch `globe-markers` from `origin/main`. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **Dart checks**: `flutter analyze --fatal-infos` and `flutter test` pass in `packages/mapigrade` and `packages/demo`.
- **Device runs**: macOS, the iPhone 13 and an Android device or emulator, one background command per device, as CONTRIBUTING.md describes. Close the apps afterwards.

## 1. FFI behavior on a globe (designs D434 and D436)

- [x] 1.1 With a temporary native test or integration test on macOS, draw a map with the projection `vertical-perspective` at zoom 1, and record what `mln_map_projection_lat_lng_for_pixel()` returns for a position outside the drawn globe, and what `mln_map_projection_is_location_occluded()` returns for Madrid and Adelaide with the camera over Europe. Remove the test. If the FFI returns an error for the outside position, update design D436 to drop the round-trip check. If occlusion doesn't report Adelaide as occluded, stop and tell the user.

## 2. Native: occlusion and the globe flag (designs D433, D434 and D436)

- [x] 2.1 Add `mln_map_projection_is_location_occluded` to `test/native/core/fake_projection.h`, and tests to `test/native/core/frame_ground_test.cpp` for:
  - NaN positions of occluded markers in `Record` and `Project`;
  - no occlusion call for a Mercator view;
  - the off-globe check of `Unproject`, if design D436 keeps it.

  Verify that the tests fail.
- [x] 2.2 Implement designs D434 and D436 in `src/core/frame_ground.h`. Verify that the tests of task 2.1 and the core checks pass.
- [x] 2.3 Add `globe` to `map_texture_frame_view` in `src/core/map_texture_api.h`, fill it from `FrameProjection::globe`, and add it to `bindings.dart`, `FrameView` in `lib/src/texture/map_texture_controller.dart` and `map_texture_controller_ffi.dart`. Verify with a core test that the view reports the projection's `globe`, and that the Dart checks pass.

## 3. Dart: frame and markers (designs D433, D435 and D437)

- [x] 3.1 Add `MapigradeFrame.globe`, with an API doc that states the conversions on a globe as the spec's requirement "Frame projection" describes, the `globe` parameter of `forTesting`, and `globe` in `==`. Add the globe branch of `project` and `unproject` (design D435). Add unit tests for the conversions on a globe with a fake ground, including NaN positions, a non-zero altitude, and a frame without a map. Verify that the Dart checks pass.
- [x] 3.2 Add the globe branch of the marker layout in `lib/src/map/markers.dart` (design D437). Add unit tests to `test/map/markers_test.dart` for:
  - a placed upright marker;
  - an occluded marker that stays mounted and gets no hit tests;
  - markers with an altitude or the pitch alignment `map` that aren't drawn;
  - scale 1 with perspective scaling on;
  - list order;
  - a Mercator frame placed as before.

  Verify that the Dart checks pass.
- [x] 3.3 Add integration tests in a new file, `packages/test_harness/integration_test/globe_test.dart`, so that the shards of `mapigrade_map_test.dart` stay balanced, for the spec's globe scenarios of "Frame projection" and "Markers on a globe": `globe` with `vertical-perspective`, `mercator` and `globe` at zoom 11.5; Madrid and Adelaide over Europe; altitude; the position outside the globe; the round trip; the far-side marker keeping its `State`; and the hand-over from zoom 10 to 13. Verify that they pass on macOS, the iPhone 13 and Android.

## 4. Demo (design D438)

- [x] 4.1 Add `packages/demo/lib/src/globe/globe_screen.dart` and the "Globe" entry at the end of the gallery in `packages/demo/lib/main.dart`, as the spec's requirement "Globe" describes. Add a widget test in `packages/demo/test/` that the gallery lists the seven showcases in order. Verify that the Dart checks pass.
- [x] 4.2 Run the demo on macOS (the user accepted macOS alone), the iPhone 13 and Android, and verify the scenarios of the spec's requirement "Globe" by hand, including drags, pinches and rotations on the globe. Report any gesture defect on a globe to the user as a possible FFI or mln-rs defect, without filing it.
- [x] 4.3 Add one short sentence for the Globe showcase to "What it shows" in `packages/demo/README.md`.

## 5. README screenshot (design D439)

- [x] 5.1 Add the `globe` scene: `Scene.globe`, the Globe screen's screenshot mode (no panel, the scene's camera, the projection set in `prepare`), the host's case, and the scene in `tool/capture_screenshots.sh` for `mapigrade`. Update the demo's README section "Screenshot mode" and the demo tests that list the scenes. Verify that the Dart checks pass.
- [x] 5.2 Run `packages/demo/tool/capture_screenshots.sh globe`, and verify that `packages/mapigrade/screenshots/globe.jpg` is 780 × 1688 pixels, at most 600,000 bytes, and shows the pins on Emporia and the European places and no pin on Adelaide.
- [x] 5.3 Add the image to the row in `packages/mapigrade/README.md`, with a text alternative, and set the four images to 23% width.

## 6. Finish

- [x] 6.1 Add entries under "Unreleased", following `~/.claude/rules/changelog-entries.md`:
  - in `CHANGELOG.md` of `mapigrade`: `MapigradeFrame.globe`, markers on a globe, and the known limitation that markers with an altitude or the pitch alignment `map` aren't drawn on a globe;
  - in `packages/flutter_mapigrade/CHANGELOG.md`: the known limitation that `MapigradeLayer` doesn't support a style whose projection draws a globe.

  Verify that the `mapigrade` entries don't name `flutter_map`, `flutter_mapigrade` or `MapigradeLayer`.
- [x] 6.2 Update `docs/architecture.md` where it describes the marker positions and the frame's matrix, with the globe branch and the NaN positions. Verify that no statement in `docs/` says that the frame's matrix places every marker.
- [x] 6.3 Run `openspec validate globe-markers --strict` and verify that it passes.
