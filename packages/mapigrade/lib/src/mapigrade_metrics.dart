/// [bindMetrics] and [releaseMetrics] are for the map widgets; the main
/// library doesn't export them.
library;

import 'texture/map_texture_controller.dart';

typedef _Values = ({
  int displayedFrames,
  int renderedFrames,
  Duration renderTime,
});

const _Values _zero = (
  displayedFrames: 0,
  renderedFrames: 0,
  renderTime: Duration.zero,
);

final _clock = Stopwatch()..start();

/// Reads the frame counts and render time of the map of a map widget, such as
/// `MapigradeMap`.
///
/// Create one object for each map widget and pass it to the widget as
/// `metrics`; when two widgets are given the same object, it reports the map
/// of the widget that was given it last. Call [snapshot] to read the values, for example
/// once per second, and compute rates from two snapshots.
///
/// The values are those of one map, from the map's creation. Before the map
/// widget has a map, and when its map can't be created, every count is 0. A
/// style change keeps the map and its counts. When the map widget is removed
/// from the tree, the object keeps the values it read just before the map
/// widget disposed its map; they can lack a frame that the map rendered after
/// that read.
///
/// A new `key` gives the map widget a new map. Create a new
/// [MapigradeMetrics] with the new key: an object given to the new map widget
/// reports the new map, starting from 0, even when it is the object of the
/// previous map widget.
final class MapigradeMetrics {
  /// An object that no map widget has been given yet; its snapshots report 0.
  MapigradeMetrics();

  MapTextureController? _controller;
  _Values _kept = _zero;

  /// The current values. Doesn't throw.
  MapigradeMetricsSnapshot snapshot() {
    final values = _read();
    return MapigradeMetricsSnapshot._(
      time: _clock.elapsed,
      displayedFrames: values.displayedFrames,
      renderedFrames: values.renderedFrames,
      renderTime: values.renderTime,
    );
  }

  _Values _read() {
    final controller = _controller;
    if (controller == null || controller.isDisposed) return _kept;
    try {
      final stats = controller.stats();
      return (
        displayedFrames: stats.presentedFrames,
        renderedFrames: stats.renderedFrames,
        renderTime: stats.renderUpdateTotal,
      );
    } on MapTextureException {
      return _kept;
    } on MapTextureDisposedException {
      return _kept;
    }
  }
}

/// The values of a [MapigradeMetrics] at one time. The counts and [renderTime]
/// are cumulative from the creation of the map widget's map.
final class MapigradeMetricsSnapshot {
  const MapigradeMetricsSnapshot._({
    required this.time,
    required this.displayedFrames,
    required this.renderedFrames,
    required this.renderTime,
  });

  /// The time of the snapshot on a monotonic clock that all [MapigradeMetrics]
  /// objects in the process share. Only the difference between two snapshots
  /// has a meaning.
  final Duration time;

  /// The map frames given to Flutter for display, at most [renderedFrames].
  /// On macOS and iOS, a frame counts when Flutter takes it for display; on
  /// Android, when Dart chooses it for display.
  final int displayedFrames;

  /// The frames the map rendered.
  final int renderedFrames;

  /// The total time the map spent in its render calls. It includes the calls
  /// that rendered nothing, so `renderTime` divided by [renderedFrames] is an
  /// upper bound of the average render time of a frame.
  final Duration renderTime;

  @override
  bool operator ==(Object other) =>
      other is MapigradeMetricsSnapshot &&
      other.time == time &&
      other.displayedFrames == displayedFrames &&
      other.renderedFrames == renderedFrames &&
      other.renderTime == renderTime;

  @override
  int get hashCode =>
      Object.hash(time, displayedFrames, renderedFrames, renderTime);

  @override
  String toString() =>
      'MapigradeMetricsSnapshot(time: $time, displayedFrames: $displayedFrames, '
      'renderedFrames: $renderedFrames, renderTime: $renderTime)';
}

/// Makes [metrics] report the map of [controller], starting from that map's
/// current values.
void bindMetrics(MapigradeMetrics metrics, MapTextureController controller) {
  metrics._controller = controller;
  metrics._kept = _zero;
}

/// Keeps the current values of [controller] in [metrics] and stops reading
/// it. Does nothing unless [metrics] reports [controller], so that a later
/// [bindMetrics] to another map isn't undone.
void releaseMetrics(MapigradeMetrics metrics, MapTextureController controller) {
  if (!identical(metrics._controller, controller)) return;
  metrics._kept = metrics._read();
  metrics._controller = null;
}
