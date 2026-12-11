// The overlays that a map keeps, and the plan of the operations that install
// them in the style. A port of `src/core/overlay_state.h` for web (design D458
// of the add-web-map-features change).
import 'dart:collection';
import 'dart:typed_data';

import 'overlay.dart';

/// The kind of an [OverlayOp].
enum OverlayOpKind {
  /// Remove the style layer [OverlayOp.id].
  removeLayer,

  /// Remove the style source [OverlayOp.id].
  removeSource,

  /// Remove the style image [OverlayOp.id].
  removeImage,

  /// Report [OverlayOp.failure] for [OverlayOp.id].
  report,

  /// Set the style image [OverlayOp.id] to [OverlayOp.image].
  setImage,

  /// Add the source [OverlayOp.id] with the JSON [OverlayOp.json].
  addSource,

  /// Set the data of the GeoJSON source [OverlayOp.id] to [OverlayOp.data].
  setSourceData,

  /// Set the stored feature state of the source [OverlayOp.id] again.
  restoreFeatureState,

  /// Add the layer [OverlayOp.json] before [OverlayOp.before].
  addLayer,

  /// Move the layer [OverlayOp.id] before [OverlayOp.before].
  moveLayer,

  /// Set the property [OverlayOp.name] of the layer [OverlayOp.id] to the
  /// JSON value [OverlayOp.json].
  setLayerProperty,
}

/// One operation of an [OverlayPlan], or a failure to report.
final class OverlayOp {
  /// An operation of [kind] on [id].
  OverlayOp(this.kind, this.id);

  /// What to do.
  final OverlayOpKind kind;

  /// The layer, source or image ID; for [OverlayOpKind.report], the ID that
  /// the failure names; for [OverlayOpKind.restoreFeatureState], the source
  /// ID.
  final String id;

  /// For [OverlayOpKind.report].
  OverlayFailure failure = OverlayFailure.idConflict;

  /// For [OverlayOpKind.addSource], the source's JSON; for
  /// [OverlayOpKind.addLayer], the layer's JSON object; for
  /// [OverlayOpKind.setLayerProperty], the value as JSON.
  String json = '';

  /// For [OverlayOpKind.setLayerProperty], the property's name.
  String name = '';

  /// For [OverlayOpKind.setSourceData].
  Uint8List? data;

  /// For [OverlayOpKind.setImage].
  OverlayImage? image;

  /// For [OverlayOpKind.addLayer] and [OverlayOpKind.moveLayer], the layer to
  /// place it before, or empty for the top.
  String before = '';

  /// The overlay, for the operations whose rejection names it.
  int overlayId = 0;

  /// The version of the source, layer or image, which a rejection names.
  int version = 0;

  @override
  String toString() => '${kind.name} $id';
}

/// The operations that make the style match the kept overlays, in the order
/// to perform them.
final class OverlayPlan {
  /// The operations.
  final ops = <OverlayOp>[];
}

/// What the plan reads of the loaded style: its layers in style order and the
/// IDs of its sources, each including what overlays added.
final class StyleSnapshot {
  /// A style with [layers] and [sources].
  const StyleSnapshot(this.layers, this.sources);

  /// The layers in style order.
  final List<StyleLayer> layers;

  /// The source IDs.
  final Set<String> sources;
}

final class _Source {
  SourceKind kind = SourceKind.json;
  String json = '';
  int version = 0;
  Uint8List? data;
  int dataVersion = 0;
}

final class _Layer {
  _Layer(this.spec, this.version);

  OverlayLayerSpec spec;
  int version;
}

final class _Image {
  _Image(this.image, this.version);

  OverlayImage image;
  int version;
}

final class _Overlay {
  final sources = SplayTreeMap<String, _Source>();
  var layers = <_Layer>[];
  final images = SplayTreeMap<String, _Image>();
  Placement placement = const Placement(PlacementKind.belowLabels);
  OrderKey order = const OrderKey();
  // The version of the last change to the overlay's sources, layers or
  // images, other than GeoJSON data.
  int change = 0;
  // The `change` at which MapLibre rejected a source, layer or image of the
  // overlay since the last style load, or 0. The overlay isn't installed until
  // it changes or a style loads, so the rejection is reported once.
  int rejected = 0;
}

enum _ImageCheck { pending, free, taken }

final class _InstalledSource {
  _InstalledSource(this.overlay, this.version, this.dataVersion);

