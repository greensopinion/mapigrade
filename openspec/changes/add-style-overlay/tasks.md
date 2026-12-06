## 1. Verify assumptions

- [x] 1.1 Check in a core test whether mln-rs raises the style-loaded event before the sprite has loaded: after `STYLE_LOADED`, `mln_map_get_style_image` finds an image of the style's sprite. Record the result in design.md (D334) and adjust the image collision check if it doesn't
- [x] 1.2 Check in a core test whether a source added with `mln_map_add_style_source_json` as an empty `geojson` source and then given data with `mln_map_set_geo_json_source_data` draws and queries like one added with `mln_map_add_geo_json_source`, and whether feature state set before the source exists is dropped. Record the results in design.md (D335, D342)
- [x] 1.3 Measure once in a Dart benchmark whether `Isolate.run` with a captured 5 MB GeoJSON `Map` blocks the UI isolate for about as long as `jsonEncode` of it; record the result in design.md (D339)
- [x] 1.4 Check whether a `raster` overlay source whose tile server answers 404 reaches the map widget's failure handler today; record the result in design.md (D341)

## 2. Core: overlay model

- [x] 2.1 Keep the set of desired overlay source, layer and image IDs in `OverlayState`, and replace the prefix checks of `ComputeAnchor`, `PlanLayers` and the source-changed filter with it (D333, D343); verify with `core_tests` cases for application IDs that don't start with `mapigrade-`
- [x] 2.2 Add source kinds `json` and `geojson` with JSON text, add both with `mln_map_add_style_source_json`, set GeoJSON data with `mln_map_set_geo_json_source_data`, and replace a source when its JSON changes (D335); verify with `core_tests` cases for the plan's operations and a `map_texture_tests.mm` case that draws a `raster` and a `geojson` source
- [x] 2.3 Plan installation by source dependencies across overlays and the style's source list, with removal of dependent layers when a source's overlay is removed (D336); verify with `core_tests` cases for own, other-overlay, style and missing sources, and for removal
- [x] 2.4 Check collisions with the style's layers, sources and sprite images after each style load and leave colliding overlays out (D334); verify with `core_tests` cases and a `map_texture_tests.mm` case with a colliding layer ID
- [x] 2.5 Add `map_texture_overlay_set_image` and `_remove_image`, keep the pixels and options, and set them again after each style load before sources and layers (D337); verify with a `map_texture_tests.mm` case whose symbol layer draws an overlay image after a style switch
- [x] 2.6 Add `map_texture_overlay_set_layer_properties`, store the new layer JSON, apply each changed member with `mln_map_set_style_layer_property` (null for removed members), and replace only changed layers when the layer list changes (D338); verify with `core_tests` cases and a `map_texture_tests.mm` case that changes `raster-opacity` without removing the layer
- [x] 2.7 Set the stored feature state of an overlay source after the core adds it (D342); verify with a `map_texture_tests.mm` case that a queried feature of an overlay source has its state after a style switch
- [x] 2.8 Emit `MAP_TEXTURE_EVENT_OVERLAY_FAILED` with the failure code, the ID and MapLibre's diagnostic for collisions, missing sources, missing anchors and rejections, once per style load (D341); verify with `map_texture_tests.mm` cases for each code
- [x] 2.9 Run `ctest` in `build/native-tests` and confirm that every core test passes, including the existing overlay and polyline tests

## 3. Dart: MapigradeStyleOverlay

