import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'json_equality.dart';
import 'mapigrade_exception.dart';
import 'overlay_placement.dart';
import 'style_overlay/overlay_source.dart';
import 'texture/map_texture_controller.dart';

/// Keeps the overlays of the widgets below a map widget and sends them to
/// its map: each overlay's latest sources, style layers, style images,
/// placement and order key, from when the map exists. It never throws for a
/// map that doesn't exist or that is disposed; it gives failures of the map
/// to [report].
///
/// The IDs of sources, of layers and of images are each unique among the
/// overlays of the host (design D334 of the add-style-overlay change). An
/// overlay that is given an ID which another overlay has waits, because the
/// other overlay's widget can be one that Flutter removes later in the frame.
final class OverlayHost {
  /// A host that reports failures to [report].
  OverlayHost({required this.report});

  /// Called with each failure of an overlay.
  final void Function(MapigradeException exception) report;

  MapTextureController? _controller;
  final _registrations = <int, OverlayRegistration>{};
  final _sourceOwners = <String, OverlayRegistration>{};
  final _layerOwners = <String, OverlayRegistration>{};
  final _imageOwners = <String, OverlayRegistration>{};
  int _nextId = 1;
  int _nextSeq = 0;
  int _nextPolylineNumber = 1;

  /// A number for the IDs of a polyline layer that no other polyline layer
  /// of the host has.
  int takePolylineNumber() => _nextPolylineNumber++;

  /// Registers an overlay whose widget is the child [childIndex] of the map
  /// widget. Nothing is sent until [OverlayRegistration.update] is called.
  OverlayRegistration register({required int childIndex}) {
    final registration = OverlayRegistration._(
      this,
      _nextId++,
      _nextSeq++,
      childIndex,
    );
    _registrations[registration.id] = registration;
    return registration;
  }

  /// Sends every overlay to [controller] and sends later changes to it.
  void attach(MapTextureController controller) {
    final other = !identical(controller, _controller);
    _controller = controller;
    for (final registration in _registrations.values.toList()) {
      if (other) registration._forgetSent();
      registration._flush();
    }
  }

  /// Stops sending to the map; call before the map is disposed.
  void detach() => _controller = null;

  /// Whether an overlay of the host has a style layer with the ID [id].
  bool hasLayer(String id) => _layerOwners.containsKey(id);

  /// The exception to report for [event], or null for a failure that isn't
  /// one: a layer that names a source of another overlay which the map
  /// hadn't received yet when it planned the layer.
  MapigradeOverlayException? exceptionOf(OverlayFailed event) {
    final failure = switch (event.failure) {
      0 => MapigradeOverlayFailure.idConflict,
      1 => MapigradeOverlayFailure.sourceMissing,
      2 => MapigradeOverlayFailure.anchorMissing,
      _ => MapigradeOverlayFailure.rejected,
    };
    if (failure == MapigradeOverlayFailure.sourceMissing &&
        _sourceOwners.containsKey(event.id)) {
      return null;
    }
    return MapigradeOverlayException(failure, event.id, event.message);
  }
}

/// The IDs that a polyline layer gives its sources and layers in the map's
/// style. They start with the prefix that the package reserves.
@immutable
final class OverlayIds {
  /// The IDs of the polyline layer with the number [number] among the
  /// polyline layers of its map.
  const OverlayIds(this.number);

  /// The number of the polyline layer.
  final int number;

  /// The ID of the polyline layer's GeoJSON source [index].
  String sourceId(int index) => 'mapigrade-polyline-$number-source-$index';

  /// The ID of the polyline layer's style layer [index].
  String layerId(int index) => 'mapigrade-polyline-$number-$index';

  @override
  bool operator ==(Object other) =>
      other is OverlayIds && other.number == number;

  @override
  int get hashCode => number.hashCode;
}

/// One overlay of an [OverlayHost]: sources, style layers and style images
/// with the IDs that its widget gives them. The map draws the overlay's
/// layers once every source that they name exists, whatever the order of the
/// calls.
final class OverlayRegistration {
  OverlayRegistration._(this._host, this.id, this._seq, this._childIndex);

  final OverlayHost _host;
  final int _seq;

  /// The ID of the overlay in the map.
  final int id;

  int _childIndex;
  var _sources = const <String, OverlaySource>{};
  final _sourceJson = <String, String>{};
  // The encoded data of the GeoJSON sources whose data wasn't sent yet.
  final _encodedData = <String, Uint8List>{};
  var _layers = const <_Layer>[];
  var _imageIds = const <String>{};
  final _images = <String, _Image>{};
  OverlayPlacement _placement = const OverlayPlacement.belowLabels();
  bool _updated = false;
  bool _claimed = true;
  bool _waiting = false;
  bool _removed = false;

