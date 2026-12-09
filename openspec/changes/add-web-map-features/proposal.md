## Why

`add-web-map` adds `MapigradeMap` on web with style, camera, gestures, markers and children. On web, the controller methods for polylines, style overlays, feature queries, feature state, style properties and attribution throw `UnsupportedError`. We don't publish a release with web support until web has these features, so that an application gets the same `MapigradeMap` on every platform.

## What Changes

- On web, `MapigradePolylineLayer` and `MapigradeStyleOverlay` in the children of a `MapigradeMap` draw their sources, layers and images in the map's style, with the placement, order, updates and failure reports of the other platforms, and keep them across style loads.
- On web, `MapigradeController`'s feature queries at a point and in a rectangle, and its feature state, work as on the other platforms, aligned with the displayed map frame.
- On web, `MapigradeController`'s style property calls set and read root, layer and global-state properties.
- On web, `MapigradeController.attribution` lists the attribution of the loaded style's sources.
- The controller methods that throw `UnsupportedError` on web in `add-web-map` no longer do.

No public API changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `polyline-layer`: polylines in a `MapigradeMap` on web.
- `style-overlay`: style overlays in a `MapigradeMap` on web.
- `feature-query`: queries and feature state on web.
- `style-properties`: style access on web.
- `attribution`: attribution on web.

## Impact

- `packages/mapigrade`: the web map controller gains the overlay state, the feature-state store with its restore after style loads, the query pipeline, the style calls and the attribution sync, ported from the C++ core to Dart.
- `packages/test_harness`: the integration tests of these features run on web.
- Depends on `add-web-map`.