  final int overlay;
  final int version;
  int dataVersion;
}

final class _InstalledLayer {
  _InstalledLayer(this.overlay, this.version, this.source);

  final int overlay;
  int version;
  final String source;
}

final class _InstalledImage {
  _InstalledImage(this.overlay, this.version);

  final int overlay;
  int version;
}

/// The overlays of a map, and what of them the map installed in the style
/// since the last style load.
///
/// Each version is unique among every source, layer and image of the map, so
/// an installed version equal to a kept one is the same content.
final class OverlayState {
  final _overlays = SplayTreeMap<int, _Overlay>();
  final _installedSources = SplayTreeMap<String, _InstalledSource>();
  final _installedLayers = SplayTreeMap<String, _InstalledLayer>();
  final _installedImages = SplayTreeMap<String, _InstalledImage>();
  // Whether the style has an image with the ID of an overlay's image, looked
  // up once per style load.
  final _imageChecks = <String, _ImageCheck>{};
  bool _spritesSettled = true;
  int _nextVersion = 0;
  // Whether the overlays changed since the style's lists were last queried.
  bool _dirty = false;
  // Whether a style has loaded; before that, there is nothing to place the
  // overlays in.
  bool _styleLoaded = false;
  // The failures reported since the last style load.
  final _reported = <(OverlayFailure, String)>{};
  // The IDs of the sources that overlays had since the last style load. A
  // layer that names one waits without a report after the source's overlay
  // removed it.
  final _seenSources = <String>{};

  /// Sets the source [sourceId] of the overlay [id]. Returns the operations to
  /// perform at once: new [data] of an installed GeoJSON source. Every other
  /// change waits for [plan].
  List<OverlayOp> setSource(
    int id,
    String sourceId,
    SourceKind kind,
    String json,
    Uint8List? data,
  ) {
    final now = <OverlayOp>[];
    final overlay = _overlays.putIfAbsent(id, _Overlay.new);
    _seenSources.add(sourceId);
    final source = overlay.sources.putIfAbsent(sourceId, _Source.new);
    final jsonChanged =
        source.version == 0 || source.kind != kind || source.json != json;
    if (jsonChanged) {
      source.kind = kind;
      source.json = json;
      source.version = ++_nextVersion;
      if (source.kind != SourceKind.geoJson) source.data = null;
      _changed(overlay);
    }
    if (data != null && source.kind == SourceKind.geoJson) {
      source.data = data;
      source.dataVersion = ++_nextVersion;
      final installed = _installedSources[sourceId];
      if (installed != null && installed.version == source.version) {
        installed.dataVersion = source.dataVersion;
        _setSourceData(now, id, sourceId, source);
      } else {
        _dirty = true;
      }
    }
    return now;
  }

  /// Removes the source [sourceId] of the overlay [id].
  List<OverlayOp> removeSource(int id, String sourceId) {
    final overlay = _overlays[id];
    if (overlay != null && overlay.sources.remove(sourceId) != null) {
      _changed(overlay);
    }
    return const [];
  }

  /// Removes the image [imageId] of the overlay [id].
  List<OverlayOp> removeImage(int id, String imageId) {
    final overlay = _overlays[id];
    if (overlay != null && overlay.images.remove(imageId) != null) {
      _changed(overlay);
    }
    return const [];
  }

  /// Removes the overlay [id].
  List<OverlayOp> remove(int id) {
    if (_overlays.remove(id) != null) _dirty = true;
    return const [];
  }

  /// Sets the JSON of the layer [layerId] of the overlay [id] to [layerJson],
  /// with the changed [properties], each a name and a JSON value. Returns the
  /// operations to perform at once: the properties of an installed layer.
  List<OverlayOp> setLayerProperties(
    int id,
    String layerId,
    String layerJson,
    List<(String, String)> properties,
  ) {
    final now = <OverlayOp>[];
    final overlay = _overlays[id];
    if (overlay == null) return now;
    for (final layer in overlay.layers) {
      if (layer.spec.id != layerId) continue;
      final before = layer.version;
      layer.spec = OverlayLayerSpec(
        layer.spec.id,
        layer.spec.source,
        layerJson,
      );
      layer.version = ++_nextVersion;
      overlay.change = layer.version;
      final installed = _installedLayers[layer.spec.id];
      if (installed == null || installed.version != before) {
        _dirty = true;
        return now;
      }
      installed.version = layer.version;
      for (final (name, value) in properties) {
        now.add(
          OverlayOp(OverlayOpKind.setLayerProperty, layer.spec.id)
            ..name = name
            ..json = value
            ..overlayId = id
            ..version = layer.version,
        );
      }
      return now;
    }
    return now;
  }

