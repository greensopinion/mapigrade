# style-overlay Specification

## Purpose

Lets an application add its own sources, style layers and style images to the style of a map, declaratively and kept across style loads, so that it draws its own data among the style's layers: data-driven lines, heatmaps, clustered points, filled areas, raster overlays and symbol layers with its own icons.

## Requirements

### Requirement: Style overlay in the children of a map widget
`mapigrade` SHALL provide `MapigradeStyleOverlay`, a widget that takes a map of sources from IDs to `OverlaySource` values, a list of style layers, a map of style images from IDs to `OverlayStyleImage` values, and an `OverlayPlacement` whose default is `OverlayPlacement.belowLabels()`. Each argument except the placement SHALL default to empty. An application SHALL place it among the `children` of a `MapigradeMap` or a `MapigradeLayer`, at any depth below a child. The map of that widget SHALL add the style overlay's sources, style layers and style images to its style, and SHALL draw the layers in the map frames it renders. The style overlay SHALL draw nothing in Flutter. While the widget has no map, because the map isn't created yet or couldn't be created, the style overlay SHALL NOT throw; when the map is created and its style has loaded, the map SHALL add what the style overlay has then.

The documentation SHALL define an overlay as the sources, style layers and style images that a `MapigradePolylineLayer` or a `MapigradeStyleOverlay` adds to the style of a map, and a style overlay as a `MapigradeStyleOverlay`.

#### Scenario: Circle layer from GeoJSON
- **WHEN** an application places a style overlay with a GeoJSON source `points` of one point and a `circle` layer `points-circle` with `"source": "points"` and a red `circle-color` in the children of a `MapigradeMap`, and the camera is at rest
- **THEN** a displayed map frame draws a red circle at the screen position of the point, within 1 logical pixel

#### Scenario: Style overlay inside another widget
- **WHEN** an application places a style overlay inside a `ValueListenableBuilder` that is a child of a `MapigradeLayer`
- **THEN** the map draws the style overlay's layers

#### Scenario: Style overlay given before the map exists
- **WHEN** an application places a `MapigradeMap` with a style overlay in its children, and the map is created after the style overlay was built
- **THEN** the map draws the style overlay's layers when the style has loaded

### Requirement: Overlay sources
`mapigrade` SHALL provide `OverlaySource`, an immutable value with these constructors:
- `OverlaySource.json(source)`: a source of any type that the MapLibre style specification defines, given as a map with `String` keys and JSON values, as the source would appear in the `sources` of a style document.
- `OverlaySource.geoJsonMap(data, {options})`, `OverlaySource.geoJsonText(data, {options})` and `OverlaySource.geoJsonBytes(data, {options})`: a `geojson` source whose data is a GeoJSON object as a map with `String` keys and JSON values, as GeoJSON text in a `String`, or as UTF-8 encoded GeoJSON text in a `Uint8List`. `options` SHALL be the members of the source other than `type` and `data`, such as `cluster`, `lineMetrics` or `promoteId`, as a map with `String` keys and JSON values, and SHALL default to empty.

A `String` given to `geoJsonText` SHALL be GeoJSON text, never a URL. A GeoJSON source whose data is a URL SHALL be given with `OverlaySource.json`. Two `OverlaySource` values SHALL be equal when they were made with the same constructor, their `options` or `source` are equal as JSON values, and, for the GeoJSON constructors, their `data` is the identical object.

#### Scenario: Raster source
- **WHEN** a style overlay has the source `radar` from `OverlaySource.json` with the type `raster`, a `tiles` URL template and a `tileSize` of 256, and a `raster` layer that names `radar`
- **THEN** the map draws the raster tiles of `radar`

#### Scenario: GeoJSON source from bytes
- **WHEN** a style overlay has a source from `OverlaySource.geoJsonBytes` with the UTF-8 bytes of a feature collection of one line, and a `line` layer that names it
- **THEN** the map draws the line

#### Scenario: Clustered points
- **WHEN** a style overlay has a source from `OverlaySource.geoJsonMap` with 1,000 points and the options `{"cluster": true}`, and a `circle` layer that names it
- **THEN** at a zoom level at which the points are close together, the map draws fewer circles than points

#### Scenario: GeoJSON data at a URL
- **WHEN** a style overlay has a source from `OverlaySource.json` with the type `geojson` and a `data` URL
- **THEN** the map loads the data from the URL and draws the layers that name the source

