## Why

An application that displays a map with `mapigrade` can draw its own data only as markers, polylines and Flutter children: `MapigradeStyle` changes properties of existing style layers, but can't add sources, layers or images. Applications can't draw data-driven lines, heatmaps, clustered points, filled areas, raster overlays such as weather radar, or symbol layers with their own icons among the style's layers, which developers who come from `maplibre_gl` or flutter-maplibre expect (item 2 of `docs-local/open-gaps.md`).

## What Changes

- New widget `MapigradeStyleOverlay`, placed among the `children` of a `MapigradeMap` or a `MapigradeLayer`, that adds sources, style layers and style images to the map's style. The map keeps them across style loads. The application chooses their IDs, and the map uses them unchanged, so queries, feature state and `MapigradeStyle` reads address them by those IDs.
- New `OverlaySource`: `OverlaySource.json` for a source of any type as a Dart JSON value, and `OverlaySource.geoJsonMap`, `.geoJsonText` and `.geoJsonBytes` for a GeoJSON source whose data the map updates without replacing the source.
- New `OverlayStyleImage`, a style image from an `ImageProvider`, with the pixel ratio from the provider's scale.
- A layer of a style overlay can name its own sources, the sources of another style overlay, or the sources of the style. A style overlay is drawn once every source it names exists.
- When a rebuild changes only properties of a layer, the map changes those properties without removing the layer.
- Errors that the application's code causes and that Dart can detect when the widget is built throw `ArgumentError` or `StateError`. Errors that depend on the loaded style or on MapLibre go to the map widget's failure handler.
- New `MapigradeOverlayException` and `MapigradeOverlayFailure` for the failures of overlays: an ID that the style also has, a missing source, a missing placement layer, and a source, layer or image that MapLibre rejects.
- `MapigradeStyle` rejects writes to the layers of style overlays and allows reads.
- Feature state on the sources of style overlays is kept across style loads.
- `MapigradePolylineLayer` draws through `MapigradeStyleOverlay`.
- **BREAKING**: a missing `OverlayPlacement.belowLayer` layer is reported as a `MapigradeOverlayException` with the failure `anchorMissing`, not as a `MapigradeLoadException`. A failed overlay command is reported as a `MapigradeOverlayException` with the failure `rejected`, not as a `MapigradeRenderException`. Migration: handle `MapigradeOverlayException` in the failure handler.
- Follows the API conventions of the `package-api` spec that the `api-conventions` change adds, and is applied after it.

## Capabilities

### New Capabilities
- `style-overlay`: the `MapigradeStyleOverlay` widget, `OverlaySource`, `OverlayStyleImage`, IDs and collisions, source dependencies, placement and order, overlays across style loads, GeoJSON data updates, property changes without removal, error handling, and `MapigradeOverlayException`.

### Modified Capabilities
- `polyline-layer`: a missing placement layer is reported as a `MapigradeOverlayException`.
- `style-properties`: layer property writes to layers of style overlays throw an `ArgumentError`; reads are allowed.
- `feature-query`: feature state on sources of style overlays is kept across style loads and source replacements.
- `attribution`: sources of style overlays with an attribution appear in the attribution, and GeoJSON data updates of style overlays don't change it.
- `map-layer`: failure reporting has the kind "an overlay doesn't fit the loaded style or was rejected".
- `map-widget`: `MapigradeMap` reports `MapigradeOverlayException` as well.
- `package-api`: both main libraries export `MapigradeStyleOverlay`, `OverlaySource`, `OverlayStyleImage`, `MapigradeOverlayException` and `MapigradeOverlayFailure`.

## Impact

- `packages/mapigrade/lib`: the new widget and value types, `OverlayHost` (IDs chosen by the application, collision checks, images), `MapigradeController` and `MapigradeStyle`, the exception types, the polyline layer, and the exports.
- `packages/mapigrade/src/core`: overlay IDs as a set instead of the `mapigrade-` prefix, sources of any type, style images, per-layer property changes, the sprite collision check, feature state restored after overlay sources are added, and the C ABI and its Dart bindings.
- `packages/flutter_mapigrade`: re-exports of the new names.
- Tests: Dart unit tests, core tests, and integration tests on macOS, the iPhone and the Pixel, including the existing polyline tests.
- Docs and CHANGELOGs of both packages; the `flutter_mapigrade` example and the demo.
