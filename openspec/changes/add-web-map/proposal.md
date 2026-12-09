## Why

mapigrade has no map on web: `Mapigrade.isSupported` is false there, because `dart:ffi` doesn't exist on web. The spikes `web-page-thread-spike` and `web-canvas-element-spike` showed that a map rendered by the MapLibre Native FFI's browser build on the page thread, into a canvas element of its own, meets our frame-rate threshold in Chrome, Safari and Firefox on the desktop, and keeps Flutter's markers aligned with the map. This change adds web as a platform of `MapigradeMap`.

## What Changes

- Hosted FFI builds also build the FFI's two browser presets (WebGPU and WebGL2) and publish each as an asset with the wasm modules, the bundled TypeScript binding, and their notice files.
- `mapigrade`'s published archive contains the browser modules of its pin as Flutter assets that are bundled only into web builds. A script fetches them from the hosted build; git doesn't track them. With a release pin, which has no browser build, the package has no browser modules and `Mapigrade.isSupported` is false on web.
- On web, `MapigradeMap` shows the map in a canvas element of its own, through a platform view, and draws its children and markers above it at the camera of the displayed map frame. The map runs on the page thread. It uses WebGPU where the browser gives a WebGPU adapter, except in Safari, and WebGL2 otherwise.
- On web, `MapigradeMap` supports the style, the camera model, camera limits, the camera controller and its streams, gestures with mouse, trackpad and touch, taps, markers and children, header rules, `asset://` URLs, metrics, the hidden state and failure reporting.
- On web, `Mapigrade.maximumCacheSizeBytes` has no effect, because the browser's HTTP cache holds the map's resources, and the default `User-Agent` isn't sent, because the browser sets it.
- Known limitation: on a cross-origin isolated page, where Flutter's skwasm renderer draws on a Web Worker, markers and children are one frame behind the map while the camera moves.
- The license registry lists the browser build's notice files on web.
- **BREAKING** for applications that relied on `Mapigrade.isSupported` being false on web to skip the map: with a hosted pin, it is now true in browsers with WebGPU or WebGL2.

Not in this change, and not supported on web until later changes: polylines, style overlays, feature queries, feature state, style properties and attribution (change 2), and `MapigradeLayer` of `flutter_mapigrade`, the demo and CI on web (change 3). We don't publish a release with web support before change 2.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: the map displays through a platform view on web; web joins the supported platforms; display slots, the tile cache size and sleep state their web behavior; new requirements for frame choice and backends on web.
- `map-widget`: `MapigradeMap` works on web, with web's behavior of the default `User-Agent` and of header rules; `Mapigrade.isSupported` on web.
- `map-gestures`: input in a browser.
- `package-distribution`: hosted builds contain the browser presets; the published archive contains the browser modules as web-only assets.
- `third-party-notices`: notice files of the browser build on web.

## Impact

- `packages/mapigrade`: a web implementation of the map controller in Dart over `js_interop`, the web view of the map, the bundled binding and browser modules as assets, the web plugin registration for the notices, and tests that run in Chrome.
- `scripts/`: the hosted build script builds and packages the browser presets; a new script fetches the browser modules of the pin.
- `packages/test_harness`: runs on web for the integration tests and the benchmark.
- Applications that build for web download about 6 MB of wasm for one backend when a map is first created.