### Requirement: Overlay style images
`mapigrade` SHALL provide `OverlayStyleImage`, an immutable value that takes an `ImageProvider` and `sdf`, a `bool` whose default is false. The style overlay SHALL resolve the provider with the image configuration of its own position in the widget tree, so that a resolution-aware asset chooses the variant for the device pixel ratio, and SHALL add the first frame of the image to the style under its ID once the image has loaded. The image's pixel ratio in the style SHALL be the scale that the provider reports, so that an image of 64 by 64 pixels with the scale 2 is drawn 32 logical pixels wide at an `icon-size` of 1. With `sdf`, the image SHALL be added as a signed distance field, which the layer's `icon-color` colors. Until an image has loaded, the layers that use it SHALL be drawn without it. When an image fails to load, the map widget SHALL report a `MapigradeLoadException` whose message names the image ID, and the layers SHALL be drawn without it. Two `OverlayStyleImage` values SHALL be equal when their providers are equal and their `sdf` is equal.

#### Scenario: Icon from an asset
- **WHEN** a style overlay has the image `pin` from an `AssetImage` with a 2.0x variant, on a device with a device pixel ratio of 2, and a `symbol` layer with `"icon-image": "pin"`
- **THEN** the map draws the 2.0x variant at the logical size of the 1.0x variant at each point of the layer's source

#### Scenario: Image that fails to load
- **WHEN** a style overlay has an image from a `NetworkImage` whose URL answers with HTTP status 404
- **THEN** the failure handler receives one `MapigradeLoadException` that names the image ID, and the map draws the layer's text without the icon

#### Scenario: SDF icon colored by the layer
- **WHEN** a style overlay has an image with `sdf` and a `symbol` layer that uses it with `"icon-color": "#ff0000"`
- **THEN** the map draws the icon in red

### Requirement: Overlay style layers
The style layers of a style overlay SHALL be a list of maps with `String` keys and JSON values, each as the layer would appear in the `layers` of a style document. The map SHALL draw them in list order, a later layer above an earlier one. A layer's `source` SHALL name a source of the same style overlay, a source of another style overlay of the same map, or a source of the loaded style. A layer whose type needs no source, such as `background`, SHALL be allowed.

#### Scenario: Layer on a source of the style
- **WHEN** a style overlay has no sources and a `line` layer with `"source"` set to the style's vector source, a `source-layer` of roads, and a filter for one road class
- **THEN** the map draws that layer over the roads of that class

#### Scenario: Layers in list order
- **WHEN** a style overlay has a red `line` layer followed by a blue `line` layer on the same source
- **THEN** the map draws the blue line above the red line

### Requirement: Overlay IDs
The IDs of a style overlay's sources, layers and images SHALL be the keys of `sources` and `images` and the `id` member of each layer, and the map SHALL use them unchanged in its style. Source IDs, layer IDs and image IDs SHALL be separate: a source and a layer MAY have the same ID. The constructor of `MapigradeStyleOverlay` SHALL throw an `ArgumentError` that names the ID or the layer's index when an ID is empty, when an ID starts with `mapigrade-`, which the package reserves for its own overlays, when two layers of the style overlay have the same ID, or when a layer has no `id` member whose value is a `String`. When a style overlay is inserted into the tree or rebuilt with a source, layer or image ID that another style overlay of the same map has, it SHALL throw a `StateError` that names the ID from its build after that frame, which Flutter reports at the style overlay, and the map SHALL NOT get it. A style overlay that is removed from the tree SHALL release its IDs before the style overlays inserted in the same frame take theirs, so that replacing a style overlay with another that has the same IDs doesn't throw.

#### Scenario: Query a layer by its ID
- **WHEN** a style overlay has a `circle` layer `points-circle` on a source `points`, and the application queries at a drawn circle with the layer ID `points-circle`
- **THEN** the query returns the point's feature with the `sourceId` `points`

#### Scenario: Reserved prefix
- **WHEN** an application creates a `MapigradeStyleOverlay` with a source ID `mapigrade-route`
- **THEN** the constructor throws an `ArgumentError` that names `mapigrade-route`

#### Scenario: Same layer ID in two style overlays
- **WHEN** a map widget has two style overlays in its children that both have a layer `route-line`
- **THEN** the style overlay inserted second throws a `StateError` that names `route-line`, and Flutter reports it

#### Scenario: Style overlay replaced in one frame
- **WHEN** the application rebuilds a child from one style overlay to a style overlay of a different widget type with the same IDs, as `dark ? OverlayA() : OverlayB()` does
- **THEN** nothing throws, and the map draws the new style overlay's layers

