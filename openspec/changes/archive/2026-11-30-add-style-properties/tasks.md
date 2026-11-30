## 1. Native core

- [x] 1.1 Add `map_texture_style_set` and `map_texture_style_get` with the targets root, layer and global state, a `Command` for each that the map thread runs through `CommandQueue`, and `MAP_TEXTURE_EVENT_STYLE_RESULT` with the request ID, the `mln_status` and the value or diagnostic; emit the event also when the FFI call itself returns a status other than `OK`, and call `Signal()` after a successful setter; verify with native tests that setting and reading `terrain`, a layer's `visibility` and a global-state property round-trip, that an unknown layer reports `NOT_FOUND`, that `sprite` reports `UNSUPPORTED`, and that a set before the style has loaded reports `INVALID_STATE`
- [x] 1.2 Verify with a native test that a layer property set on one style and a style loaded after it leave the new style's layer with the value its document sets

## 2. Dart API

- [x] 2.1 Add the internal style methods and `PendingStyleCalls` to `MapTextureController` (FFI and web) and the bindings for the new C functions and event; verify with unit tests that results complete by request ID in any order, and that dispose completes the pending calls with a `StateError`
- [x] 2.2 Add `MapigradeStyleException` and `MapigradeStyleFailure`, and the mapping of `mln_status` to failure kinds in the design's table; verify with unit tests of each status, including an unknown status that completes with a `StateError`
- [x] 2.3 Add `MapigradeStyle` and `MapigradeController.style` with the six methods, the `ArgumentError` checks (empty name or layer ID, a value that isn't JSON, a `mapigrade-overlay-` layer ID) and the `StateError` of a detached controller; write the API documentation of the lifetime of style changes, the `onStyleLoaded` pattern, the contrast with feature state and overlays, values that read back in another form, and null global-state values; verify with unit tests on a fake map controller
- [x] 2.4 Export `MapigradeStyle`, `MapigradeStyleException` and `MapigradeStyleFailure` from `mapigrade` and re-export them from `flutter_mapigrade`; verify that the API tests of both packages pass with the export lists of the `package-api` delta

## 3. Integration tests

- [x] 3.1 Add a test-harness style with a fill layer, a line layer with a `class` property, a layer whose color reads `["global-state", "theme"]` with a default in the root `state`, and a `raster-dem` source, or extend `assets/style.json`; verify that the existing integration tests still pass on the Mac
- [x] 3.2 Add `style_properties_test.dart` in `packages/test_harness/integration_test` with the scenarios of the `style-properties` spec: hide a layer, change a paint property, set a filter, reset a property, switch a theme, change and remove terrain, each failure kind, properties discarded by a style change, a call before the first `onStyleLoaded`, and the controller given to a `MapigradeLayer`; verify by running it on the Mac, the iPhone and the Pixel, one background run per device

## 4. Demo and docs

- [x] 4.1 Add the exaggeration slider and the hillshade switch to the Terrain screen's panel, with a `MapigradeController`, setting both again from `onStyleLoaded`; verify on the Mac that moving the slider changes the mountains without a style reload, and that the switch hides the hillshade
- [x] 4.2 Add one short sentence for the terrain controls to `packages/demo/README.md`, update the runtime-styling gap in `docs/adoption-gaps.md`, and add the change to the package CHANGELOG under "Unreleased"; verify by reading the changed files
