## Context

See proposal.md for the motivation and `specs/style-overlay/spec.md` for the behavior.

`MapigradePolylineLayer` already adds runtime sources and layers to the style (design D198 to D203 of add-mapigrade-polyline-layer, D315 of extract-core-units):

```
MapigradePolylineLayer
   | register(childIndex)
   v
OverlayHost (Dart, one per map widget) --- OverlayRegistration per widget
   |   setSource(index, encode, lineMetrics, inBackground)
   |   setLayers(layersJson, placement)
   v
map_texture_overlay_set_source / _remove_source / _set_layers / _remove   (C ABI)
   v
OverlayState (core, map thread)
   - keeps each overlay's sources and layers, installs them again after a style load
   - PlanLayers: anchor of each placement, order by (child index, registration sequence)
   v
mln_map_add_geo_json_source / set_geo_json_source_data / add_style_layer_json /
move_style_layer / remove_style_layer / remove_style_source
```

Constraints of the current path that this change removes:

- The core generates every ID (`mapigrade-overlay-<n>-source-<i>`, `mapigrade-overlay-<n>-<i>`), rejects layer JSON that names other sources, and tells overlay layers from style layers by the prefix `mapigrade-` (`IsOverlayId` in `overlay.h`): in `ComputeAnchor`, in the stale-layer removal of `PlanLayers`, and in the filter of `MLN_RUNTIME_EVENT_MAP_SOURCE_CHANGED` for the attribution (D325).
- Sources are GeoJSON only, added with `mln_map_add_geo_json_source`, whose typed options have no `promoteId` or `filter`.
- There are no style images.
- A changed layer list removes and adds all of an overlay's layers.
- `RestoreFeatureStates()` runs when the map thread sees a style load, before the overlays are installed, which happens after the layer list query returns.

The FFI has `mln_map_add_style_source_json` (any source type), `mln_map_set_style_image`, `mln_map_remove_style_image` and `mln_map_get_style_image` (premultiplied RGBA8, with pixel ratio and SDF options), and `mln_map_set_style_layer_property`, which `MapigradeStyle` already uses. The core already lists the style's sources for the attribution (`mln_map_list_style_sources`, D325).

## Goals / Non-Goals

**Goals:**
- One mechanism in the core for polyline layers and style overlays.
- A property change of an overlay layer costs the same as `MapigradeStyle.setLayerProperty`.
- Every programming error that Dart can detect fails at the call or widget that caused it.

**Non-Goals:**
- Typed classes for sources and layers (`LineLayer`, `GeoJsonSource`); JSON only.
- Imperative `addSource`/`addLayer` on `MapigradeController`.
- Replacing sprite images on purpose; an option that allows it can be added later without breaking applications.
- `stretchX`, `stretchY`, `content` and `textFit` of style images.
- Image sources that take pixels (`mln_map_add_image_source_image`); an `image` source with a URL works through `OverlaySource.json`.
- `OverlayPlacement.belowLayer` with the ID of another overlay's layer; overlay layers are never anchors.
- Splitting `MapTexture` (open-gaps item 12), unless this change shows that the overlay code is tangled with other areas of the class.

## Decisions

### D333: The application chooses IDs; the core keeps a set of overlay IDs

The map uses the application's source, layer and image IDs unchanged, so `queryRenderedFeatures(layerIds:)`, `setFeatureState(sourceId:)`, `QueriedFeature.sourceId` and `MapigradeStyle.layerProperty` work on them without a mapping API. `OverlayState` keeps the set of IDs of every desired overlay's sources, layers and images, and `IsOverlayId(id)` becomes a lookup in that set wherever the prefix was used. The prefix `mapigrade-` stays reserved: polyline layers use IDs with it, and the public constructor rejects it, so an application's ID can't equal a polyline layer's.

Alternative: generated IDs, with the widget rewriting `"source": "route"` to a generated ID. Rejected: the application then needs a lookup API for queries and feature state, and its IDs differ from what it wrote.

### D334: Collisions between style overlays are checked in Dart; collisions with the style in the core

