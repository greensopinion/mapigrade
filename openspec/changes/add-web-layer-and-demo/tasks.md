## 1. MapigradeLayer on web

- [ ] 1.1 Make `MapigradeLayer` use the web map controller with `setCamera`, the newest rendered frame and the canvas element view on web; verify the scenario "Layer in a browser" with a Chrome integration test
  - Implemented. Chrome tests in `packages/flutter_mapigrade/test/web/layer_test.dart` (`flutter test --platform chrome`) cover the camera, markers within 1 logical pixel of the displayed frame at rest (as a layer after the map and as a child), queries and taps. Open: the integration test with `flutter drive`, which needs chromedriver; its download was refused in the session of 2026-12-09. Safari and Firefox not checked.
  - In Chrome, `flutter_map` received no taps over the map until the map's platform view was wrapped in `IgnorePointer`. The Chrome widget test doesn't reproduce it, because its pointer events don't go through the page; we checked the fix in the demo.
- [ ] 1.2 Run the alignment measurement in Chrome, Safari and Firefox with leads of 0 and 1, record the results in this change, and set the default lead on web (D461); verify the scenario "Alignment measured on web"
  - Not run. The layer uses the default lead 1 on web until the measurement chooses.
- [ ] 1.3 Run the layer's integration tests for polylines, style overlays, queries, the hidden state and failure reporting with `flutter drive -d chrome`; verify that they pass
  - Blocked on chromedriver, as 1.1.
- [x] 1.4 Update the layer's documentation of `isSupported` and the CHANGELOG with the **BREAKING** entry and its migration; verify against the changelog rules

## 2. Demo on web

- [x] 2.1 Add the web target to `packages/demo` and skip platform features that web lacks (D463); verify that `flutter build web` and `flutter build web --wasm` succeed
- [ ] 2.2 Open each showcase in Chrome, Safari and Firefox on the Mac, and record which pass the scenario "Demo in a browser"
  - 2026-12-09, headless Chrome 158 on the Mac with WebGPU, demo built with `--wasm` and without: every showcase displayed its map and overlays (flyover with terrain, route and pins; inspect with a tap that highlighted a road; polylines below the buildings and a mouse drag; style overlay; pitch and markers with a tap; terrain). Safari and Firefox not checked.
- [x] 2.3 Add one sentence on running the demo on web to `packages/demo/README.md`; verify that it states the command and the hosted-pin condition

## 3. CI

- [ ] 3.1 Add the web job on `ubuntu-latest`: fetch the browser modules, run both packages' unit tests with `flutter test --platform chrome`, build the test harness for web, and run its web integration tests with ChromeDriver (D462); verify that the job passes on a pull request
- [ ] 3.2 Verify the scenario "Change that breaks the map on web" with a commit on a draft pull request that breaks the style load on web, and drop the commit afterwards