  /// Sets the image [imageId] of the overlay [id]. Returns the operations to
  /// perform at once: the new pixels of an installed image.
  List<OverlayOp> setImage(int id, String imageId, OverlayImage image) {
    final now = <OverlayOp>[];
    final overlay = _overlays.putIfAbsent(id, _Overlay.new);
    final kept = overlay.images[imageId];
    final version = ++_nextVersion;
    if (kept == null) {
      overlay.images[imageId] = _Image(image, version);
    } else {
      kept
        ..image = image
        ..version = version;
    }
    overlay.change = version;
    final installed = _installedImages[imageId];
    if (installed != null && installed.overlay == id) {
      installed.version = version;
      _setImage(now, id, imageId, overlay.images[imageId]!);
    } else {
      _dirty = true;
    }
    return now;
  }

  /// Sets the layers, placement and order key of the overlay [id]. A layer
  /// whose JSON is unchanged keeps its version, so that it is moved, not
  /// added again.
  List<OverlayOp> setLayers(
    int id,
    List<OverlayLayerSpec> layers,
    Placement placement,
    OrderKey order,
  ) {
    final overlay = _overlays.putIfAbsent(id, _Overlay.new);
    final updated = <_Layer>[];
    var changed = layers.length != overlay.layers.length;
    for (var i = 0; i < layers.length; ++i) {
      var version = 0;
      for (final old in overlay.layers) {
        if (old.spec == layers[i]) version = old.version;
      }
      if (version == 0) version = ++_nextVersion;
      changed = changed || overlay.layers[i].version != version;
      updated.add(_Layer(layers[i], version));
    }
    overlay.layers = updated;
    if (changed) _changed(overlay);
    overlay
      ..placement = placement
      ..order = order;
    _dirty = true;
    return const [];
  }

  /// A style loaded, which removed every source, layer and image that the map
  /// added.
  void styleLoaded() {
    _styleLoaded = true;
    _reported.clear();
    _seenSources.clear();
    _imageChecks.clear();
    _installedSources.clear();
    _installedLayers.clear();
    _installedImages.clear();
    for (final overlay in _overlays.values) {
      overlay.rejected = 0;
      _seenSources.addAll(overlay.sources.keys);
    }
    _dirty = true;
  }

  /// Whether the style's sprites have loaded or failed; while they haven't,
  /// the images of overlays aren't checked against them.
  void setSpritesSettled(bool settled) {
    if (settled == _spritesSettled) return;
    _spritesSettled = settled;
    _dirty = true;
  }

  /// The IDs of the overlays' images to look up in the style, each returned
  /// once per style load.
  List<String> takeImagesToCheck() {
    final ids = <String>[];
    if (!_styleLoaded || !_spritesSettled) return ids;
    for (final overlay in _overlays.values) {
      for (final id in overlay.images.keys) {
        if (_installedImages.containsKey(id)) continue;
        if (!_imageChecks.containsKey(id)) {
          _imageChecks[id] = _ImageCheck.pending;
          ids.add(id);
        }
      }
    }
    return ids;
  }

  /// The style has an image [id] that no overlay added, or has none.
  void imageChecked(String id, bool inStyle) {
    if (!_imageChecks.containsKey(id)) return;
    _imageChecks[id] = inStyle ? _ImageCheck.taken : _ImageCheck.free;
    _dirty = true;
  }

  /// MapLibre rejected the source, layer or image [itemId] of the overlay
  /// [id] at the version [version], since the last style load. Returns
  /// whether to report it: once for each change of the overlay.
  bool rejected(int id, String itemId, int version) {
    final overlay = _overlays[id];
    if (overlay == null) return false;
    var current = overlay.sources[itemId]?.version == version;
    current = current || overlay.images[itemId]?.version == version;
    for (final layer in overlay.layers) {
      current =
          current || (layer.spec.id == itemId && layer.version == version);
    }
    if (!current || overlay.rejected == overlay.change) return false;
    overlay.rejected = overlay.change;
    _dirty = true;
    return true;
  }

  /// The style's lists arrived from before a style change, so the overlays
  /// need others.
  void markDirty() => _dirty = true;

