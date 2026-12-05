## Context

See proposal.md for the motivation. Paths are relative to `packages/demo/` unless they start with `packages/`.

The demo has a recording mode (`lib/src/flyover/recording.dart`, `Recording`): an environment variable selects it in `main`, `MainFlutterWindow.swift` gives the window a fixed content size without a title bar, `FlyoverScreen(recording:)` hides the control that goes back, and `Recording.ready` waits until a `MapigradeMetrics` reports no rendered frame for 1 s. `tool/record_readme.sh` builds the release binary, starts it and reads its standard output. It captures the window with a Swift helper, which needs Screen Recording permission.

The demo's macOS app is sandboxed (`com.apple.security.app-sandbox`), so it can write only inside its container.

Two showcases use `MapigradeMap` (`PitchScreen`, `TerrainScreen`). The flyover, Inspect features and Polylines showcases use `MapigradeLayer` in a `FlutterMap`. Each showcase has a panel of controls above the map.

## Goals / Non-Goals

**Goals:**
- One command makes every screenshot again, with the same size and framing.
- The screenshots of `mapigrade`'s README come from `MapigradeMap`, and those of `flutter_mapigrade`'s README from `MapigradeLayer`.

**Non-Goals:**
- Screenshots in CI. The scenes load tiles from OpenFreeMap and Mapterhorn, and a developer decides when a new image replaces an old one.
- Images that are equal byte for byte between runs. The tiles change.
- Captures from an iPhone or an Android device.
- An animation.

## Decisions

### D375: the demo captures the scene itself with `RepaintBoundary.toImage`

The screenshot mode wraps the scene in a `RepaintBoundary` and calls `toImage(pixelRatio: 2)`. The image contains the map, because the map is a `Texture` in Flutter's scene, which is the first claim of the READMEs. The capture needs no helper process and no Screen Recording permission, and its size doesn't depend on the window.

Alternative: capture the window with `tool/capture_window.swift`, as the recording does. It needs the permission and a window of the exact size on screen. Rejected.

### D376: the scene is laid out at 390 × 844 logical pixels in an `OverflowBox`

390 × 844 is a phone's portrait size, and three portrait images fit in one row of a README. A window of that height doesn't fit on every Mac display, so the mode gives the scene tight constraints of 390 × 844 in an `OverflowBox` and doesn't size the window to it. `toImage` rasterizes the layer tree of the boundary, so the part of the scene outside the window is in the image.

The map renders at the device pixel ratio of its `MediaQuery`. On a display with a ratio of 1 the map's texture would have half the image's resolution, so `ScreenshotHost` gives the scene a `MediaQuery` with a device pixel ratio of 2. The map then renders 780 × 1688 pixels on any display, and Flutter's own drawing is rasterized at the capture's pixel ratio. The first version exited unless the display's ratio was 2, which failed on a Mac whose main display is an external one.

`MainFlutterWindow.swift` makes the window of the screenshot mode not restorable, gives it a content size of 390 × 844 or the visible height of the screen, whichever is smaller, and opens it on the display with the highest pixel ratio, which on a MacBook with an external display is the built-in one.

### D377: the mode writes to the temporary directory and reports the path

The sandbox prevents a write to the repository. The mode writes `Directory.systemTemp/<scene>.png`, which is inside the container, and writes `screenshot <path>` to standard output. The script reads the path and converts the file.

Alternative: remove the sandbox entitlement from the demo. It would change the demo for every user of it. Rejected.

### D378: a `Screenshot` object selects the mode, as `Recording` does

`lib/src/screenshot/screenshot.dart` has `Screenshot.fromEnvironment()`, which returns null without the variable or off macOS and exits for an unknown scene, and `Screenshot.capture(boundaryKey, metrics)`, which waits for the rest, captures, writes and exits. The wait for the rest moves from `Recording.ready` to a function that both modes call.

`DemoApp` shows `ScreenshotHost(scene)` in place of the gallery. `ScreenshotHost` has the `OverflowBox`, the `RepaintBoundary`, and the scene's widget.