- [x] 3.1 Add the Dart bindings of the new C ABI functions and event to `MapTextureController` and its FFI implementation; verify with `flutter analyze --fatal-infos`
- [x] 3.2 Add `OverlaySource` and `OverlayStyleImage` with their equality (identity for GeoJSON data, deep JSON equality for options and source JSON); verify with unit tests of equality and of the GeoJSON encodings
- [x] 3.3 Extend `OverlayHost` with application IDs, the duplicate check between registrations with release in `deactivate` and retake in `activate`, the per-layer comparison (D338), source kinds and images; verify with unit tests against a fake `MapTextureController`, including a widget replaced in one frame with the same IDs
- [x] 3.4 Add `MapigradeStyleOverlay` with the constructor checks of the "Overlay IDs" requirement, image resolution with `createLocalImageConfiguration` and premultiplied RGBA (D337), and the `StateError` outside a map widget; verify with widget tests of each constructor error, the `StateError`, and an image that fails to load
- [x] 3.5 Add `MapigradeOverlayException` and `MapigradeOverlayFailure`, map the new event to them in `MapigradeMap` and `MapigradeLayer`, and report image load failures as `MapigradeLoadException` (D341); verify with unit tests of the mapping
- [x] 3.6 Make `MapigradeStyle.setLayerProperty` complete with an `ArgumentError` for overlay layer IDs from the attached map widget's `OverlayHost` (D344); verify with a unit test for a style overlay's layer and a polyline layer's layer, and that `layerProperty` reads a style overlay's layer
- [x] 3.7 Export `MapigradeStyleOverlay`, `OverlaySource`, `OverlayStyleImage`, `MapigradeOverlayException` and `MapigradeOverlayFailure` from both main libraries and update the API tests' name lists and counts; verify with `flutter test` in `packages/mapigrade` and `packages/flutter_mapigrade`

## 4. Integration: MapigradeStyleOverlay

- [x] 4.1 Add `style_overlay_test.dart` to `packages/test_harness/integration_test` with the scenarios of the `style-overlay` spec that need a map: circle position, raster source, clustered points, asset icon at 2x, SDF color, layer on a style source, casing and arrows from one source, collision, missing source, style switch, GeoJSON update without a frame lacking the layer, raster opacity animation, removal, rejected layer and its correction
- [x] 4.2 Add the feature-state scenarios of the `feature-query` delta and the attribution scenarios of the `attribution` delta to their integration tests
- [ ] 4.3 Run the integration tests on macOS, the iPhone 13 and the Pixel; every test passes on each, and each flaky result is root-caused and fixed before continuing
- [x] 4.4 Commit: the style overlay, its core changes and tests (commit 1 of D345); `api-conventions` is applied before this change

## 5. MapigradePolylineLayer on MapigradeStyleOverlay

- [x] 5.1 Rebuild `MapigradePolylineLayer` on `MapigradeStyleOverlay` through an internal constructor that skips only the reserved-prefix check, with background encoding to bytes above 20,000 points (D339, D345); verify with the unchanged polyline unit tests
- [ ] 5.2 Run the unchanged polyline integration tests on macOS, the iPhone 13 and the Pixel, and the polyline benchmark on the iPhone 13; the tests pass and frame rates match the previous run within run-to-run variation
- [x] 5.3 Report a polyline layer's missing anchor as `MapigradeOverlayException` with `anchorMissing`, and update the polyline tests to the `polyline-layer` delta's scenarios; run them on macOS
- [x] 5.4 Add CHANGELOG entries to `mapigrade` and `flutter_mapigrade`: the new feature, and the **BREAKING** failure types with their migration
- [x] 5.5 Commit: polyline layer on the style overlay (commit 2 of D345)

## 6. Docs, example and demo

- [ ] 6.1 Document `MapigradeStyleOverlay` and its value types: the definition of overlay, the ID rules, identity change detection of GeoJSON data, the error rule, and the contrast with `MapigradeStyle`; verify with `flutter analyze --fatal-infos` and a read of the generated API docs
- [ ] 6.2 Add a style overlay to the `flutter_mapigrade` example and a demo showcase with a GeoJSON layer and an icon; verify by running each on macOS
- [ ] 6.3 Add a short section to the package READMEs, and close item 2 in `docs-local/open-gaps.md` and the runtime style gap in `docs/adoption-gaps.md`