  /// Whether the overlays changed since the style's lists were last queried,
  /// a style has loaded to place them in, and there is something to install
  /// or remove.
  bool get needsStyleLists {
    final work =
        _overlays.isNotEmpty ||
        _installedSources.isNotEmpty ||
        _installedLayers.isNotEmpty ||
        _installedImages.isNotEmpty;
    return _dirty && _styleLoaded && work;
  }

  /// The style's lists were queried.
  void styleListsRequested() => _dirty = false;

  /// The kind of each source of every overlay, by its ID.
  Map<String, SourceKind> sourceKinds() => {
    for (final overlay in _overlays.values)
      for (final MapEntry(:key, :value) in overlay.sources.entries)
        key: value.kind,
  };

  /// The operations that install the overlays in the style [style]. Updates
  /// the installed state as if each operation succeeds; [rejected] reports a
  /// rejection.
  OverlayPlan plan(StyleSnapshot style) {
    final plan = OverlayPlan();

    // The overlays that the style has room for.
    final eligible = SplayTreeSet<int>();
    for (final MapEntry(key: id, value: overlay) in _overlays.entries) {
      if (overlay.rejected != 0 && overlay.rejected == overlay.change) continue;
      final conflict = _conflict(overlay, style);
      if (conflict != null) {
        _report(plan, OverlayFailure.idConflict, conflict);
        continue;
      }
      if (_awaitsImageCheck(overlay) && !_hasInstalled(id)) continue;
      eligible.add(id);
    }

    // The sources and images to have, and the layers of the overlays whose
    // sources exist.
    final wantSources = SplayTreeMap<String, (int, _Source)>();
    final wantImages = SplayTreeMap<String, (int, _Image)>();
    for (final id in eligible) {
      final overlay = _overlays[id]!;
      for (final MapEntry(key: sourceId, value: source)
          in overlay.sources.entries) {
        wantSources[sourceId] = (id, source);
      }
      for (final MapEntry(key: imageId, value: image)
          in overlay.images.entries) {
        // An installed image was free when it was checked.
        if (_imageChecks[imageId] == _ImageCheck.free) {
          wantImages[imageId] = (id, image);
        }
      }
    }
    final wantLayers = <String, (int, _Layer)>{};
    final layouts = <OverlayLayout>[];
    for (final id in eligible) {
      final overlay = _overlays[id]!;
      String? missing;
      for (final layer in overlay.layers) {
        final source = layer.spec.source;
        final exists =
            source.isEmpty ||
            wantSources.containsKey(source) ||
            (style.sources.contains(source) &&
                !_installedSources.containsKey(source));
        if (!exists) missing ??= source;
      }
      if (missing != null) {
        if (!_seenSources.contains(missing)) {
          _report(plan, OverlayFailure.sourceMissing, missing);
        }
        continue;
      }
      if (overlay.layers.isEmpty) continue;
      final layerIds = <String>[];
      for (final layer in overlay.layers) {
        wantLayers[layer.spec.id] = (id, layer);
        layerIds.add(layer.spec.id);
      }
      layouts.add(
        OverlayLayout(id, overlay.order, overlay.placement, layerIds),
      );
    }

    // Layers first: a source with a layer can't be removed. A layer leaves
    // when no overlay has it at its version, and when its source is replaced.
    bool sourceStays(String id) {
      final installed = _installedSources[id];
      if (installed == null) return true;
      final want = wantSources[id];
      return want != null && want.$2.version == installed.version;
    }

    final removedLayers = <String>{};
    for (final MapEntry(key: id, value: installed)
        in _installedLayers.entries.toList()) {
      final want = wantLayers[id];
      final stays =
          want != null &&
          want.$2.version == installed.version &&
          sourceStays(installed.source);
      if (stays) continue;
      plan.ops.add(OverlayOp(OverlayOpKind.removeLayer, id));
      removedLayers.add(id);
      _installedLayers.remove(id);
    }
    for (final id in _installedSources.keys.toList()) {
      if (sourceStays(id)) continue;
      plan.ops.add(OverlayOp(OverlayOpKind.removeSource, id));
      _installedSources.remove(id);
    }
    for (final id in _installedImages.keys.toList()) {
      if (wantImages.containsKey(id)) continue;
      plan.ops.add(OverlayOp(OverlayOpKind.removeImage, id));
      _installedImages.remove(id);
    }

    final current = <StyleLayer>[];
    final overlayLayers = <String>{};
    for (final layer in style.layers) {
      if (removedLayers.contains(layer.id)) continue;
      current.add(layer);
      if (_installedLayers.containsKey(layer.id)) overlayLayers.add(layer.id);
    }
    final layerPlan = planLayers(current, overlayLayers, layouts);
    for (final id in layerPlan.missingLayerIds) {
      _report(plan, OverlayFailure.anchorMissing, id);
    }

    // Images, then sources, then the layers that name them.
    for (final MapEntry(key: id, value: (overlayId, image))
        in wantImages.entries) {
      if (_installedImages[id]?.version == image.version) continue;
      _installedImages[id] = _InstalledImage(overlayId, image.version);
      _setImage(plan.ops, overlayId, id, image);
    }
    for (final MapEntry(key: id, value: (overlayId, source))
        in wantSources.entries) {
      var installed = _installedSources[id];
      if (installed == null) {
        plan.ops.add(
          OverlayOp(OverlayOpKind.addSource, id)
            ..json = source.json
            ..overlayId = overlayId
            ..version = source.version,
        );
        installed = _installedSources[id] = _InstalledSource(
          overlayId,
          source.version,
          0,
        );
        plan.ops.add(OverlayOp(OverlayOpKind.restoreFeatureState, id));
      }
      if (source.data != null && installed.dataVersion != source.dataVersion) {
        installed.dataVersion = source.dataVersion;
        _setSourceData(plan.ops, overlayId, id, source);
      }
    }
    for (final step in layerPlan.steps) {
      final add = step.action == LayerAction.add;
      final op = OverlayOp(
        add ? OverlayOpKind.addLayer : OverlayOpKind.moveLayer,
        step.id,
      )..before = step.before;
      plan.ops.add(op);
      if (!add) continue;
      final layer = _overlays[step.overlay]!.layers[step.index];
      op
        ..json = layer.spec.json
        ..overlayId = step.overlay
        ..version = layer.version;
      _installedLayers[step.id] = _InstalledLayer(
        step.overlay,
        layer.version,
        layer.spec.source,
      );
    }
    return plan;
  }