### Requirement: Collisions with the loaded style
When the loaded style has a source with the ID of a source of a style overlay, a layer with the ID of a layer of the style overlay, or a sprite image with the ID of an image of the style overlay, the map SHALL NOT add any of that style overlay's sources, layers or images, SHALL keep the style's source, layer or image, and the map widget SHALL report one `MapigradeOverlayException` with the failure `idConflict` that names the ID, once for each style load. After a style load without the collision, the map SHALL add the style overlay.

#### Scenario: Layer ID that the style has
- **WHEN** a style overlay has a layer `water` and the loaded style has a layer `water`
- **THEN** the map draws the style's `water` layer and none of the style overlay's layers, and the failure handler receives one `MapigradeOverlayException` with the failure `idConflict` that names `water`

#### Scenario: Image ID that the sprite has
- **WHEN** a style overlay has an image whose ID is the name of an image in the style's sprite
- **THEN** the style's layers draw the sprite's image, and the failure handler receives one `MapigradeOverlayException` with the failure `idConflict` that names the ID

#### Scenario: Collision in one style only
- **WHEN** a style overlay has a source ID that the dark style has and the light style doesn't, and the application switches from the dark to the light style
- **THEN** after the light style has loaded, the map draws the style overlay

### Requirement: Sources that layers name
The map SHALL add a style overlay's layers only when every source that they name exists. When a layer names a source that neither the loaded style nor any style overlay of the map has, the map SHALL add none of that style overlay's layers, and the map widget SHALL report one `MapigradeOverlayException` with the failure `sourceMissing` that names the source ID, once for each style load. When a layer names a source of another style overlay, the map SHALL add the layers once that source has been added, without reporting a failure while it waits. When that other style overlay is removed, the map SHALL remove the layers that name its sources, and SHALL add them again when a style overlay adds a source with that ID.

#### Scenario: Casing below the labels, arrows above
- **WHEN** a style overlay at `OverlayPlacement.belowLabels()` has a GeoJSON source `route` and a `line` layer that names it, and a second style overlay at `OverlayPlacement.top()` has a `symbol` layer that names `route`
- **THEN** the map draws the line below the style's labels and the symbols above them, from one source

#### Scenario: Source missing in the style
- **WHEN** a style overlay has a layer that names `openmaptiles`, and the loaded style has no source with that ID
- **THEN** the map draws none of the style overlay's layers, and the failure handler receives one `MapigradeOverlayException` with the failure `sourceMissing` that names `openmaptiles`

#### Scenario: Source owner removed
- **WHEN** a style overlay has a layer that names the source of a second style overlay, and the application removes the second style overlay
- **THEN** the map stops drawing the layer, and the failure handler receives nothing

### Requirement: Placement and order of style overlays
A style overlay's layers SHALL be drawn at its placement as the `polyline-layer` requirement "Placement among the style's layers" describes for polylines, including the failure for a missing placement layer, with the layers of every style overlay counted as overlay layers, not as style layers. Style overlays and polyline layers at the same placement in one map SHALL be drawn in the order that the `polyline-layer` requirement "Order of several polyline layers" describes for polyline layers.

#### Scenario: Default placement
- **WHEN** a style overlay with the default placement draws a `line` layer 12 logical pixels wide through the position of a road name in the style
- **THEN** the road name is drawn above the line

#### Scenario: Style overlay after a polyline layer
- **WHEN** a map widget has a polyline layer with a red polyline in its children, followed by a style overlay with a blue `line` layer that crosses it, both at the default placement
- **THEN** the crossing is blue

### Requirement: Style overlays across style loads
When the map loads a style, including a different style given to the map widget, the map SHALL add the sources, images and layers of every style overlay to the new style, at the placement resolved against the new style's layers, subject to the requirements "Collisions with the loaded style" and "Sources that layers name".

#### Scenario: Light and dark style
- **WHEN** a map widget with a style overlay in its children is rebuilt with a different style URL
- **THEN** after the new style has loaded, the map draws the style overlay's layers below the new style's labels

### Requirement: Style overlay updates
When the application rebuilds a style overlay, the map SHALL change its style as follows:
- A GeoJSON source whose `data` isn't the identical object SHALL get the new data without being removed, so that the layers that name it keep drawing. When new data arrives while earlier data hasn't been given to the map yet, the map SHALL get only the newest data. A GeoJSON source whose data object was changed in place SHALL NOT be updated. The documentation SHALL state this.
- A source whose `options`, or whose `source` given to `OverlaySource.json`, changed SHALL be replaced.
- A layer with the same ID, `type`, `source` and `source-layer` whose other members changed SHALL get the changed properties without being removed, as `MapigradeStyle.setLayerProperty` would change them. A member that the new layer no longer has SHALL be reset to the default of the style specification.
- A layer whose `type`, `source` or `source-layer` changed SHALL be replaced.
- Layers that were removed from the list SHALL be removed from the style, layers that were added SHALL be added, and the layers SHALL be in the new list order.
- An image whose `OverlayStyleImage` isn't equal to the one it had SHALL be replaced once the new image has loaded.
- A new placement SHALL move the layers to it.

