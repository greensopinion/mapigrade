# Tasks

## 1. Square scene size

- [x] 1.1 Set `sceneSize` to 480 × 480 (D536), update the size test in `test/screenshot/screenshot_test.dart` to 960 × 960, and give the window of the screenshot mode a content size of 480 × 480 in `MainFlutterWindow.swift`, with its comment. Verify that `flutter test` in `packages/demo` passes and that `MAPIGRADE_DEMO_SCREENSHOT=terrain` writes a PNG of 960 × 960 pixels.
- [x] 1.2 Set `WIDTH` and `HEIGHT` in `tool/capture_screenshots.sh` to 960. Update the "README screenshots" section of `CONTRIBUTING.md`: the size 960 × 960, and four screenshots for `mapigrade` and three for `flutter_mapigrade` in place of "three screenshots" each. Verify that `capture_screenshots.sh terrain` writes `packages/mapigrade/screenshots/terrain.jpg` at 960 × 960 pixels.

## 2. Scenes

- [x] 2.1 Give the `globe` scene a black background (D538). Verify that the `globe` PNG shows the globe on black with the pins on Emporia and on the European places and none on Adelaide, and that the Globe showcase from the gallery keeps the demo's background.
- [x] 2.2 Choose the screenshot cameras of `pitch-and-markers`, `flyover` and `globe` again for the square size (D537), and change their comments from the portrait size to the square size. Verify each PNG by eye: `pitch-and-markers` shows the bay with its pins and wind arrows, `flyover` the route, the pins and the bubble of stage 9, `globe` the places of 2.1.
- [x] 2.3 Capture `terrain`, `polylines`, `layer-polylines` and `inspect` at the square size and check each by eye (D537). Give a scene that loses its subject a camera for the square size, and move `_screenshotTap` or the properties panel of `inspect` if the panel covers the highlighted feature. Verify that `terrain` shows its summit pins, the two New York scenes their routes, and `inspect` a highlighted feature with its properties.

## 3. Package screenshots

- [x] 3.1 Run `packages/demo/tool/capture_screenshots.sh` without arguments. Verify that it writes the seven JPEG files, each 960 × 960 pixels and at most 600,000 bytes.
- [x] 3.2 Look at each of the seven files at full size and scaled to 192 × 192: the map is complete, labels are sharp at full size, no control is in the image, the attribution is readable, and the first screenshot of each package is recognizable at 192 × 192.
- [x] 3.3 List `globe.jpg` first in `packages/mapigrade/pubspec.yaml`, followed by the three files it lists today (D539), with the description of the `globe` image from the README's text alternative. Verify with `dart pub publish --dry-run` in both packages that the archives contain four and three screenshots and that no problem is reported for them.
- [ ] 3.4 Open both READMEs in a Markdown preview. Verify that each shows its screenshots in one row of square images.

## 4. Verification

- [x] 4.1 Run `flutter analyze --fatal-infos` at the repository root and `flutter test` in `packages/demo`. Verify that both pass.
- [x] 4.2 Run `openspec validate square-screenshots` and verify that it reports no error. With `--strict` it fails on the length of the existing requirement "Screenshot mode", which this change modifies but doesn't split.