`OverlayHost` keeps the IDs of every registration. A registration whose IDs another registration has throws a `StateError` from `initState` or `didUpdateWidget`. A style overlay releases its IDs in `deactivate` and takes them again in `activate`, so that a widget removed and another inserted in the same frame (`dispose` runs at the end of the frame) don't collide, and a widget moved with a `GlobalKey` keeps its IDs.

The core checks collisions with the style when it plans the installation after a style load, against the layer list it already queries, the source list (`mln_map_list_style_sources`), and, for each overlay image, `mln_map_get_style_image`. An overlay that collides is left out of the plan for that style load, and the core emits one failure event with the ID. The core adds an overlay's images, then its sources, then its layers, so the image check runs before the core adds the first overlay image of that style load.

Alternative: the core resolves collisions between overlays too. Rejected: it would find them only on the map thread, after the call, and report them through `onError`, far from the widget that caused them.

### D335: Sources of any type, GeoJSON data apart from options

The core keeps each source as a kind and a JSON text:

- `json`: added with `mln_map_add_style_source_json`, replaced (layers that name it removed, the source removed and added, the layers added again) when its JSON changes.
- `geojson`: added with `mln_map_add_style_source_json` and the JSON `{"type": "geojson", "data": {"type": "FeatureCollection", "features": []}, ...options}`, then given its data with `mln_map_set_geo_json_source_data`. A data change only sets the data. An options change replaces the source.

This replaces `mln_map_add_geo_json_source` for polyline sources as well: `lineMetrics` becomes an option member. `promoteId` and `filter`, which the typed options lack, then work.

Alternative: `mln_map_add_geo_json_source` with typed options, extended field by field. Rejected: every GeoJSON option the style specification adds needs a change in mapigrade.

### D336: Source dependencies across overlays and the style

An overlay is planned for installation when every source its layers name is one of its own sources, a source of another desired overlay, or a source in the style's source list. The plan installs overlays in an order where an overlay's sources come before the layers of every overlay that names them. A layer that names a source that none of these has makes its overlay wait; the core emits `sourceMissing` once per style load only when the source is neither in the style nor the ID of any overlay source that Dart has registered. Removing an overlay removes first the layers of other overlays that name its sources, then its own layers and sources; those other overlays wait again.

`PlanLayers` keeps its per-anchor groups: the dependency check decides which overlays enter the plan, not where their layers go.

### D337: Style images resolved in Dart, kept by the core

`MapigradeStyleOverlay` resolves each `OverlayStyleImage`'s provider with `createLocalImageConfiguration(context)`, listens to the `ImageStream`, and on the first frame calls `image.toByteData(format: ImageByteFormat.rawRgba)`, which returns premultiplied RGBA, the format of `mln_premultiplied_rgba8_image`. It sends the pixels, width, height, `ImageInfo.scale` as the pixel ratio, and `sdf` through a new `map_texture_overlay_set_image`, then disposes the `ImageInfo`. A changed `OverlayStyleImage` (provider `==` or `sdf`) is resolved again; until it loads, the map keeps the previous image. A stream error is reported as a `MapigradeLoadException` that names the image ID.

The core keeps each image's pixels and options and sets them again after each style load, before the overlay's sources and layers. Images don't take part in the dependency check (D336): MapLibre draws a symbol layer whose image is missing without the icon.

Alternatives: `ui.Image` in the API, rejected because the application would own its disposal; encoded bytes or raw RGBA, rejected because the application would have to state the pixel ratio, which `AssetImage` already reports.

### D338: Layers compared one by one in Dart

The layer input is Dart JSON values, so `OverlayHost` compares the old and the new layer list:

- When the IDs, their order, or the `type`, `source` or `source-layer` of a layer changed, it sends the layer list as today (`map_texture_overlay_set_layers`), and the core replaces only the layers whose JSON changed: a new field in `OverlayState` per layer, its JSON version, lets `PlanLayers` move unchanged layers instead of adding them again.
- Otherwise, for each layer whose JSON changed, it sends the layer's new JSON and the names of its changed members (`map_texture_overlay_set_layer_properties`). The core stores the new JSON for later installations and calls `mln_map_set_style_layer_property` for each name, with null for a member that the new JSON doesn't have, which resets it to the default of the style specification.

