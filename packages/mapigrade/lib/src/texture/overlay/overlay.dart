// Overlays: the sources, style layers and style images that Dart adds to the
// map's style, and the pure parts of installing them among the style's layers.
// A port of `src/core/overlay.h` for web (design D458 of the
// add-web-map-features change); the C++ core keeps its own copy, and the
// tests of both cover the same cases.
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';

/// The kind of an overlay's source.
enum SourceKind {
  /// A source of any type, replaced when its JSON changes.
  json,

  /// A GeoJSON source whose JSON has empty data, and whose data is set apart
  /// from it.
  geoJson,
}

/// The kind of an overlay failure; its index is the `failure` of
/// `OverlayFailed`.
enum OverlayFailure {
  /// The style has a source, layer or image with the ID of an overlay's.
  idConflict,

  /// A layer of an overlay names a source that nothing has.
  sourceMissing,

  /// The style has no layer to place an overlay below.
  anchorMissing,

  /// MapLibre rejected a source, layer or image of an overlay.
  rejected,
}

/// Where an overlay's layers go; its index is the `placementKind` of
/// `setOverlayLayers`.
enum PlacementKind {
  /// Below the style's labels, and below its 3D buildings.
  belowLabels,

  /// Below a style layer.
  belowLayer,

  /// Above every layer.
  top,
}

/// An overlay's placement: [belowLayerId] is set for
/// [PlacementKind.belowLayer].
final class Placement {
  /// A placement of [kind], below [belowLayerId] for
  /// [PlacementKind.belowLayer].
  const Placement(this.kind, [this.belowLayerId = '']);

  /// The kind.
  final PlacementKind kind;

  /// The layer to place the overlay below.
  final String belowLayerId;

  @override
  bool operator ==(Object other) =>
      other is Placement &&
      other.kind == kind &&
      other.belowLayerId == belowLayerId;

  @override
  int get hashCode => Object.hash(kind, belowLayerId);

  @override
  String toString() => 'Placement($kind, $belowLayerId)';
}

/// Overlays at the same anchor are drawn in increasing order key: the child's
/// index among the map's children, then the registration sequence.
final class OrderKey implements Comparable<OrderKey> {
  /// The key of the child [child] registered as [seq].
  const OrderKey([this.child = 0, this.seq = 0]);

  /// The child's index among the map's children.
  final int child;

  /// The registration sequence.
  final int seq;

  @override
  int compareTo(OrderKey other) {
    final byChild = child.compareTo(other.child);
    return byChild != 0 ? byChild : seq.compareTo(other.seq);
  }

  @override
  bool operator ==(Object other) =>
      other is OrderKey && other.child == child && other.seq == seq;

  @override
  int get hashCode => Object.hash(child, seq);
}

/// One entry of the style's layer list.
final class StyleLayer {
  /// The layer [id] of the type [type].
  const StyleLayer(this.id, this.type);

  /// The layer's ID.
  final String id;

  /// The layer's type, such as `symbol`.
  final String type;

  @override
  bool operator ==(Object other) =>
      other is StyleLayer && other.id == id && other.type == type;

  @override
  int get hashCode => Object.hash(id, type);

  @override
  String toString() => '$id:$type';
}

/// Where an overlay's layers go: before the layer [before], or on top when
/// [before] is empty. [missing] is set when a [PlacementKind.belowLayer] ID
/// isn't in the style.
final class Anchor {
  /// Before [before], or on top when it is empty.
  const Anchor([this.before = '', this.missing = false]);

  /// The layer to place the overlay's layers before.
  final String before;

  /// Whether the layer of a [PlacementKind.belowLayer] isn't in the style.
  final bool missing;

  @override
  bool operator ==(Object other) =>
      other is Anchor && other.before == before && other.missing == missing;

  @override
  int get hashCode => Object.hash(before, missing);

  @override
  String toString() => 'Anchor($before, missing: $missing)';
}

/// The anchor of [placement] in [style], the style's own layers in style
/// order, without the layers that overlays added.
Anchor computeAnchor(List<StyleLayer> style, Placement placement) {
  switch (placement.kind) {
    case PlacementKind.top:
      return const Anchor();
    case PlacementKind.belowLayer:
      for (final layer in style) {
        if (layer.id == placement.belowLayerId) return Anchor(layer.id);
      }
      return const Anchor('', true);
    case PlacementKind.belowLabels:
      break;
  }
  // The layer after the last layer that isn't a symbol layer, or the first
  // layer when every layer is one; a fill-extrusion layer before it is the
  // anchor instead, so that 3D buildings are drawn above the overlay.
  if (style.isEmpty) return const Anchor();
  var next = 0;
  for (var i = 0; i < style.length; ++i) {
    if (style[i].type != 'symbol') next = i + 1;
  }
  for (var i = 0; i < next; ++i) {
    if (style[i].type == 'fill-extrusion') return Anchor(style[i].id);
  }
  if (next == style.length) return const Anchor();
  return Anchor(style[next].id);
}

