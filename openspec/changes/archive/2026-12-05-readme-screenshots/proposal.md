## Why

The READMEs of `mapigrade` and `flutter_mapigrade` state what the packages do but show nothing. A developer who chooses a map library on pub.dev looks at screenshots first, on the package page and in the search results. The repository has no screenshots, and no way to make them again when a style or the renderer changes.

## What Changes

- The demo gets a screenshot mode on macOS. An environment variable names a scene; the demo shows that scene alone, waits until the map is at rest, captures it with `RepaintBoundary.toImage`, writes a PNG and exits.
- Six scenes, three for each package:
  - for `mapigrade`, with `MapigradeMap`: `pitch-and-markers` (San Francisco Bay with pins and wind arrows), `terrain` (Vancouver and the North Shore mountains with summit pins), and `polylines` (routes through downtown New York below the 3D buildings and the labels, at a pitch);
  - for `flutter_mapigrade`, with `MapigradeLayer`: `flyover` (a stage of the Tour de France Femmes with its route and pins), `layer-polylines` (the routes of the Polylines showcase below the labels), and `inspect` (a highlighted feature with its properties).
- The Pitch and markers showcase shows San Francisco Bay in place of the Mont Blanc massif, and the Terrain showcase uses the VersaTiles Colorful style in place of OpenFreeMap Liberty.
- A script, `packages/demo/tool/capture_screenshots.sh`, builds the demo, runs each scene and writes one JPEG per scene into the package that shows it.
- Each README shows its three screenshots below "What Mapigrade does", and each `pubspec.yaml` lists them under `screenshots`, so that pub.dev shows them.
- `CONTRIBUTING.md` describes when and how to make the screenshots again.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `demo-app`: adds the screenshot mode and the script that makes the README screenshots.
- `package-distribution`: adds the screenshots that each published package contains and lists.

## Impact

- `packages/demo/lib/`: a screenshot mode next to the recording mode, three new scenes, and an option on four showcase screens that hides their controls.
- `packages/demo/macos/Runner/MainFlutterWindow.swift`: the window of the screenshot mode.
- `packages/demo/tool/capture_screenshots.sh`: new.
- `packages/mapigrade/screenshots/` and `packages/flutter_mapigrade/screenshots/`: three JPEG files each, which the published archives contain. Each archive grows by the size of its three files, at most 1.8 MB.
- `packages/*/pubspec.yaml`, `packages/*/README.md`, `CONTRIBUTING.md`.
- No change to the API of either package.