The comparison uses deep JSON equality on the layer maps, which are small. `paint` and `layout` members are compared one property at a time, so that a changed `raster-opacity` is one property call.

Alternative: the core compares the layer JSON. Rejected: the core has only the scanner of `overlay.h`, which reads `id`; comparing properties needs a JSON parser in C++, and Dart already has the values decoded.

### D339: GeoJSON data path

`OverlaySource.geoJsonMap` is encoded with `jsonEncode` and UTF-8 on the UI isolate; `geoJsonText` is UTF-8 encoded; `geoJsonBytes` is passed as it is. `OverlayHost` sends a source's data when its object isn't `identical` to the last one sent, and keeps the existing behavior that the newest data replaces data that is waiting while an earlier call runs. Style overlays have no background-isolate option: sending a `Map` to another isolate copies it on the sending isolate, so encoding in the background would save little (to verify, see Risks). An application with large data passes `geoJsonText` or `geoJsonBytes` that it encoded where it likes.

`MapigradePolylineLayer` keeps its background encoding above 20,000 points: it encodes to bytes on its own isolate and passes them to `OverlaySource.geoJsonBytes`.

### D340: Where each error is reported

The `package-api` requirement "Argument errors" (change `api-conventions`, D347) is the rule; this decision applies it to style overlays.

1. Errors the compiler can catch are types: the three GeoJSON constructors instead of an `Object` parameter.
2. Programming errors that Dart can detect synchronously throw in every build: from the constructor when only the widget's arguments are needed (empty ID, reserved prefix, duplicate layer ID, layer without a `String` `id`); from `initState`/`didUpdateWidget` when the tree is needed (no map widget above, an ID another style overlay has); from encoding (`JsonUnsupportedObjectError`). The constructor of `MapigradeStyleOverlay` therefore isn't `const`. The constructor checks don't walk the JSON, because they run on every build.
3. Errors that depend on the loaded style or on MapLibre go to the map widget's failure handler: collisions with the style, missing style sources and placement layers, rejections, and load failures of images and tiles.

Debug-only assertions were rejected for these checks: the checks cost O(number of IDs) per change, so the release-build saving that justifies an assertion doesn't apply, and a release build that skips them has undefined behavior. `onError` was rejected for programming errors: it reports them later, from a callback far from the call that caused them.

`MapigradeStyle.setLayerProperty` on an overlay layer completes its `Future` with an `ArgumentError`, as every argument error of `MapigradeStyle` does (`style-properties` requirement "Style failures"), instead of throwing. The error arrives at the `await` of the call that caused it.

### D341: MapigradeOverlayException

The core emits overlay failures as a new event, `MAP_TEXTURE_EVENT_OVERLAY_FAILED`, with a failure code and the ID, and MapLibre's diagnostic for `rejected`. The map widgets map it to `MapigradeOverlayException`. Overlay command failures that are reported as `MapigradeRenderException` today, and the missing anchor that is reported as `MapigradeLoadException`, move to it. Load failures of overlay tiles stay `MapigradeLoadException`; whether they reach the failure handler today is to be checked (see Risks).

The exception is for every overlay, not only style overlays: a polyline layer's missing anchor is the same failure, and naming it after style overlays would leak that the polyline layer runs on one.

### D342: Feature state set again after an overlay source is added

`RestoreFeatureStates()` stays at the style load for the style's own sources. When the core adds an overlay source, after a style load or to replace it, it sets the stored state of that source ID (`FeatureStateStore` entries whose `source_id` equals it) after the add completes. The feature-state fence counts these submissions as it counts the others.

### D343: Attribution with overlay sources

The `SOURCE_CHANGED` filter of D325 skips the overlay sources whose kind is `geojson`, looked up in the ID set of D333, instead of IDs with the prefix, so data updates don't list the sources again, and a `json` overlay source's TileJSON load does. Adding or removing an overlay source of kind `json` marks the attribution dirty. The source list already contains overlay sources, so no other change is needed.

