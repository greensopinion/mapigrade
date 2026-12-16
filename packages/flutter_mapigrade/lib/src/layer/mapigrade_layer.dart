import 'package:flutter/widgets.dart';
import 'package:mapigrade/experimental.dart';
import 'package:mapigrade/mapigrade.dart';
// ignore: implementation_imports
import 'package:mapigrade/src/integration.dart'
    show checkDefaultUserAgent, checkExperimentalMapOptions;

import 'layer_alignment.dart';
import 'map_texture_layer.dart';

/// Displays a MapLibre map as the base layer of a `FlutterMap`. Place it first
/// among the map's children.
///
/// MapLibre renders the map on its own thread, so while the camera moves, for
/// example during a pan or a zoom, the displayed map lags the `flutter_map`
/// camera by one to two frames. Layers placed after this one among the
/// `FlutterMap` children are drawn at the live camera, so they move relative
/// to the map while the camera moves. To keep overlay layers such as a
/// `MarkerLayer` or a `PolylineLayer` aligned with the map, place them in this
/// layer's own [children] instead of the `FlutterMap` children.
final class MapigradeLayer extends StatelessWidget {
  /// A layer that displays [style].
  const MapigradeLayer({
    super.key,
    required this.style,
    this.alignment = const LayerAlignment.prediction(),
    this.httpHeaders = const [],
    this.defaultUserAgent,
    this.experimental = const ExperimentalMapOptions(),
    this.onStyleLoaded,
    this.onError,
    this.metrics,
    this.children = const [],
    this.controller,
  });

  /// Whether the layer can create a map in this process: false when the
  /// package's native library isn't available, for example on web without
  /// the browser modules of MapLibre Native FFI or on an Android device with none of the ABIs `arm64-v8a`, `armeabi-v7a` and
  /// `x86_64`. When it is false, place another layer, such as a `TileLayer`,
  /// in place of this one; this layer would report a
  /// [MapigradeCreateException] and draw nothing.
  static bool get isSupported => Mapigrade.isSupported;

  /// The maximum size in bytes of the tile cache for maps created after it is
  /// set; 50 MiB by default. Each map evicts from the shared cache file to its
  /// own maximum size; after a reduction, the cache reaches the new maximum
  /// size as the map stores new tiles. The server's cache headers determine
  /// freshness. A negative value throws an [ArgumentError]. The value is
  /// `mapigrade`'s `Mapigrade.maximumCacheSizeBytes`, which applies to every
  /// map of the process.
  static int get maximumCacheSizeBytes => Mapigrade.maximumCacheSizeBytes;

  static set maximumCacheSizeBytes(int bytes) =>
      Mapigrade.maximumCacheSizeBytes = bytes;

  /// Rebuilding the layer with a different style loads that style into the
  /// same map.
  final StyleSource style;

  /// How the layer aligns the map with the overlays while the camera moves.
  /// The layer throws an [ArgumentError] when it is built with a
  /// [LayerAlignment.prediction] whose lead isn't greater than 0.
  final LayerAlignment alignment;

  /// HTTP header rules, read when the layer creates its map. To change them,
  /// give the layer a new [key].
  final List<HttpHeaderRule> httpHeaders;

  /// The `User-Agent` header of each HTTP request of the map for which no
  /// rule of [httpHeaders] sets one. The map sends the value as given, for
  /// example `ExampleApp/1.2 (+https://example.com)`. Without a value, the map
  /// sends MapLibre's default, which starts with `mln-rs/`.
  ///
  /// Read when the layer creates its map. To change it, give the layer a new
  /// [key].
  ///
  /// The layer throws an [ArgumentError] when it is built with a value that
  /// is empty, contains only spaces and horizontal tabs, or contains a
  /// character other than printable ASCII and horizontal tab.
  final String? defaultUserAgent;

  /// Options that can change or be removed in any release; import
  /// `package:flutter_mapigrade/experimental.dart` to set them.
  ///
  /// Read when the layer creates its map. To change them, give the layer a
  /// new [key]. The layer throws an [ArgumentError] when it is built with a
  /// negative [ExperimentalMapOptions.terrainDrapeMemoryLimitBytes].
  final ExperimentalMapOptions experimental;

  /// Called each time the map has loaded a style. For a style URL this can be
  /// twice: MapLibre loads a cached copy first, and loads the style again when
  /// the network response to the same request contains it.
  final VoidCallback? onStyleLoaded;

  /// Called with each failure of the map; when null, the layer passes
  /// failures to [FlutterError.reportError].
  final void Function(MapigradeException exception)? onError;

  /// Reports the frame counts and render time of the layer's map; see
  /// [MapigradeMetrics]. Give each layer its own object, and a new object with a
  /// new [key].
  final MapigradeMetrics? metrics;

  /// Layers drawn above the map, in order, such as a `PolylineLayer` or a
  /// `MarkerLayer`. On macOS and iOS the layer draws them at the camera of
  /// the map frame it displays, so that they stay exactly on the map while
  /// the camera moves; they move with the map, about one to two frames behind
  /// the gesture. The map draws the polylines of a `MapigradePolylineLayer`
  /// among them itself; see `MapigradePolylineLayer`.
  ///
  /// Place widgets that change the camera, or that read it to decide what to
  /// do, after this layer among the `FlutterMap` children instead, because
  /// the children read the camera of the displayed frame.
  final List<Widget> children;

  /// Queries the features that the layer's map renders and sets their feature
  /// state, for example to identify and highlight the feature the user
  /// tapped; see [MapigradeController]. Give each controller to one layer at a
  /// time.
  final MapigradeController? controller;

  @override
  Widget build(BuildContext context) {
    if (alignment.lead case final lead? when !(lead > 0)) {
      throw ArgumentError.value(lead, 'lead', 'must be greater than 0');
    }
    checkDefaultUserAgent(defaultUserAgent);
    checkExperimentalMapOptions(experimental);
    return MapTextureLayer(
      style: style,
      alignment: alignment,
      httpHeaders: httpHeaders,
      defaultUserAgent: defaultUserAgent,
      experimental: experimental,
      onStyleLoaded: onStyleLoaded,
      onError: onError,
      metrics: metrics,
      controller: controller,
      children: children,
    );
  }
}