  final _sentSources = <String, ({String json, Object? data})>{};
  final _sentImages = <String, _Image>{};
  List<_Layer>? _sentLayers;
  OverlayPlacement? _sentPlacement;
  int? _sentChildIndex;

  /// Sets the overlay's sources by ID, its style layers in draw order, the
  /// IDs of its style images, and its placement, and sends what changed to
  /// the map (design D338, D339).
  ///
  /// Each layer needs an `id` that is a `String`, unique among [layers].
  /// Throws a [JsonUnsupportedObjectError] for a value that can't be encoded
  /// as JSON; then nothing is changed or sent.
  ///
  /// When another overlay of the host has a source, a layer or an image with
  /// an ID given here, nothing is sent and [isWaiting] is true: call
  /// [claimWaiting] after the frame, when an overlay whose widget was
  /// removed in the frame has given up its IDs.
  void update({
    required Map<String, OverlaySource> sources,
    required List<Map<String, Object?>> layers,
    Set<String> imageIds = const {},
    required OverlayPlacement placement,
  }) {
    if (_removed) return;
    final newLayers = [for (final layer in layers) _Layer.of(layer)];
    final layerIds = [for (final layer in newLayers) layer.id];
    final taken = _takenId(sources.keys, layerIds, imageIds);

    final sourceJson = <String, String>{};
    final encoded = <String, Uint8List>{};
    for (final MapEntry(key: sourceId, value: source) in sources.entries) {
      final old = _sources[sourceId];
      sourceJson[sourceId] = old != null && source == old
          ? _sourceJson[sourceId]!
          : source.sourceJson;
      if (!source.isGeoJson) continue;
      if (old != null && identical(old.data, source.data)) {
        if (_encodedData[sourceId] case final waiting?) {
          encoded[sourceId] = waiting;
        }
      } else {
        encoded[sourceId] = source.encodeData();
      }
    }

    _release();
    _sources = Map.of(sources);
    _sourceJson
      ..clear()
      ..addAll(sourceJson);
    _encodedData
      ..clear()
      ..addAll(encoded);
    _layers = newLayers;
    _imageIds = Set.of(imageIds);
    _images.removeWhere((id, image) => !imageIds.contains(id));
    _placement = placement;
    _updated = true;
    _waiting = taken != null;
    _claimed = taken == null;
    if (_claimed) {
      _claim();
      _flush();
    }
  }

  /// Whether the overlay waits for IDs that another overlay of the host had
  /// at the last [update] or [retake].
  bool get isWaiting => _waiting;

  /// Takes the IDs that the overlay waits for and sends the overlay to the
  /// map. Throws a [StateError] that names the ID when another overlay of
  /// the host still has one.
  void claimWaiting() {
    if (_removed || !_waiting) return;
    if (_takenId(_sources.keys, _layers.map((l) => l.id), _imageIds)
        case final taken?) {
      throw StateError(
        'the ${taken.kind} ID "${taken.id}" is used by another overlay of '
        'the same map',
      );
    }
    _waiting = false;
    _claimed = true;
    _claim();
    _flush();
  }

  /// Sets the pixels of the style image [imageId], one of the image IDs
  /// given to [update]: premultiplied RGBA, [width] by [height] pixels. The
  /// map has the image until an [update] without its ID.
  void setImage(
    String imageId, {
    required Uint8List pixels,
    required int width,
    required int height,
    required double pixelRatio,
    required bool sdf,
  }) {
    if (_removed || !_imageIds.contains(imageId)) return;
    _images[imageId] = _Image(pixels, width, height, pixelRatio, sdf);
    _flush();
  }

  /// Sets the index of the overlay's widget among the map widget's children,
  /// the first part of the overlay's order key.
  set childIndex(int value) {
    if (_removed || value == _childIndex) return;
    _childIndex = value;
    _flush();
  }

  /// Gives up the overlay's IDs, so that an overlay inserted in the same
  /// frame can take them; call when the overlay's widget is deactivated. The
  /// map keeps the overlay until [remove].
  void release() {
    if (_removed || !_claimed) return;
    _release();
    _claimed = false;
  }

  /// Takes the overlay's IDs again; call when the overlay's widget is
  /// activated again. When another overlay took one meanwhile, [isWaiting]
  /// is true.
  void retake() {
    if (_removed || _claimed || _waiting) return;
    if (_takenId(_sources.keys, _layers.map((l) => l.id), _imageIds) != null) {
      _waiting = true;
      return;
    }
    _claimed = true;
    _claim();
  }

