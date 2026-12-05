## 1. Native core

- [x] 1.1 Subscribe to `MLN_RUNTIME_EVENT_MAP_SOURCE_CHANGED`, list the style's sources after a style load or a change of a source that isn't an overlay's, and emit `MAP_TEXTURE_EVENT_ATTRIBUTION` when the attribution texts change (D325); declare the event in `map_texture_api.h`
- [x] 1.2 Add core tests in `map_texture_tests.mm`: a style with an inline attribution emits it once; a source whose TileJSON file has an attribution emits it after the TileJSON loads; a style switch emits the new attribution once; a polyline overlay data update emits no event. Verify with `ctest` in `build/native-tests`

## 2. Dart

- [x] 2.1 Add `MapigradeAttribution` and its parser (D326, D327), with unit tests of every scenario of the "Attribution entries parsed from HTML" requirement; verify with `flutter test` in `packages/mapigrade`
- [x] 2.2 Give `MapTextureController` an `attribution` listenable of texts, from the new event in the FFI controller and empty on the web stub
- [x] 2.3 Add `MapigradeController.attribution`: subscribe in `setControllerMap`, clear in `releaseController`, deduplicate, notify only on change. Unit-test attach, detach, re-attach, duplicates and an unchanged list with a fake map controller
- [x] 2.4 Export `MapigradeAttribution` from both main libraries and update the API tests' name lists; verify with `flutter test` in both packages and `flutter analyze --fatal-infos` at the root

## 3. Example and docs

- [x] 3.1 Show the attribution in the `flutter_mapigrade` example with `RichAttributionWidget`, opening links with `url_launcher`; verify by running the example on macOS
- [x] 3.2 Document `attribution` in the package READMEs, add the feature to the CHANGELOG, and close the attribution gap in `docs/adoption-gaps.md`

## 4. Integration

- [x] 4.1 Add `attribution_test.dart` to `packages/test_harness/integration_test`: a `MapigradeMap` and a `MapigradeLayer` report the attribution of an asset style with an inline attribution and a TileJSON source, and a style switch changes it once. Run it on macOS and on the Android emulator
