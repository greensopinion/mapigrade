## Why

After `add-web-map` and `add-web-map-features`, `MapigradeMap` works on web, but `MapigradeLayer` of `flutter_mapigrade` doesn't: its specs still state that web has no map, and `MapigradeLayer.isSupported` reads the same value as `Mapigrade.isSupported`, so it becomes true on web without the layer being tested there. The demo app, which shows every feature through `MapigradeLayer`, doesn't run on web, and CI doesn't test web, so a change can break web without a failing check.

## What Changes

- `MapigradeLayer` works on web as the base layer of a `flutter_map` map, with the `flutter_map` camera, camera prediction, its children aligned with the displayed map frame, polylines, style overlays, feature queries, the hidden state and failure reporting.
- **BREAKING** `MapigradeLayer.isSupported` is true on web where `Mapigrade.isSupported` is; applications that relied on it being false on web to choose another layer get the map.
- The demo app builds and runs on web, with every showcase.
- CI runs the Dart unit tests in Chrome and the test harness's web integration tests in Chrome on every pull request.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-layer`: web is a supported platform of the layer; a requirement for the layer on web.
- `demo-app`: the demo runs on web.
- `continuous-integration`: web checks.

## Impact

- `packages/flutter_mapigrade`: the layer's frame choice and camera prediction on web, with the web map controller of `mapigrade`.
- `packages/demo`: a web target, and its README.
- `.github/workflows/`: a web job.
- Depends on `add-web-map` and `add-web-map-features`.
