## Why

mapigrade has no map on web: `MapTextureController.create` throws there, because `dart:ffi` doesn't exist on web. mln-rs now builds for the browser, and MapLibre Native FFI ships its C API as a browser package that JavaScript calls. We want the full `MapigradeMap` on web. Before we design it, we need to know whether the map can run on the page thread, beside Flutter, at an acceptable frame rate.

## What Changes

- A throwaway Flutter web app on an experiment branch. It renders the map on the page thread through the FFI's browser package, passes each map frame to Flutter as a `ui.Image`, and draws a few markers at that frame's camera.
- Measurements of the app in Chrome, Safari and Firefox on the Mac, and, if it's easy, in Safari on the iPhone 13 and Chrome on the Pixel 4a.
- A recorded result: whether running the map on the page thread passes the threshold in design.md. If it fails, the next step is a spike that runs the map in a Web Worker.
- No change to mapigrade's packages, public API or specs. The spike's code is not merged.

## Capabilities

### New Capabilities

None. The spike adds no requirements.

### Modified Capabilities

None.

## Impact

- New code only on the experiment branch: a Flutter web app and a small JavaScript driver.
- Local builds of the FFI's browser package from the FFI checkout.
- The result decides the thread design of a later change that adds web to mapigrade. That change may break the API: calls that are synchronous today may become asynchronous.
