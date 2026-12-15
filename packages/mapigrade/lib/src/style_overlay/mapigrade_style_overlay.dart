import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../mapigrade_exception.dart';
import '../overlay_host.dart';
import '../overlay_placement.dart';
import 'overlay_source.dart';
import 'overlay_style_image.dart';

/// The prefix of the IDs that the package gives the sources and layers of
/// its own overlays.
const reservedOverlayIdPrefix = 'mapigrade-';

/// A style overlay of the package's own widgets, whose IDs start with
/// [reservedOverlayIdPrefix].
MapigradeStyleOverlay styleOverlayWithReservedIds({
  required Map<String, OverlaySource> sources,
  required List<Map<String, Object?>> layers,
  required OverlayPlacement placement,
}) => MapigradeStyleOverlay._(
  sources: sources,
  layers: layers,
  images: const {},
  placement: placement,
  reservedIds: true,
);

/// Sources, style layers and style images that the map of the map widget
/// above it, such as `MapigradeMap`, adds to its style and draws among the
/// style's own layers: a style overlay.
///
/// Place it in the `children` of a map widget, at any depth below a child.
/// It draws nothing in Flutter. The map draws the layers in its frames, and
/// adds the style overlay again after each style load, so it stays when the
/// application gives the map widget another style.
///
/// ```dart
/// MapigradeStyleOverlay(
///   sources: {
///     'stops': OverlaySource.geoJsonMap(stops, options: {'cluster': true}),
///   },
///   layers: [
///     {
///       'id': 'stops-circle',
///       'type': 'circle',
///       'source': 'stops',
///       'paint': {'circle-color': '#d33', 'circle-radius': 6},
///     },
///   ],
/// )
/// ```
///
/// ## IDs
///
/// The keys of [sources] and [images] and the `id` of each layer are the IDs
/// in the map's style, unchanged, so that queries, feature state and
/// `MapigradeStyle.layerProperty` take them. Sources, layers and images each
/// have their own IDs: a source and a layer can have the same ID. An ID must
/// not be empty and must not start with `mapigrade-`, and the layers of one
/// style overlay must have different IDs; the constructor throws an
/// [ArgumentError] otherwise. Two style overlays of one map must not have a
/// source, a layer or an image with the same ID: the second one throws a
/// [StateError] from its build after the frame in which it was inserted into
/// the tree or rebuilt, and the map doesn't get it. Replacing a style overlay
/// with another that has the same IDs in one frame is not an error.
///
/// When the loaded style has a source, a layer or a sprite image with one of
/// the IDs, the map adds nothing of the style overlay, and the map widget
/// reports a [MapigradeOverlayException] with the failure
/// [MapigradeOverlayFailure.idConflict].
///
/// ## Sources of layers
///
/// A layer's `source` names a source of this style overlay, of another style
/// overlay of the same map, or of the loaded style. The map adds the layers
/// once every source that they name exists. For a source that neither the
/// style nor a style overlay has, the map widget reports a
/// [MapigradeOverlayException] with the failure
/// [MapigradeOverlayFailure.sourceMissing].
///
/// ## Updates
///
/// Rebuild the style overlay to change it. The map gets only what changed:
///
/// - A GeoJSON source whose data isn't the identical object gets the new data,
///   and the map keeps drawing its layers. Data that is changed in place isn't
///   sent: pass a new object.
/// - A source whose options or JSON changed is replaced.
/// - A layer whose `paint`, `layout`, `filter`, `minzoom` or `maxzoom`
///   changed gets the changed properties without being removed. A property
///   that the layer no longer has is reset to the default of the style
///   specification.
/// - A layer with any other change, such as its `type` or `source`, is
///   replaced, and layers are added, removed and reordered to match
///   [layers].
/// - An image is replaced once its new image has loaded.
///
/// A rebuild with equal arguments sends nothing.
///
/// ## Style overlay or `MapigradeStyle`
///
/// `MapigradeStyle` changes properties of the layers that the style document
/// has, and each style load discards its changes. A style overlay adds
/// sources, layers and images that the style document doesn't have, and the
/// map adds them again after each style load. The layers of style overlays
/// can't be changed with `MapigradeStyle.setLayerProperty`: rebuild the style
/// overlay instead.
///
/// A style overlay that isn't below a map widget throws a [StateError] when
/// it is inserted into the tree. A value in [sources] or [layers] that can't
/// be encoded as JSON throws a `JsonUnsupportedObjectError` when the style
/// overlay is built with it.
final class MapigradeStyleOverlay extends StatefulWidget {
  /// A style overlay of [sources], [layers] and [images] at [placement].
  MapigradeStyleOverlay({
    Key? key,
    Map<String, OverlaySource> sources = const {},
    List<Map<String, Object?>> layers = const [],
    Map<String, OverlayStyleImage> images = const {},
    OverlayPlacement placement = const OverlayPlacement.belowLabels(),
  }) : this._(
         key: key,
         sources: sources,
         layers: layers,
         images: images,
         placement: placement,
         reservedIds: false,
       );

