# Proposal

## Why

pub.dev shows the first screenshot of a package as a 192 × 192 thumbnail and the others in a landscape gallery. The screenshots of `mapigrade` and `flutter_mapigrade` are 780 × 1688, so in both places each image fills less than half the width and the rest is empty. Square images fill the thumbnail and use more of the gallery, and still fit in one row of a README.

## What Changes

- The screenshot mode of the demo lays each scene out at a square size, and the capture script writes square JPEG files for all seven scenes. The same files serve the READMEs and pub.dev.
- The scenes whose cameras were chosen for the portrait size (`pitch-and-markers`, `flyover`, `globe`) get cameras chosen for the square size. The other scenes are checked at the square size and get a camera of their own where the showcase's camera doesn't frame the scene.
- The `globe` scene draws the globe on a black background in place of the demo's light background.
- `mapigrade`'s pubspec lists its four screenshots with `globe` first, so that pub.dev makes the thumbnail from the globe. Today it lists three and leaves out `globe`.
- CONTRIBUTING.md states the new size.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `demo-app`: the requirements "Screenshot mode" and "README screenshots" change the scene size and image size to a square, the `globe` scene gets a black background, and the README row shows square images.
- `package-distribution`: the requirement "Package screenshots" changes from three screenshots per package to the README screenshots of each package, and requires `mapigrade` to list `globe` first.

## Impact

- `packages/demo/lib/src/screenshot/` (scene size), the screens with a screenshot camera, `packages/demo/lib/src/globe/globe_screen.dart` (background), `packages/demo/macos/Runner/MainFlutterWindow.swift` (window size), `packages/demo/test/screenshot/screenshot_test.dart`.
- `packages/demo/tool/capture_screenshots.sh` (size check).
- The seven files in `packages/mapigrade/screenshots/` and `packages/flutter_mapigrade/screenshots/`, `packages/mapigrade/pubspec.yaml`, CONTRIBUTING.md.
- No change to the public API of either package. The next release of each package shows the new images on pub.dev.
