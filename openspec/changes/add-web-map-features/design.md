## Context

`add-web-map` (D451) implements `MapTextureController` for web in Dart over `js_interop` and ports the parts of the C++ core that the map, its camera, gestures and markers need. The rest of the core's map thread keeps state that MapLibre doesn't keep across style loads, and applies it:

- `overlay_state.h` and `overlay.h`: the sources, layers and images of each overlay, their placement and order key, and the reconciliation with the loaded style's layer list after each style load, with the failures of the `style-overlay` requirement "Overlay failures".
- `feature_state.h` and `feature_state_fence.h`: the feature state that Dart set, restored after a style load and after an overlay source is replaced.
- `RunQueries()` in `map_texture.cpp`: rendered-feature queries in normalized Web Mercator corners, converted with the camera of the last rendered frame, answered in call order.
- `ApplyStyleCommand()`: root, layer and global-state properties, with the status codes that `MapTextureStyleException` reports.
- `SyncAttribution()`: the attribution texts of the style's sources, after style loads and source changes.

The FFI's TypeScript binding has every call these need: `addStyleSourceJson`, `addGeoJsonSource`, `setGeoJsonSourceData`, `addStyleLayerJson`, `moveStyleLayer`, `listStyleLayers`, `listStyleSources`, `setStyleImage`, `removeStyle*`, `setFeatureState`, `removeFeatureState`, `setStyleRootProperty`, `setStyleLayerProperty`, `setGlobalStateProperty`, `getStyle*`, `getGlobalState`, and `RenderSessionHandle.queryRenderedFeatures`.

## Goals / Non-Goals

**Goals:**
- Every `MapTextureController` method behaves on web as the specs describe for the other platforms.
- The Dart unit tests of the overlay, feature-state and query logic run on every platform from one source.

**Non-Goals:**
- `MapigradeLayer` on web (`add-web-layer-and-demo`).
- Changes to the public API.

## Decisions

### D458: port the overlay and feature-state logic to platform-independent Dart

The reconciliation of overlays with the style's layer list, the placement rules, the order keys and the feature-state store are pure logic over IDs and JSON. We port them to Dart classes without `js_interop` that take the style's layer and source lists as input and return the operations to perform, as `overlay_state.h` does in C++. The web controller performs the operations with the binding. The C++ core keeps its own copy; the native platforms don't change.

The unit tests of the Dart port run on the VM and in Chrome. Where the C++ core has a test for a case (`test/native/`), the Dart port gets a test of the same case, so that both implementations follow one list of cases.

Alternative: call the C++ core compiled to wasm. Rejected: the core's map thread, command queue and render targets don't apply on web, and its overlay logic calls the C API directly.

### D459: answer queries on the page thread with the last rendered frame's camera

A query converts its corners to pixels with a `MapProjectionHandle` of the last rendered frame's view, calls `queryRenderedFeatures` on the render session, and completes in call order. Before the first frame it completes with an empty list, as on the other platforms. The result's JSON keys are those of `QueryResultJson()` in the core.

### D460: perform style calls in order with the overlays

Style property calls, overlay operations and feature-state calls go through one queue that the controller drains after each style load and before it demands a frame, as the core's `ApplyCommands()` does, so that their order matches the order of the Dart calls on every platform.

## Risks / Trade-offs

- [Two implementations of the overlay logic drift apart] → Shared case lists between the C++ and Dart tests (D458), and the integration tests run on web and native.
- [The binding's style calls report errors with other messages than the C API's] → The failure kinds that Dart reports come from the call that failed, not from its message; tests check the kinds.

## Migration Plan

None: no public API changes, and the web methods throw today.