  MapigradeStyleOverlay._({
    super.key,
    required this.sources,
    required this.layers,
    required this.images,
    required this.placement,
    required bool reservedIds,
  }) {
    _checkIds(sources.keys, 'sources', 'source', reservedIds);
    _checkIds(images.keys, 'images', 'image', reservedIds);
    final layerIds = <String>{};
    for (var i = 0; i < layers.length; i++) {
      final id = layers[i]['id'];
      if (id is! String) {
        throw ArgumentError.value(
          id,
          'layers[$i]',
          'a layer needs an "id" that is a String',
        );
      }
      _checkIds([id], 'layers[$i]', 'layer', reservedIds);
      if (!layerIds.add(id)) {
        throw ArgumentError.value(
          id,
          'layers[$i]',
          'another layer of the style overlay has the same ID',
        );
      }
    }
  }

  static void _checkIds(
    Iterable<String> ids,
    String argument,
    String kind,
    bool reservedIds,
  ) {
    for (final id in ids) {
      if (id.isEmpty) {
        throw ArgumentError.value(id, argument, 'a $kind ID must not be empty');
      }
      if (!reservedIds && id.startsWith(reservedOverlayIdPrefix)) {
        throw ArgumentError.value(
          id,
          argument,
          'a $kind ID must not start with "$reservedOverlayIdPrefix", which '
          'the package reserves for its own overlays',
        );
      }
    }
  }

  /// The sources by their IDs.
  final Map<String, OverlaySource> sources;

  /// The style layers, each as it would appear in the `layers` of a style
  /// document, with an `id`. The map draws them in list order: a later layer
  /// is drawn above an earlier one.
  final List<Map<String, Object?>> layers;

  /// The style images by their IDs, which a layer names in its `icon-image`,
  /// `fill-pattern` or `line-pattern`. Until an image has loaded, the map
  /// draws the layers without it. When an image fails to load, the map
  /// widget reports a [MapigradeLoadException] that names its ID.
  final Map<String, OverlayStyleImage> images;

  /// Where the layers are placed among the style's layers. Style overlays and
  /// polyline layers with the same placement are drawn in the order of the
  /// map widget's `children`: a later one is drawn above an earlier one.
  /// When the style has no layer with the ID of an
  /// [OverlayPlacement.belowLayer], the map draws the layers above all
  /// style layers and the map widget reports a [MapigradeOverlayException]
  /// with the failure [MapigradeOverlayFailure.anchorMissing].
  final OverlayPlacement placement;

  @override
  State<MapigradeStyleOverlay> createState() => _MapigradeStyleOverlayState();
}

class _MapigradeStyleOverlayState extends State<MapigradeStyleOverlay> {
  late final OverlayHost _host;
  late final OverlayRegistration _registration;
  final _loads = <String, _ImageLoad>{};
  StateError? _idError;
  bool _claimScheduled = false;

