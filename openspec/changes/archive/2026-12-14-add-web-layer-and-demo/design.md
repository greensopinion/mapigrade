## Context

`MapigradeLayer` follows the `flutter_map` camera with `MapTextureController.setCamera`, predicts the camera by a lead of display refresh intervals (`map-layer` requirement "Camera prediction"), and draws its children at the camera of the displayed map frame. On web, `add-web-map` gives the controller a map on the page thread that renders between Flutter frames into its own canvas element, and `selectNewest` returns the newest frame rendered before the Flutter frame (D454). The demo app uses `MapigradeLayer` on every showcase screen and runs on Android, iOS and macOS. CI runs on GitHub-hosted macOS and Linux runners (`.github/workflows/`).

## Goals / Non-Goals

**Goals:**
- `MapigradeLayer` on desktop Chrome, Safari and Firefox with the behavior of the other platforms.
- The demo on web, as `add-web-map`'s frame-rate threshold allows.
- Web checks in CI that fail when a change breaks the map on web.

**Non-Goals:**
- Publishing the demo for anyone to try (`publish-web-demo`).
- Running CI in Safari or Firefox.

## Decisions

### D461: measure the camera prediction lead on web before choosing its default

On web, the map renders in the same task as the Flutter frame that shows it, so a lead of 1 refresh interval may move the map ahead of `flutter_map`'s overlays. The alignment measurement of the `map-layer` requirement "Alignment measurement" runs in Chrome, Safari and Firefox with leads of 0 and 1, and the layer's default lead on web is the one with the smaller median offset. If it is 0, the layer uses no prediction on web by default and the documentation states it.

Flutter web reports a refresh rate of 60 Hz for every display, so on web the layer measures the refresh interval itself: the median of the last intervals between Flutter frames that built it, leaving out pauses longer than 50 ms. The lead is a number of those intervals.

### D462: run the web checks on a Linux runner in Chrome

CI adds a job on `ubuntu-latest` that runs the Dart unit tests of both packages with `flutter test --platform chrome`, builds the test harness for web, and runs its web integration tests with `flutter drive -d web-server` and ChromeDriver against Chrome with WebGPU off, which gives WebGL2 through SwiftShader. The job fetches the browser modules with `scripts/fetch_web_ffi.sh`. Frame rates aren't checked in CI.

Alternative: a macOS runner with WebGPU. Rejected: macOS runners cost ten times as much, and the checks are functional.

### D463: the demo on web keeps its showcases

The demo's showcases use only the public API, so they build for web unchanged. Where a showcase uses a platform feature that web lacks, such as haptic feedback, it skips that feature on web. The README states how to run the demo on web (`flutter run -d chrome` from `packages/demo`).

## Risks / Trade-offs

- [SwiftShader in CI hides GPU-specific defects] → The manual checks in Safari and Firefox on the Mac stay part of each web change's tasks.
- [Chrome's WebGL2 at pitch 60 misses the display rate (`web-canvas-element-spike`)] → The demo's flyover uses WebGPU in Chrome; the README states the browsers and backends we measured.

## Migration Plan

Applications that read `MapigradeLayer.isSupported` on web to choose another layer get `MapigradeLayer` with a hosted pin. The CHANGELOG states it as **BREAKING**, with the migration: check `kIsWeb` as well to keep the other layer.