/// An overlay whose layers the map should have: its layer IDs in draw order.
final class OverlayLayout {
  /// The overlay [id] with its order key, placement and layer IDs.
  const OverlayLayout(this.id, this.order, this.placement, this.layerIds);

  /// The overlay's ID.
  final int id;

  /// The overlay's order key.
  final OrderKey order;

  /// The overlay's placement.
  final Placement placement;

  /// The overlay's layer IDs in draw order.
  final List<String> layerIds;
}

/// What a [LayerStep] does.
enum LayerAction {
  /// Add the layer.
  add,

  /// Move the layer.
  move,
}

/// One layer command of a [LayerPlan]: add the layer [index] of the overlay
/// [overlay], or move it, before the layer [before], or to the top when
/// [before] is empty.
final class LayerStep {
  /// A step of [action] on the layer [index] of [overlay], [id], before
  /// [before].
  const LayerStep(this.action, this.overlay, this.index, this.id, this.before);

  /// Add or move.
  final LayerAction action;

  /// The overlay's ID.
  final int overlay;

  /// The layer's index among the overlay's layers.
  final int index;

  /// The layer's ID.
  final String id;

  /// The layer to place it before, or empty for the top.
  final String before;

  @override
  bool operator ==(Object other) =>
      other is LayerStep &&
      other.action == action &&
      other.overlay == overlay &&
      other.index == index &&
      other.id == id &&
      other.before == before;

  @override
  int get hashCode => Object.hash(action, overlay, index, id, before);

  @override
  String toString() => '${action.name} $id before "$before"';
}

/// The layer commands of [planLayers].
final class LayerPlan {
  /// In execution order. Each step's `before` names a style layer or a layer
  /// that is in the style when the step runs.
  final steps = <LayerStep>[];

  /// Distinct [PlacementKind.belowLayer] IDs that the style lacks, in the
  /// order of the overlays.
  final missingLayerIds = <String>[];
}

/// Plans the layer commands that put the layers of [overlays] at their anchors
/// in [current], the style's layer list, in order of the overlays' order keys,
/// with a later key above an earlier one. [overlayLayers] are the IDs in
/// [current] that overlays added, each a layer of [overlays]; every other
/// entry is a layer of the style. A layer that [current] lacks is added, and a
/// layer that isn't directly below the layer it belongs below is moved. The
/// plan is idempotent: planned against the list it produces, it is empty.
LayerPlan planLayers(
  List<StyleLayer> current,
  Set<String> overlayLayers,
  List<OverlayLayout> overlays,
) {
  final plan = LayerPlan();
  final style = <StyleLayer>[];
  final ids = <String>[];
  for (final layer in current) {
    ids.add(layer.id);
    if (!overlayLayers.contains(layer.id)) style.add(layer);
  }

  // The overlays of each anchor, in increasing order key. The anchors in the
  // order of their IDs, as std::map orders them.
  final groups = SplayTreeMap<String, List<OverlayLayout>>();
  final missing = <String>{};
  for (final overlay in overlays) {
    final anchor = computeAnchor(style, overlay.placement);
    if (anchor.missing && missing.add(overlay.placement.belowLayerId)) {
      plan.missingLayerIds.add(overlay.placement.belowLayerId);
    }
    (groups[anchor.before] ??= []).add(overlay);
  }

  for (final MapEntry(key: anchor, value: group) in groups.entries) {
    _stableSort(group, (a, b) => a.order.compareTo(b.order));
    // From the top of the group down, each layer goes directly below the one
    // above it.
    var before = anchor;
    for (final overlay in group.reversed) {
      final layers = overlay.layerIds;
      for (var i = layers.length - 1; i >= 0; --i) {
        final id = layers[i];
        final at = ids.indexOf(id);
        final present = at >= 0;
        final inPlace =
            present &&
            (before.isEmpty
                ? at + 1 == ids.length
                : at + 1 < ids.length && ids[at + 1] == before);
        if (!inPlace) {
          if (present) ids.removeAt(at);
          ids.insert(before.isEmpty ? ids.length : ids.indexOf(before), id);
          plan.steps.add(
            LayerStep(
              present ? LayerAction.move : LayerAction.add,
              overlay.id,
              i,
              id,
              before,
            ),
          );
        }
        before = id;
      }
    }
  }
  return plan;
}