When the application rebuilds a style overlay with equal arguments, the style overlay SHALL send nothing to the map. When a style overlay is removed from the tree, the map SHALL remove its sources, layers and images.

#### Scenario: New GeoJSON data
- **WHEN** the application rebuilds a style overlay with a new data object for a GeoJSON source that has one more point
- **THEN** the map draws the new point, and the layers of the source are drawn in every displayed map frame in between

#### Scenario: Data changed in place
- **WHEN** the application adds a feature to the map that it gave to `OverlaySource.geoJsonMap`, and rebuilds the style overlay with the same map
- **THEN** the map doesn't draw the added feature

#### Scenario: Raster opacity animation
- **WHEN** a style overlay has three `raster` layers, one per time step of a radar source, and the application rebuilds it every 500 ms with `raster-opacity` 1 for one layer and 0 for the others
- **THEN** the map draws the time step whose opacity is 1, and no displayed map frame after the first rebuild lacks the raster tiles of a time step whose tiles had loaded

#### Scenario: Rebuild with equal arguments
- **WHEN** the application rebuilds a style overlay with new but equal maps and lists, and the identical GeoJSON data objects
- **THEN** the style overlay sends nothing to the map

#### Scenario: Style overlay removed
- **WHEN** the application removes a style overlay from the children
- **THEN** the map no longer draws its layers, and the style has none of its sources, layers or images

### Requirement: Overlay failures
`mapigrade` SHALL provide `MapigradeOverlayException`, a subclass of `MapigradeException`, and `MapigradeOverlayFailure`, an enum with the values `idConflict`, `sourceMissing`, `anchorMissing` and `rejected`. The exception SHALL have a `failure`, an `id` that names the source, layer, image or placement layer concerned, and a `message`. The map widget SHALL report it through its failure handler, or without one through Flutter's error reporting, as the `map-layer` requirement "Failure reporting" describes, for style overlays and for polyline layers. When MapLibre rejects a source, layer or image of an overlay, the map SHALL NOT draw that overlay's layers until the overlay changes or a style loads, and the map widget SHALL report one `MapigradeOverlayException` with the failure `rejected` whose message contains MapLibre's diagnostic. A failure to load data that an overlay needs, such as the tiles of an overlay's source, SHALL be reported as a `MapigradeLoadException`.

#### Scenario: Layer that MapLibre rejects
- **WHEN** a style overlay has a `line` layer whose `line-width` is the string `"wide"`
- **THEN** the map draws none of the style overlay's layers, and the failure handler receives one `MapigradeOverlayException` with the failure `rejected` that names the layer and contains MapLibre's diagnostic

#### Scenario: Corrected layer
- **WHEN** the application rebuilds the style overlay of the previous scenario with a `line-width` of 4
- **THEN** the map draws the style overlay's layers

### Requirement: Values that can't be encoded as JSON
When a source, a layer or the options of a style overlay contain a value that can't be encoded as JSON, such as a `DateTime`, the style overlay SHALL throw a `JsonUnsupportedObjectError` when it is built or rebuilt with that value, which Flutter reports at the style overlay. The constructor SHALL NOT inspect the JSON beyond the checks of the requirement "Overlay IDs".

#### Scenario: DateTime in a layer
- **WHEN** an application places a style overlay whose layer has a paint property whose value is a `DateTime`
- **THEN** Flutter reports a `JsonUnsupportedObjectError` at the style overlay

### Requirement: Style overlays on web
On web, a `MapigradeStyleOverlay` in the children of a `MapigradeMap` SHALL meet the requirements "Overlay sources", "Overlay style images", "Overlay style layers", "Overlay IDs", "Collisions with the loaded style", "Sources that layers name", "Placement and order of style overlays", "Style overlays across style loads", "Style overlay updates", "Overlay failures" and "Values that can't be encoded as JSON" as on the other platforms.

#### Scenario: GeoJSON overlay on web
- **WHEN** in Chrome an application places a style overlay with a GeoJSON source and a circle layer in the children of a `MapigradeMap`, and then replaces the source's data
- **THEN** the map draws the circles of the new data, without removing the source

#### Scenario: Overlay failure on web
- **WHEN** in Chrome a style overlay has a layer that names a source that neither the style nor a style overlay has
- **THEN** the failure callback receives one `MapigradeOverlayException` with the failure `sourceMissing`
