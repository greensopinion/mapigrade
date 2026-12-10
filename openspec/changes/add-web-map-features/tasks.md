## 1. Platform-independent logic

- [x] 1.1 Port the overlay state (`overlay_state.h`, `overlay.h`) to Dart classes without `js_interop` that take the style's layer and source lists and return the operations to perform (D458); verify with VM unit tests that cover the cases of the C++ overlay tests in `test/native/`
- [x] 1.2 Port the feature-state store and its restore after style loads and source replacements (`feature_state.h`, `feature_state_fence.h`) to Dart (D458); verify with VM unit tests that cover the cases of the C++ feature-state tests
- [x] 1.3 Run the unit tests of 1.1 and 1.2 also with `flutter test --platform chrome`; verify that they pass there

## 2. Web controller

- [x] 2.1 Add the ordered queue of overlay, feature-state and style calls, drained after each style load and before each frame demand (D460); verify with a Chrome test that calls made in one order are applied in that order
- [x] 2.2 Implement the overlay methods with the binding's style calls; verify the scenarios "GeoJSON overlay on web", "Overlay failure on web", "Route below the labels on web" and "Polyline kept across a style load on web" with Chrome tests
- [x] 2.3 Implement `setFeatureState` and `removeFeatureState` with the store of 1.2; verify "Feature state kept across a style load on web" with a Chrome test
- [x] 2.4 Implement `queryRenderedFeatures` with the last rendered frame's projection and the session's query, in call order, empty before the first frame (D459); verify "Tap query on web" and a query before the first frame with Chrome tests
- [x] 2.5 Implement `setStyleProperty` and `styleProperty` for root, layer and global-state properties with the core's status codes; verify "Layer property on web" and "Rejected property on web" with Chrome tests
- [x] 2.6 Implement `attribution` after style loads and source changes, ignoring overlay GeoJSON sources; verify "Attribution of the style on web" with a Chrome test
- [x] 2.7 Remove the `UnsupportedError` of every method; verify with a Chrome test that no controller method throws it

## 3. Integration and docs

- [x] 3.1 Run the test harness's integration tests for polylines, style overlays, feature queries, style properties and attribution with `flutter drive -d chrome`; verify that they pass
  - 2026-12-09, headless Chrome 158 with ChromeDriver 158 on the Mac (`flutter drive -d web-server --browser-name=chrome --headless`, one file per call): `polyline_layer_test`, `style_overlay_test`, `feature_query_test`, `style_properties_test` and `attribution_test` pass. Their tests that run an HTTP server in the app skip on web.
- [x] 3.2 Check polylines, overlays, a tap query and attribution by hand in Safari and Firefox on the Mac; record the result in this change
  - 2026-12-10, the user on the reference Mac in Chrome 158, Safari 27.2 and Firefox 162, on the public demo deployed from main (eacc946): in every browser the Polylines showcase draws the routes below the 3D buildings and labels and on top of them; the Style overlay showcase draws the park below the labels and the place icons, and the park toggle and the opacity and icon size sliders change them; a click in Inspect features highlights the feature and lists its properties; every showcase shows its attribution.
- [x] 3.3 Remove "features not yet on web" from `packages/mapigrade/README.md` and add a CHANGELOG entry for the features on web; verify against the changelog rules
