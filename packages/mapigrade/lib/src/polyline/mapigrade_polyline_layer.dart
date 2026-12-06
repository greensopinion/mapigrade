import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../overlay_host.dart';
import '../overlay_placement.dart';
import '../style_overlay/overlay_source.dart';
import 'mapigrade_polyline.dart';
import 'polyline_translation.dart';

/// The number of points above which the GeoJSON of the polylines is encoded
/// and prepared on a background isolate.
const polylineBackgroundPointThreshold = 20000;

/// Polylines that the map of the map widget, such as `MapigradeMap`, above it
/// draws among the style's own layers.
///
/// Place it in the `children` of a map widget, such as `MapigradeMap`, at
/// any depth below a child. It draws nothing in Flutter. The map draws the
/// polylines in its frames, so they are exactly where the frame draws their
/// coordinates and below every Flutter child of that widget, whatever the
/// polyline layer's position in `children`. [placement] sets where they go
/// among the style's layers. Polyline layers with the same placement are drawn
/// in the order of `children`: a later one is drawn above an earlier one.
///
/// A polyline layer that isn't below a map widget throws a [StateError] when it
/// is inserted into the tree.
/// While the map doesn't exist or couldn't be created, the polyline layer does
/// nothing; when the map is created, it draws the polylines that the layer has
/// then.
///
/// The map doesn't hit test polylines. Translucent polylines that overlap
/// are darker where they overlap, because MapLibre blends each polyline with
/// what is below it.
///
/// When the layer is rebuilt with an equal list of equal polylines, it sends
/// nothing to the map. Otherwise it sends the polylines again, the polylines
/// with a gradient apart from the others, and a change in one group doesn't
/// send the other. Put polylines that change and polylines that don't in
/// separate polyline layers, so that a change doesn't send the others again.
/// Keep polylines with the same `strokeCap` and `dashes` next to each other
/// in [polylines]: such polylines share style layers, and alternating them
/// adds style layers.
///
/// With more than 20,000 points in all, the layer encodes the polylines on a
/// background isolate, and an update that arrives meanwhile replaces the one
/// waiting, so the map can draw a change a few frames after the rebuild. The
/// polylines with a gradient are encoded on a background isolate of their
/// own.
final class MapigradePolylineLayer extends StatefulWidget {
  /// A layer that draws [polylines] at [placement].
  const MapigradePolylineLayer({
    super.key,
    required this.polylines,
    this.placement = const OverlayPlacement.belowLabels(),
  });

  /// The polylines, drawn in list order: a later polyline is drawn above an
  /// earlier one in the same layer.
  final List<MapigradePolyline> polylines;

  /// Where the polylines go among the style's layers.
  final OverlayPlacement placement;

  @override
  State<MapigradePolylineLayer> createState() => _MapigradePolylineLayerState();
}

Uint8List Function() _geoJsonEncoder(List<PolylineFeature> features) =>
    () => polylineGeoJson(features);

/// Runs an encoder of a polyline layer off the calling isolate. A test
/// replaces it to control when an encoding finishes.
@visibleForTesting
Future<Uint8List> Function(Uint8List Function() encode)
polylineBackgroundEncode = _encodeOnIsolate;

Future<Uint8List> _encodeOnIsolate(Uint8List Function() encode) =>
    compute(_runEncoder, encode);

Uint8List _runEncoder(Uint8List Function() encode) => encode();

/// One GeoJSON source of a polyline layer: the features that the map has or
/// is about to get, and the encoding of newer ones on a background isolate.
final class _SourceState {
  // The features of the layer's current polylines, which are encoded or
  // about to be.
  List<PolylineFeature>? features;
  // The newest encoding, or null before the first one finishes.
  OverlaySource? source;
  // The features to encode next on a background isolate, which replace
  // features that wait while an earlier encoding runs.
  List<PolylineFeature>? waiting;
  bool encoding = false;
}

class _MapigradePolylineLayerState extends State<MapigradePolylineLayer> {
  OverlayRegistration? _registration;
  List<PolylineRun> _runs = const [];
  List<Map<String, Object?>> _layers = const [];
  final _sources = <PolylineSource, _SourceState>{};

  @override
  void initState() {
    super.initState();
    final host = OverlayHostScope.maybeOf(context);
    if (host == null) {
      throw StateError(
        'a MapigradePolylineLayer must be below a map widget, such as '
        'MapigradeMap',
      );
    }
    _registration = host.register(
      childIndex: OverlayChildIndex.of(context, listen: false),
    );
    _send();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _registration?.childIndex = OverlayChildIndex.of(context);
  }

  @override
  void didUpdateWidget(MapigradePolylineLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final polylinesChanged =
        !identical(widget.polylines, oldWidget.polylines) &&
        !listEquals(widget.polylines, oldWidget.polylines);
    if (polylinesChanged) {
      _send();
    } else if (widget.placement != oldWidget.placement) {
      _apply();
    }
  }

  void _send() {
    final polylines = widget.polylines;
    final runs = polylineRuns(polylines);
    if (!listEquals(runs, _runs)) {
      _runs = runs;
      _layers = polylineLayers(_registration!.ids, runs);
    }
    var points = 0;
    for (final polyline in polylines) {
      points += polyline.points.length;
    }
    final inBackground = points > polylineBackgroundPointThreshold;
    final sources = polylineSources(runs);
    _sources.removeWhere((source, state) => !sources.contains(source));
    for (final source in sources) {
      final state = _sources.putIfAbsent(source, _SourceState.new);
      final features = polylineFeatures(polylines, source);
      if (listEquals(features, state.features)) continue;
      state.features = features;
      if (inBackground) {
        state.waiting = features;
        if (!state.encoding) _encodeInBackground(source, state);
      } else {
        state.waiting = null;
        _encoded(source, state, polylineGeoJson(features));
      }
    }
    _apply();
  }

  Future<void> _encodeInBackground(
    PolylineSource source,
    _SourceState state,
  ) async {
    state.encoding = true;
    try {
      while (mounted && identical(_sources[source], state)) {
        final features = state.waiting;
        if (features == null) break;
        state.waiting = null;
        final bytes = await polylineBackgroundEncode(_geoJsonEncoder(features));
        // Features that were encoded on this isolate meanwhile are newer.
        if (state.waiting != null || identical(features, state.features)) {
          _encoded(source, state, bytes);
          if (mounted) _apply();
        }
      }
    } finally {
      state.encoding = false;
    }
  }

  void _encoded(PolylineSource source, _SourceState state, Uint8List bytes) {
    state.source = OverlaySource.geoJsonBytes(
      bytes,
      options: {if (source.lineMetrics) 'lineMetrics': true},
    );
  }

  // Gives the map the style layers and the newest encoding of each source,
  // once every source that the layers name has an encoding.
  void _apply() {
    final registration = _registration;
    if (registration == null) return;
    for (final state in _sources.values) {
      if (state.source == null) return;
    }
    registration.update(
      sources: {
        for (final MapEntry(key: source, value: state) in _sources.entries)
          registration.ids.sourceId(source.index): state.source!,
      },
      layers: _layers,
      placement: widget.placement,
    );
  }

  @override
  void dispose() {
    _registration?.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
