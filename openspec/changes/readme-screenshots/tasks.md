## 1. Screenshot mode

- [x] 1.1 Move the wait for the map's rest out of `Recording.ready` into a function that takes a `MapigradeMetrics`, a rest duration and a timeout. Verify that the demo's unit tests pass and that `MAPIGRADE_DEMO_RECORDING_SECONDS=3` still writes `ready`.
- [x] 1.2 Add `Screenshot` (D378): `fromEnvironment` with the six scene names and the errors for an unknown scene and for both variables set, `fail`, and `ready`, which waits for the rest, captures the boundary at pixel ratio 2, writes the PNG to the temporary directory, writes `screenshot <path>` and exits. Verify with unit tests of the scene parsing and of the image size from a boundary of 390 × 844.
- [x] 1.3 Add `ScreenshotHost` (D376) and select it in `DemoApp`. Give the window of the screenshot mode its size in `MainFlutterWindow.swift`. Verify that an unknown scene exits with a non-zero status and lists the scenes, and that the demo without the variable shows the gallery.

## 2. Scenes

- [x] 2.1 Add the `screenshot` parameter to `PitchScreen` and `TerrainScreen` (D379). Verify that `MAPIGRADE_DEMO_SCREENSHOT=pitch-and-markers` and `=terrain` each write a PNG of 780 × 1688 pixels with the map, the markers and the attribution, and no controls.
- [x] 2.2 Add the pitched polylines scene for `polylines`. Verify that its PNG shows the routes below the 3D buildings and the labels.
- [x] 2.3 Add the `screenshot` parameter to `FlyoverScreen` and `PolylineScreen` for `flyover` and `layer-polylines`. Verify both PNG files.
- [x] 2.4 Add the `screenshot` parameter to `InspectScreen` for `inspect`, with the selection at a fixed position. Verify that the PNG shows a highlighted feature and its properties, and that a position without a feature makes the demo exit with a message that names the position.
- [x] 2.5 Verify that a scene whose style URL can't be loaded exits with a non-zero status and writes no `screenshot` line, by running one scene with the network off.

## 3. Script, packages and documents

- [x] 3.1 Add `packages/demo/tool/capture_screenshots.sh` (D380, D381). Verify that it writes the six JPEG files without input, that each is 780 × 1688 pixels and at most 600,000 bytes, that `capture_screenshots.sh terrain` writes one file, and that a failed scene leaves its file unchanged and names the scene.
- [x] 3.2 Add the gallery of three images below "What Mapigrade does" in `packages/mapigrade/README.md` and `packages/flutter_mapigrade/README.md`, each image with a text alternative. Verify that the `mapigrade` README still names neither `flutter_map` nor `flutter_mapigrade`.
- [x] 3.3 List the three screenshots under `screenshots` in each package's `pubspec.yaml`, with descriptions. Verify with `dart pub publish --dry-run` in both packages that the archive contains them and that no problem is reported for them.
- [x] 3.4 Describe the script in `CONTRIBUTING.md` next to the README recording: when to run it and what it needs. State the screenshot mode in `packages/demo/README.md` in one sentence.

## 4. Verification

- [x] 4.1 Run `flutter analyze --fatal-infos` at the repository root and `flutter test` in `packages/demo`. Verify that both pass.
- [x] 4.2 Look at each of the six JPEG files at full size: the map is complete, labels are sharp, no control or app bar is in the image, and the attribution is readable.
- [x] 4.3 Run `openspec validate readme-screenshots --strict` and verify that it passes.
