## Why

The `feature-query` spec, the `MapigradeController` documentation, the `flutter_mapigrade` README and the demo describe three defects of MapLibre Native's C++ core: query results of several layers aren't in style order, features of symbol layers have no feature state in query results, and a removal and a change of feature state in one source layer before the same render lose the change. The pinned FFI (v0.202612.2) renders with mln-rs (commit `91a4796`), not with the C++ core. We read the mln-rs source on 2026-12-05 and found none of the three defects there, but no test checks them, so our documentation of them is unverified and partly contradicts itself: the controller documentation states that results come topmost style layer first, and the README states that they don't.

## What Changes

- Add one integration test per defect to `packages/test_harness`, each asserting the correct behavior, and run them with the pinned FFI on macOS, the iPhone 13 and the Pixel.
- For each defect whose test passes:
  - remove its limitation from the `flutter_mapigrade` README and from `docs/adoption-gaps.md`;
  - mark its document in `docs/upstream-fixes/` as not applying to the pinned FFI, and keep it as the description of the C++-core defect that the open maplibre-native PR fixes;
  - remove the demo's workaround for it and the text that the inspect screen shows about it.
- For a defect whose test fails, stop and revise this change: state the defect in the `MapigradeController` documentation and in the `feature-query` spec, and ask the user before reporting it to mln-rs.
- State the result order in the `MapigradeController` documentation and in the `feature-query` spec: features of the topmost style layer first, also with `layerIds` in any order, with features of 3D layers (`fill-extrusion`) ordered nearest the camera first among the layers they overlap.
- Not in this change: a style layer ID on `QueriedFeature`; any action on the maplibre-native PRs #4833 and #4835 or issue #4834.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `feature-query`: requirement "Query results" states the order across layers and with `layerIds`, and that features of symbol layers have their feature state; requirement "Feature state" adds scenarios for a removal and a change before one render.
- `demo-app`: requirement "Inspect features" deselects by removing the feature state, shows the feature state of symbol features, and gives the missing layer ID, not the result order, as the reason for one query per layer.

## Impact

- `packages/test_harness`: the feature-query test style gets layers for the order and symbol tests; new tests in `integration_test/feature_query_test.dart`.
- `packages/mapigrade/lib/src/mapigrade_controller.dart`, `queried_feature.dart`: doc comments only.
- `packages/flutter_mapigrade/README.md`, both CHANGELOGs, `docs/adoption-gaps.md`, `docs/upstream-fixes/` (three documents).
- `packages/demo/lib/src/inspect/` and its tests.
- No change to the public API or to native code.