### D379: existing showcases get a `screenshot` parameter; `polylines` is a new widget

`PitchScreen`, `TerrainScreen`, `PolylineScreen`, `InspectScreen` and `FlyoverScreen` take an optional `Screenshot`. With it, a screen builds no `Scaffold` app bar and no panel, keeps its map, overlays and attribution, gives the map the `MapigradeMetrics` that the capture reads, passes `onError` to `Screenshot.fail`, and calls `Screenshot.capture` from `onStyleLoaded`. This follows `FlyoverScreen(recording:)`, and keeps the pins, wind arrows and routes in one place.

Without terrain, the Mont Blanc massif of the Pitch and markers showcase drew as flat, pale shapes, and Liberty looked dated in the two `MapigradeMap` scenes that don't need its 3D buildings. The Pitch and markers showcase therefore shows San Francisco Bay, its scene uses VersaTiles Colorful with pins that scale with perspective, and the Terrain showcase uses VersaTiles Colorful. Colorful isn't one of the styles that a screen offers, because the Inspect features showcase patches layers of the OpenMapTiles schema, which Colorful doesn't use.

A showcase's initial camera is chosen for a wide window. `PitchScreen` and `FlyoverScreen` therefore have a second camera for the scene's portrait size. The `flutter_map` scenes show the attribution's entries in place of `RichAttributionWidget`, whose entries are behind a control.

`InspectScreen` with a `Screenshot` selects the feature at a fixed position after the style has loaded, through the code path of a tap, and keeps the feature's properties visible.

The `polylines` scene has no showcase to reuse, because the Polylines showcase uses `flutter_map`. `lib/src/screenshot/pitched_polylines_scene.dart` shows a `MapigradeMap` at a pitch over downtown New York with `demoRoutePolylines` in a `MapigradePolylineLayer`. It isn't in the gallery.

Alternative: separate scene widgets for all six scenes. They would duplicate the showcases' data and marker widgets. Rejected.

### D380: the script writes JPEG files into the packages

pub.dev shows the images that a pubspec lists under `screenshots`, and reads them from the published archive, so the files are in `packages/mapigrade/screenshots/` and `packages/flutter_mapigrade/screenshots/`. Each README refers to the same files by their `raw.githubusercontent.com` URL on `main`, as it does for the logo.

Every `pub get` of an application downloads the archive, so the files are small: the script converts each PNG to JPEG at quality 80 with `sips`, which macOS includes, and fails for a file over 600,000 bytes. At quality 85 the two scenes of downtown New York had 540,000 to 620,000 bytes. A map with labels at that quality shows no artifacts at README size; task 4.2 checks this by eye.

Alternatives:
- PNG files. A 780 × 1688 map is 1 to 2 MB as PNG, so each archive would grow by 3 to 6 MB. Rejected.
- Files in `assets/screenshots/` at the repository root, shown only by the READMEs. pub.dev would then show no screenshots in search results. Rejected.

### D381: the script reuses the structure of `record_readme.sh`

`tool/capture_screenshots.sh` checks for `flutter` and `sips`, builds `flutter build macos --release` once, and for each scene starts the binary with the variable, waits for it with a timeout of 60 s, reads the `screenshot` line, converts the file into a temporary file, checks its pixel size and byte size, and moves it into place. A failed scene leaves the existing file. The table of scenes and target packages is in the script.

## Risks / Trade-offs

- [A tile server is unreachable or slow during a run] → The scene fails after 30 s without the map at rest, the script names it, and the existing image stays.
- [The map counts as at rest before a late tile arrives] → The rest is 1 s without a rendered frame after the style has loaded, as in the recording mode. Task 4.2 checks each image by eye, and a developer runs the scene again.
- [pub.dev rejects a screenshot entry] → Task 3.3 runs `dart pub publish --dry-run` in both packages.
- [The `inspect` scene's fixed position has no feature after a tile update] → The scene fails with a message that names the position, and the position is one constant.

## Open Questions

None.
