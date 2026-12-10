## Why

The page-thread spike (`web-page-thread-spike`, results.md) showed that a map on the page thread passes our threshold in Chrome but fails in Safari and Firefox. Both failures come from passing each map frame to Flutter as an `ImageBitmap`: CanvasKit's upload of the bitmap in Safari, and `transferToImageBitmap` on the page thread in Firefox. Presenting the map in a canvas element of its own removes both costs. Before the change that adds web to mapigrade, we need to know whether it passes the threshold in all three browsers, and whether Flutter can still draw overlays at the camera of the displayed map frame.

## What Changes

- The page-thread spike's app, on its experiment branch, gets a second way to present the map: the render session draws into an `HTMLCanvasElement` that Flutter shows with `HtmlElementView`, and Flutter draws the markers above it.
- A measurement of how far Flutter's markers are from the map's own markers on screen during the pan.
- Measurements in Chrome, Safari and Firefox on the Mac, and in Safari on the iPhone 13 if it's easy.
- A recorded result: whether the canvas element passes the threshold and keeps the markers aligned, and the next step.
- No change to mapigrade's packages, public API or specs. The spike's code is not merged.

## Capabilities

### New Capabilities

None. The spike adds no requirements.

### Modified Capabilities

None.

## Impact

- New code only on the experiment branch `experiment-web-page-thread-spike`: the driver and the Flutter web app in `web_spike/`, and a script that measures marker offsets in a screen recording.
- The result decides how the later change that adds web to mapigrade presents the map.
