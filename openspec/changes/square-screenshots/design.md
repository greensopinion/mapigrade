# Design

## Context

See proposal.md for the motivation. Paths are relative to `packages/demo/` unless they start with `packages/`.

The screenshot mode of the archived change readme-screenshots (D375 to D381) lays each scene out at `sceneSize`, 390 × 844 logical pixels, in an `OverflowBox` with a device pixel ratio of 2 (`lib/src/screenshot/screenshot.dart`, `screenshot_host.dart`), and captures it with `RepaintBoundary.toImage`. `MainFlutterWindow.swift` gives the window of the screenshot mode a content size of 390 × 844, or less on a short display. `tool/capture_screenshots.sh` checks that each JPEG is `WIDTH` × `HEIGHT`, 780 × 1688, and at most 600,000 bytes. `test/screenshot/screenshot_test.dart` checks that a boundary of `sceneSize` gives a PNG of 780 × 1688 pixels.

Three scenes have a camera for the portrait size: `pitch-and-markers` (`_screenshotCamera` in `lib/src/pitch/pitch_screen.dart`), `flyover` (`_center` and `_zoom` in `lib/src/screenshot/flyover_scene.dart`) and `globe` (`_screenshotCamera` in `lib/src/globe/globe_screen.dart`, D439 of globe-markers). `terrain`, `layer-polylines` and `inspect` use the showcase's camera, `polylines` its own camera. `inspect` selects the feature at the fixed position `_screenshotTap`, (110, 355).

The globe's map draws nothing outside the globe, so the `Scaffold`'s light background shows there.

## Goals / Non-Goals

**Goals:**
- One set of square images serves the READMEs and pub.dev.
- At 192 × 192, the thumbnail of each package shows a recognizable map.

**Non-Goals:**
- A second set of images for pub.dev.
- A black background in the Globe showcase outside the screenshot mode.
- A change to the scenes' content other than the cameras, the `inspect` position and the globe's background.

## Decisions

### D536: the scene is 480 × 480 logical pixels, the image 960 × 960 pixels

`sceneSize` becomes 480 × 480 and the pixel ratio stays 2. The README rows show each image at 23% or 30% of the README's width, and pub.dev's thumbnail at 192 pixels, so the labels and pins must stay large relative to the image. At 480 logical pixels the map shows about as much as the 390 logical pixel width of today's images, and a scene shows the labels and pins at the same size relative to the image width as today. 960 × 960 is 0.92 megapixels, less than the 1.32 megapixels of 780 × 1688, so the scenes of downtown New York, which had about 540,000 bytes, stay below the limit of 600,000 bytes.

Alternatives:
- 600 × 600 logical pixels, 1200 × 1200 pixels. It shows more map at the same label size, so the labels are smaller in the thumbnail and in the README row, and the New York scenes would be near or over the byte limit. Rejected.
- A pixel ratio of 3. It makes the images larger in bytes for the gallery, which shows them at about 600 pixels or less. Rejected.

`MainFlutterWindow.swift` gives the window a content size of 480 × 480; every Mac display is higher than that, so the `min` with the visible height stays only as a guard. The script's `WIDTH` and `HEIGHT` become 960, and the test checks 960 × 960.

### D537: every scene's framing is checked at the square size

The cameras of `pitch-and-markers`, `flyover` and `globe` were chosen to fill a tall frame and are chosen again. The `globe` camera must still show Emporia and the European places and hide Adelaide; at zoom 1 in a 480 wide frame the globe is about as wide as today. The other scenes are captured at the new size and checked by eye; a scene that loses its subject gets a screenshot camera of its own, as D379 of readme-screenshots describes for `PitchScreen`. `_screenshotTap` of `inspect` is inside the 480 × 480 frame, but the properties panel takes a larger part of a square frame than of a tall one; the position or the panel's placement changes if the highlighted feature is covered.

The Colorful style sets the projection `globe`, so below zoom 12 MapLibre draws globe frames, in which the marker layout hides markers with the pitch alignment `map` and draws upright pins at scale 1 (D437 of globe-markers). The camera of `pitch-and-markers` therefore stays at zoom 12 or above; at 11.95 the wind arrows were missing and the pins had one size. `terrain` got a camera of its own, positioned by hand in the 480 × 480 frame of the screenshot mode, because at the showcase's camera the square frame cut off Grouse Mountain and its pin; `inspect` got a center of its own north of the showcase's, so that the feature at `_screenshotTap` is below the panel.

The comments that name the portrait size ("in the portrait size of the screenshot mode") change to the square size.

### D538: the `globe` scene sets a black background

With a `Screenshot`, `GlobeScreen` gives its `Scaffold` the background color black. The map draws nothing outside the globe, so the black shows there, as space does in common globe views, and the globe stands out in the thumbnail. The showcase keeps the demo's background without a `Screenshot`, because its panel and readout are drawn for a light background.

Alternative: set the style's background or the map's clear color. Liberty's background layer is under the globe's land and water, and the map's clear color isn't part of the public API. Rejected.

The attribution entries keep their own light box, so they stay legible on black.

### D539: `mapigrade`'s pubspec lists `globe` first

pub.dev makes the thumbnail from the first screenshot. The globe is one round shape with a few pins, which stays recognizable at 192 pixels; the scenes with streets and labels turn into texture at that size. The pubspec lists `globe.jpg`, `pitch-and-markers.jpg`, `terrain.jpg` and `polylines.jpg`. Today it lists three files and leaves out `globe.jpg`, which the README shows. `flutter_mapigrade` keeps `flyover.jpg` first: its route and pins over terrain are the package's main case.

The README row keeps its order.

## Risks / Trade-offs

- [A scene loses part of its subject in the square frame] → Task 3.2 checks each image by eye at full size and at 192 pixels, and a camera is one constant per scene.
- [The thumbnail of `flutter_mapigrade` is hard to read at 192 pixels] → Task 3.2 checks it; listing another scene first is a one-line change in the pubspec.
- [The images on pub.dev change only with the next release of each package] → None; pub.dev reads the screenshots from the published archive.