  static void _setSourceData(
    List<OverlayOp> ops,
    int overlayId,
    String id,
    _Source source,
  ) {
    ops.add(
      OverlayOp(OverlayOpKind.setSourceData, id)
        ..data = source.data
        ..overlayId = overlayId
        ..version = source.version,
    );
  }

  static void _setImage(
    List<OverlayOp> ops,
    int overlayId,
    String id,
    _Image image,
  ) {
    ops.add(
      OverlayOp(OverlayOpKind.setImage, id)
        ..image = image.image
        ..overlayId = overlayId
        ..version = image.version,
    );
  }

  void _changed(_Overlay overlay) {
    overlay.change = ++_nextVersion;
    _dirty = true;
  }

  // Reports [failure] for [id] once per style load.
  void _report(OverlayPlan plan, OverlayFailure failure, String id) {
    if (!_reported.add((failure, id))) return;
    plan.ops.add(OverlayOp(OverlayOpKind.report, id)..failure = failure);
  }

  // The ID of a layer, source or image of [overlay] that the style has and no
  // overlay added, or null.
  String? _conflict(_Overlay overlay, StyleSnapshot style) {
    for (final layer in overlay.layers) {
      if (_installedLayers.containsKey(layer.spec.id)) continue;
      for (final inStyle in style.layers) {
        if (inStyle.id == layer.spec.id) return layer.spec.id;
      }
    }
    for (final id in overlay.sources.keys) {
      if (style.sources.contains(id) && !_installedSources.containsKey(id)) {
        return id;
      }
    }
    for (final id in overlay.images.keys) {
      if (_imageChecks[id] == _ImageCheck.taken) return id;
    }
    return null;
  }

  bool _awaitsImageCheck(_Overlay overlay) {
    for (final id in overlay.images.keys) {
      if (_installedImages.containsKey(id)) continue;
      final check = _imageChecks[id];
      if (check == null || check == _ImageCheck.pending) return true;
    }
    return false;
  }

  bool _hasInstalled(int id) =>
      _installedSources.values.any((installed) => installed.overlay == id) ||
      _installedLayers.values.any((installed) => installed.overlay == id) ||
      _installedImages.values.any((installed) => installed.overlay == id);
}