  /// Removes the overlay from the map.
  void remove() {
    if (_removed) return;
    if (_claimed) _release();
    _removed = true;
    _host._registrations.remove(id);
    final controller = _host._controller;
    if (controller == null || !_sent) return;
    _call(
      'map_texture_overlay_remove',
      'overlay $id',
      () => controller.removeOverlay(id),
    );
  }

  bool get _sent =>
      _sentLayers != null || _sentSources.isNotEmpty || _sentImages.isNotEmpty;

  // An ID among these that another overlay of the host has, or null.
  ({String kind, String id})? _takenId(
    Iterable<String> sourceIds,
    Iterable<String> layerIds,
    Iterable<String> imageIds,
  ) {
    for (final (kind, owners, ids) in [
      ('source', _host._sourceOwners, sourceIds),
      ('layer', _host._layerOwners, layerIds),
      ('image', _host._imageOwners, imageIds),
    ]) {
      for (final id in ids) {
        final owner = owners[id];
        if (owner != null && !identical(owner, this)) {
          return (kind: kind, id: id);
        }
      }
    }
    return null;
  }

  void _claim() {
    for (final id in _sources.keys) {
      _host._sourceOwners[id] = this;
    }
    for (final layer in _layers) {
      _host._layerOwners[layer.id] = this;
    }
    for (final id in _imageIds) {
      _host._imageOwners[id] = this;
    }
  }

  void _release() {
    for (final owners in [
      _host._sourceOwners,
      _host._layerOwners,
      _host._imageOwners,
    ]) {
      owners.removeWhere((id, owner) => identical(owner, this));
    }
  }

  void _forgetSent() {
    _sentSources.clear();
    _sentImages.clear();
    _sentLayers = null;
    _sentPlacement = null;
    _sentChildIndex = null;
  }

  // Images, then sources, then layers, so that the map never has a layer
  // whose source it wasn't given; then what the overlay no longer has.
  void _flush() {
    final controller = _host._controller;
    if (controller == null || _removed || !_updated || _waiting) return;
    _flushImages(controller);
    _flushSources(controller);
    _flushLayers(controller);
    for (final sourceId in _sentSources.keys.toList()) {
      if (_sources.containsKey(sourceId)) continue;
      _sentSources.remove(sourceId);
      _call(
        'map_texture_overlay_remove_source',
        sourceId,
        () => controller.removeOverlaySource(id, sourceId),
      );
    }
    for (final imageId in _sentImages.keys.toList()) {
      if (_images.containsKey(imageId)) continue;
      _sentImages.remove(imageId);
      _call(
        'map_texture_overlay_remove_image',
        imageId,
        () => controller.removeOverlayImage(id, imageId),
      );
    }
  }

  void _flushImages(MapTextureController controller) {
    for (final MapEntry(key: imageId, value: image) in _images.entries) {
      if (identical(_sentImages[imageId], image)) continue;
      _sentImages[imageId] = image;
      _call(
        'map_texture_overlay_set_image',
        imageId,
        () => controller.setOverlayImage(
          id,
          imageId,
          pixels: image.pixels,
          width: image.width,
          height: image.height,
          pixelRatio: image.pixelRatio,
          sdf: image.sdf,
        ),
      );
    }
  }

  void _flushSources(MapTextureController controller) {
    for (final MapEntry(key: sourceId, value: source) in _sources.entries) {
      final json = _sourceJson[sourceId]!;
      final sent = _sentSources[sourceId];
      final sendData =
          source.isGeoJson &&
          (sent == null || !identical(sent.data, source.data));
      if (sent != null && sent.json == json && !sendData) continue;
      final data = sendData
          ? _encodedData.remove(sourceId) ?? source.encodeData()
          : null;
      _sentSources[sourceId] = (json: json, data: source.data);
      _call(
        'map_texture_overlay_set_source',
        sourceId,
        () => controller.setOverlaySource(
          id,
          sourceId,
          sourceJson: json,
          geoJson: source.isGeoJson,
          data: data,
        ),
      );
    }
  }

  void _flushLayers(MapTextureController controller) {
    final sent = _sentLayers;
    final moved =
        _sentPlacement != _placement || _sentChildIndex != _childIndex;
    // The changed properties of each layer, or null when a layer must be
    // replaced or the list changed.
    final changes = sent == null ? null : _propertyChanges(sent, _layers);
    if (changes != null) {
      for (final MapEntry(key: index, value: properties) in changes.entries) {
        final layer = _layers[index];
        _call(
          'map_texture_overlay_set_layer_properties',
          layer.id,
          () => controller.setOverlayLayerProperties(
            id,
            layer.id,
            layerJson: layer.json,
            propertiesJson: jsonEncode(properties),
          ),
        );
      }
    }
    _sentLayers = _layers;
    if (changes != null && !moved) return;
    _sentPlacement = _placement;
    _sentChildIndex = _childIndex;
    _call(
      'map_texture_overlay_set_layers',
      'overlay $id',
      () => controller.setOverlayLayers(
        id,
        layersJson: '[${_layers.map((layer) => layer.json).join(',')}]',
        placementKind: _placement.kind,
        belowLayerId: _placement.belowLayerId,
        orderChild: _childIndex,
        orderSeq: _seq,
      ),
    );
  }