void _stableSort<T>(List<T> list, int Function(T a, T b) compare) {
  final indexed = [for (var i = 0; i < list.length; ++i) (i, list[i])];
  indexed.sort((a, b) {
    final byValue = compare(a.$2, b.$2);
    return byValue != 0 ? byValue : a.$1.compareTo(b.$1);
  });
  for (var i = 0; i < list.length; ++i) {
    list[i] = indexed[i].$2;
  }
}

/// A layer of an overlay: its ID, the source it names, and its JSON.
final class OverlayLayerSpec {
  /// The layer [id] that names [source], with the JSON [json].
  const OverlayLayerSpec(this.id, this.source, this.json);

  /// The layer's ID.
  final String id;

  /// The source that the layer names, or empty.
  final String source;

  /// The layer's JSON object.
  final String json;

  @override
  bool operator ==(Object other) =>
      other is OverlayLayerSpec &&
      other.id == id &&
      other.source == source &&
      other.json == json;

  @override
  int get hashCode => Object.hash(id, source, json);
}

/// A style image of an overlay: premultiplied RGBA pixels.
final class OverlayImage {
  /// An image of [width] by [height] [pixels].
  const OverlayImage({
    required this.pixels,
    required this.width,
    required this.height,
    required this.pixelRatio,
    required this.sdf,
  });

  /// The premultiplied RGBA pixels, row by row.
  final Uint8List pixels;

  /// The width in pixels.
  final int width;

  /// The height in pixels.
  final int height;

  /// The image's pixel ratio.
  final double pixelRatio;

  /// Whether the image is a signed distance field.
  final bool sdf;
}

/// The layers and placement of `setOverlayLayers`, or null for invalid
/// arguments: an unknown placement kind, [PlacementKind.belowLayer] without a
/// layer ID, or [layersJson] that isn't an array of objects, each with a
/// unique, non-empty string `id` and, if it has one, a string `source`.
({List<OverlayLayerSpec> layers, Placement placement})? overlayLayersOf(
  String layersJson,
  int placementKind,
  String? belowLayerId,
) {
  if (placementKind < 0 || placementKind >= PlacementKind.values.length) {
    return null;
  }
  final kind = PlacementKind.values[placementKind];
  if (kind == PlacementKind.belowLayer &&
      (belowLayerId == null || belowLayerId.isEmpty)) {
    return null;
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(layersJson);
  } on FormatException {
    return null;
  }
  if (decoded is! List) return null;
  final layers = <OverlayLayerSpec>[];
  for (final layer in decoded) {
    if (layer is! Map<String, Object?>) return null;
    final id = layer['id'];
    final source = layer['source'];
    if (id is! String || id.isEmpty) return null;
    if (layer.containsKey('source') && source is! String) return null;
    if (layers.any((other) => other.id == id)) return null;
    layers.add(
      OverlayLayerSpec(id, source as String? ?? '', jsonEncode(layer)),
    );
  }
  return (
    layers: layers,
    placement: Placement(
      kind,
      kind == PlacementKind.belowLayer ? belowLayerId! : '',
    ),
  );
}

/// The properties of `setOverlayLayerProperties` as names and JSON values, or
/// null when [propertiesJson] isn't a JSON object with non-empty names.
List<(String, String)>? overlayLayerPropertiesOf(String propertiesJson) {
  final Object? decoded;
  try {
    decoded = jsonDecode(propertiesJson);
  } on FormatException {
    return null;
  }
  if (decoded is! Map<String, Object?>) return null;
  final properties = <(String, String)>[];
  for (final MapEntry(:key, :value) in decoded.entries) {
    if (key.isEmpty) return null;
    properties.add((key, jsonEncode(value)));
  }
  return properties;
}

/// Why the arguments of `setOverlaySource` are invalid, or null.
String? invalidOverlaySource(
  String sourceId,
  bool geoJson,
  String sourceJson,
  Uint8List? data,
) {
  if (sourceId.isEmpty) return 'the source ID is empty';
  if (sourceJson.isEmpty) return 'the source JSON is empty';
  if (data == null) return null;
  if (!geoJson) return 'only a GeoJSON source takes data';
  return data.isNotEmpty ? null : 'the GeoJSON is empty';
}

/// Whether the arguments of `setOverlayImage` are valid: a positive size,
/// width * height * 4 bytes, and a positive, finite pixel ratio.
bool validOverlayImage(
  Uint8List pixels,
  int width,
  int height,
  double pixelRatio,
) =>
    width > 0 &&
    height > 0 &&
    pixels.length == width * height * 4 &&
    pixelRatio > 0 &&
    pixelRatio.isFinite;