  @override
  void initState() {
    super.initState();
    final host = OverlayHostScope.maybeOf(context);
    if (host == null) {
      throw StateError(
        'a MapigradeStyleOverlay must be below a map widget, such as '
        'MapigradeMap',
      );
    }
    _host = host;
    _registration = host.register(
      childIndex: OverlayChildIndex.of(context, listen: false),
    );
    try {
      _update();
    } catch (_) {
      // Flutter doesn't dispose a state whose initState threw.
      _registration.remove();
      rethrow;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _registration.childIndex = OverlayChildIndex.of(context);
    _resolveImages();
  }

  @override
  void didUpdateWidget(MapigradeStyleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
    _resolveImages();
  }

  @override
  void deactivate() {
    _registration.release();
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    _registration.retake();
    _claimAfterFrame();
  }

  @override
  void dispose() {
    for (final load in _loads.values) {
      load.stop();
    }
    _registration.remove();
    super.dispose();
  }

  void _update() {
    _idError = null;
    _registration.update(
      sources: widget.sources,
      layers: widget.layers,
      imageIds: widget.images.keys.toSet(),
      placement: widget.placement,
    );
    _claimAfterFrame();
  }

  // Flutter can deactivate a style overlay after it has inserted another one
  // with the same IDs in the same frame, so an ID that another style overlay
  // has is an error only if it still has it after the frame.
  void _claimAfterFrame() {
    if (!_registration.isWaiting || _claimScheduled) return;
    _claimScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _claimScheduled = false;
      if (!mounted) return;
      try {
        _registration.claimWaiting();
      } on StateError catch (error) {
        setState(() => _idError = error);
      }
    });
  }

  // Resolves each image whose provider, configuration or `sdf` changed
  // (design D337). The map keeps an image's previous pixels until the new
  // ones have loaded.
  void _resolveImages() {
    for (final id in _loads.keys.toList()) {
      if (!widget.images.containsKey(id)) _loads.remove(id)!.stop();
    }
    if (widget.images.isEmpty) return;
    final configuration = createLocalImageConfiguration(context);
    for (final MapEntry(key: id, value: image) in widget.images.entries) {
      final stream = image.image.resolve(configuration);
      final load = _loads[id];
      if (load != null &&
          load.image == image &&
          load.stream.key == stream.key) {
        continue;
      }
      load?.stop();
      _loads[id] = _ImageLoad(image, stream)
        ..start(
          onPixels: (pixels, width, height, scale) => _registration.setImage(
            id,
            pixels: pixels,
            width: width,
            height: height,
            pixelRatio: scale,
            sdf: image.sdf,
          ),
          onError: (error) => _host.report(
            MapigradeLoadException(
              'Failed to load the image "$id" of a style overlay: $error',
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_idError case final error?) throw error;
    return const SizedBox.shrink();
  }
}

/// The load of the first frame of one image.
final class _ImageLoad {
  _ImageLoad(this.image, this.stream);

  final OverlayStyleImage image;
  final ImageStream stream;
  ImageStreamListener? _listener;
  bool _stopped = false;

  void start({
    required void Function(
      Uint8List pixels,
      int width,
      int height,
      double scale,
    )
    onPixels,
    required void Function(Object error) onError,
  }) {
    final listener = ImageStreamListener(
      (info, _) async {
        _removeListener();
        try {
          if (_stopped) return;
          final frame = info.image;
          // Raw RGBA from the engine has premultiplied alpha, which is what
          // the map takes.
          final data = await frame.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (_stopped) return;
          if (data == null) {
            onError('the image has no pixels');
            return;
          }
          onPixels(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            frame.width,
            frame.height,
            info.scale,
          );
        } on Object catch (error) {
          if (!_stopped) onError(error);
        } finally {
          info.dispose();
        }
      },
      onError: (error, _) {
        _removeListener();
        if (!_stopped) onError(error);
      },
    );
    _listener = listener;
    stream.addListener(listener);
  }

  void stop() {
    _stopped = true;
    _removeListener();
  }

  void _removeListener() {
    if (_listener case final listener?) stream.removeListener(listener);
    _listener = null;
  }
}