### D344: MapigradeStyle rejects writes to overlay layers

`MapigradeController` gets the overlay layer IDs from the `OverlayHost` of the map widget it is attached to, and `setLayerProperty` checks them before calling the map. Reads aren't checked. The old prefix check stays for polyline layers' IDs.

Alternative: allow writes with the lifetime "until the overlay's layers change or a style loads". Rejected: the layer would have two owners, and a rebuild that changes another layer of the same overlay would undo the application's change. D338 makes the rebuild as cheap as the write.

### D345: MapigradePolylineLayer on MapigradeStyleOverlay

`MapigradePolylineLayer` builds a `MapigradeStyleOverlay` through a constructor that the library doesn't export, which skips only the reserved-prefix check. Its sources and layers keep their roles; their IDs become `mapigrade-polyline-<n>-<group>`. Order, placement and the waiting-update logic come from the style overlay.

The change is made in two commits, so that the polyline commit is a refactoring checked by unchanged tests. The polyline error rule is part of `api-conventions`, which is applied first.

1. `MapigradeStyleOverlay`, its core changes, and their tests;
2. `MapigradePolylineLayer` on `MapigradeStyleOverlay`, with the polyline tests unchanged and passing on the Mac, the iPhone 13 and the Pixel, and `MapigradeOverlayException` for its missing anchor, with the CHANGELOG entries marked **BREAKING**.

### D346: Names

`MapigradeStyleOverlay` has the prefix that widgets have. `OverlaySource`, `OverlayStyleImage` and the existing `OverlayPlacement` form one family of value types. `OverlaySource` avoids a second `.json` constructor with another meaning next to `StyleSource.json`, and `OverlayStyleImage` avoids `flutter_map`'s `OverlayImage`. A whole style document is a `String` (`StyleSource.json`); a fragment of a style is a Dart JSON value (`OverlaySource.json`, layers, options, `MapigradeStyle`).

## Risks / Trade-offs

- [mln-rs may count a style as loaded before its sprite has loaded] → The image collision check (D334) then misses sprite images. Verify first; if so, check again on the sprite's load event and remove the overlay's images on a collision.
- [MapLibre may not drop feature state for a missing source, or may drop it on `set_geo_json_source_data`] → D342 assumes the former and not the latter. Verify with the integration test of the `feature-query` delta before writing the restore.
- [`mln_map_add_style_source_json` for a `geojson` source with empty data, followed by `set_geo_json_source_data`, may behave differently from `mln_map_add_geo_json_source`] → The polyline tests run on it in commit 2; compare frame rates of the polyline benchmark before and after.
- [Overlay tile load failures may not reach the failure handler today] → Check with a `raster` overlay source whose server answers 404; route them as load failures if not.
- [Sending a `Map` to an isolate may not copy on the sending isolate] → D339's reason would not hold. Measure once; if a background encode saves time, add it as an option later without breaking the API.
- [Identity change detection surprises an application that changes a `Map` in place] → The documentation states it, and the spec has a scenario for it.
- [`MapTexture` grows with images, source kinds, dependency checks and per-layer properties] → Keep the new logic in `OverlayState` and `overlay.h`, where `core_tests` covers it without MapLibre. If the change needs new locking in `MapTexture`, assess the split of open-gaps item 12 with the `refactor-design` skill before continuing.
- [Breaking changes for polyline layer users: the failure type of a missing anchor] → CHANGELOG entries marked **BREAKING** with the migration; Epic Ride Weather is updated with the release.
- [The release-build checks cost time on every build] → They are limited to IDs and structure, O(number of IDs).

## Migration Plan

Applications that handle `MapigradeLoadException` for a missing `OverlayPlacement.belowLayer` layer, or `MapigradeRenderException` for overlay commands, handle `MapigradeOverlayException` instead. This is stated in the CHANGELOGs of `mapigrade` and `flutter_mapigrade`.
