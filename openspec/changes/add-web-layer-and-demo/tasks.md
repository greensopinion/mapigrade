## 1. MapigradeLayer on web

- [x] 1.1 Make `MapigradeLayer` use the web map controller with `setCamera`, the newest rendered frame and the canvas element view on web; verify the scenario "Layer in a browser" with a Chrome integration test
  - Implemented. Chrome tests in `packages/flutter_mapigrade/test/web/layer_test.dart` (`flutter test --platform chrome`) cover the camera, markers within 1 logical pixel of the displayed frame at rest (as a layer after the map and as a child), queries and taps. `map_layer_test` passes with `flutter drive` in headless Chrome (2026-12-09); its pixel and native-hook tests skip on web. Safari and Firefox not checked.
  - In Chrome, `flutter_map` received no taps over the map until the map's platform view was wrapped in `IgnorePointer`. The Chrome widget test doesn't reproduce it, because its pointer events don't go through the page; we checked the fix in the demo.
- [ ] 1.2 Run the alignment measurement in Chrome, Safari and Firefox with leads of 0 and 1, record the results in this change, and set the default lead on web (D461); verify the scenario "Alignment measured on web"
  - 2026-12-10, Chrome 158 on the reference Mac at 120 Hz, `tool/web/align.sh` with `layer=none` and `layer=predict1` (`MapigradeLayer` in a `FlutterMap`, rings in a `MarkerLayer` after the layer, pan at pitch 0 with WebGPU, 500 logical px/s): the first run gave a median offset per frame of 3.84 logical pixels with lead 0 and 3.87 with lead 1. Flutter web reports a refresh rate of 60 Hz for every display, so a lead of 1 extrapolated 16.7 ms, two frames at 120 Hz. A lead of 0.5 gave 0.31. The layer now takes the refresh interval on web from the median interval between the Flutter frames that built it; then lead 0 gives p50/p95 3.85/4.23 and lead 1 gives 0.30/0.92 logical pixels. The default lead on web stays 1. Safari and Firefox are open.
- [x] 1.3 Run the layer's integration tests for polylines, style overlays, queries, the hidden state and failure reporting with `flutter drive -d chrome`; verify that they pass
  - 2026-12-09, headless Chrome 158 with ChromeDriver 158 on the Mac (`flutter drive -d web-server --browser-name=chrome --headless`, one file per call): `map_layer_test`, `polyline_layer_test`, `style_overlay_test` and `feature_query_test` pass. The hidden-state test of the layer uses the native test hooks and skips on web; the Chrome unit tests of `mapigrade` cover the hidden state.
- [x] 1.4 Update the layer's documentation of `isSupported` and the CHANGELOG with the **BREAKING** entry and its migration; verify against the changelog rules

## 2. Demo on web

- [x] 2.1 Add the web target to `packages/demo` and skip platform features that web lacks (D463); verify that `flutter build web` and `flutter build web --wasm` succeed
- [ ] 2.2 Open each showcase in Chrome, Safari and Firefox on the Mac, and record which pass the scenario "Demo in a browser"
  - 2026-12-09, headless Chrome 158 on the Mac with WebGPU, demo built with `--wasm` and without: every showcase displayed its map and overlays (flyover with terrain, route and pins; inspect with a tap that highlighted a road; polylines below the buildings and a mouse drag; style overlay; pitch and markers with a tap; terrain). Safari and Firefox not checked.
- [x] 2.3 Add one sentence on running the demo on web to `packages/demo/README.md`; verify that it states the command and the hosted-pin condition

## 3. CI

- [ ] 3.1 Add the web job on `ubuntu-latest`: fetch the browser modules, run both packages' unit tests with `flutter test --platform chrome`, build the test harness for web, and run its web integration tests with ChromeDriver (D462); verify that the job passes on a pull request
  - 2026-12-10: written as the job `web` of `.github/workflows/tests.yml`: Chrome and ChromeDriver from `browser-actions/setup-chrome`, wrapped with `--enable-unsafe-swiftshader`, then the unit tests of both packages and each integration test file of the test harness. The WebGPU backend test skips without a WebGPU adapter. D462 says WebGPU off, but `--disable-features=WebGPU` in a wrapper had no effect under `flutter test` on the Mac, so the job takes what Chrome gives. Not run: it needs a push, which is public.
- [ ] 3.2 Verify the scenario "Change that breaks the map on web" with a commit on a draft pull request that breaks the style load on web, and drop the commit afterwards