  void _call(String operation, String target, void Function() call) {
    try {
      call();
    } on MapTextureDisposedException {
      // The map is disposed, and the overlay with it.
    } on MapTextureException catch (e) {
      _host.report(
        MapigradeRenderException('$operation ($target) failed: ${e.message}'),
      );
    }
  }
}

/// One style layer of an overlay: its ID, its JSON text, and its members
/// decoded from that text, so that later changes to the application's map
/// don't change it.
final class _Layer {
  _Layer._(this.id, this.json, this.members);

  factory _Layer.of(Map<String, Object?> layer) {
    final json = jsonEncode(layer);
    return _Layer._(
      layer['id']! as String,
      json,
      (jsonDecode(json) as Map).cast<String, Object?>(),
    );
  }

  final String id;
  final String json;
  final Map<String, Object?> members;
}

final class _Image {
  _Image(this.pixels, this.width, this.height, this.pixelRatio, this.sdf);

  final Uint8List pixels;
  final int width;
  final int height;
  final double pixelRatio;
  final bool sdf;
}

// The members of a layer that the map sets as properties of the layer, other
// than the properties in `paint` and `layout`.
const _propertyMembers = {'filter', 'minzoom', 'maxzoom'};

/// The properties to set on each layer of [layers] that differs from the
/// layer at its index in [sent], by index, with null for a property that the
/// layer no longer has. Null when the lists differ in more than properties:
/// in their IDs or order, or in a member of a layer that isn't a property,
/// such as `type`, `source` or `source-layer` (design D338).
Map<int, Map<String, Object?>>? _propertyChanges(
  List<_Layer> sent,
  List<_Layer> layers,
) {
  if (sent.length != layers.length) return null;
  final changes = <int, Map<String, Object?>>{};
  for (var i = 0; i < layers.length; i++) {
    if (sent[i].id != layers[i].id) return null;
    if (sent[i].json == layers[i].json) continue;
    final before = sent[i].members;
    final after = layers[i].members;
    final properties = <String, Object?>{};
    for (final member in {...before.keys, ...after.keys}) {
      final old = before[member];
      final value = after[member];
      if (jsonEquals(old, value)) continue;
      if (_propertyMembers.contains(member)) {
        properties[member] = value;
      } else if ((member == 'paint' || member == 'layout') &&
          old is Map<String, Object?>? &&
          value is Map<String, Object?>?) {
        for (final name in {...?old?.keys, ...?value?.keys}) {
          if (jsonEquals(old?[name], value?[name])) continue;
          properties[name] = value?[name];
        }
      } else {
        return null;
      }
    }
    if (properties.isNotEmpty) changes[i] = properties;
  }
  return changes;
}

/// Provides the [OverlayHost] of the nearest map widget to the widgets
/// below its children.
class OverlayHostScope extends InheritedWidget {
  /// Provides [host] to [child].
  const OverlayHostScope({super.key, required this.host, required super.child});

  /// The host.
  final OverlayHost host;

  /// The host of the nearest scope above [context], or null without one.
  static OverlayHost? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<OverlayHostScope>()?.host;

  @override
  bool updateShouldNotify(OverlayHostScope oldWidget) => host != oldWidget.host;
}

/// Gives the widgets below a child of a map widget the child's index.
class OverlayChildIndex extends InheritedWidget {
  /// Wraps [child], which is the child [index] of the map widget.
  const OverlayChildIndex({
    super.key,
    required this.index,
    required super.child,
  });

  /// The index of the child in the map widget's children.
  final int index;

  /// The index of the nearest child above [context], or 0 without one. With
  /// [listen], the element rebuilds when the index changes.
  static int of(BuildContext context, {bool listen = true}) {
    final widget = listen
        ? context.dependOnInheritedWidgetOfExactType<OverlayChildIndex>()
        : context.getInheritedWidgetOfExactType<OverlayChildIndex>();
    return widget?.index ?? 0;
  }

  @override
  bool updateShouldNotify(OverlayChildIndex oldWidget) =>
      index != oldWidget.index;
}
