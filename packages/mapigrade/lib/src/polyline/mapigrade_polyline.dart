import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// A line through [points] that `MapigradePolylineLayer` draws in the map.
@immutable
final class MapigradePolyline {
  /// Throws an [ArgumentError] that names the argument when a width is
  /// negative; when [dashes] has an odd number of entries, a negative entry,
  /// or only zeros; when [gradientStops] is given without [gradientColors],
  /// doesn't have one entry for each color, or decreases or leaves the range
  /// from 0 to 1; when [gradientColors] is empty; and when [gradientColors]
  /// and [dashes] are both given, because MapLibre can't draw a gradient on a
  /// dashed line.
  MapigradePolyline({
    required this.points,
    this.strokeWidth = 1.0,
    this.color = const Color(0xFF00FF00),
    this.borderStrokeWidth = 0.0,
    this.borderColor = const Color(0xFFFFFF00),
    this.strokeCap = StrokeCap.round,
    this.strokeJoin = StrokeJoin.round,
    this.useStrokeWidthInMeter = false,
    this.dashes,
    this.gradientColors,
    this.gradientStops,
  }) {
    if (!(strokeWidth >= 0)) {
      throw ArgumentError.value(
        strokeWidth,
        'strokeWidth',
        'must not be negative',
      );
    }
    if (!(borderStrokeWidth >= 0)) {
      throw ArgumentError.value(
        borderStrokeWidth,
        'borderStrokeWidth',
        'must not be negative',
      );
    }
    if (!_validDashes(dashes)) {
      throw ArgumentError.value(dashes, 'dashes', _dashesMessage);
    }
    if (gradientColors != null && dashes != null) {
      throw ArgumentError(
        'gradientColors and dashes must not both be given: MapLibre can not '
            'draw a gradient on a dashed line',
        'gradientColors',
      );
    }
    _checkGradient(gradientColors, gradientStops);
  }

  /// The coordinates of the line, in order. The line takes the shorter way
  /// around the world between consecutive points. A polyline with fewer than
  /// two points draws nothing.
  final List<LatLng> points;

  /// The width of the line, in logical pixels, or in meters when
  /// [useStrokeWidthInMeter] is true.
  final double strokeWidth;

  /// The color of the line, including its alpha. [gradientColors] replaces it.
  final Color color;

  /// The width of the border on both sides of the line together, in logical
  /// pixels. The border isn't drawn under the line, and it is solid on a
  /// dashed line.
  final double borderStrokeWidth;

  /// The color of the border.
  final Color borderColor;

  /// The caps at the ends of the line.
  final StrokeCap strokeCap;

  /// The joins between the segments of the line.
  final StrokeJoin strokeJoin;

  /// Whether [strokeWidth] is in meters at the latitude of the first point.
  /// The line then scales with the zoom level.
  final bool useStrokeWidthInMeter;

  /// Alternating dash and gap lengths in multiples of the line's width,
  /// starting with a dash, or null for a solid line.
  ///
  /// A dash of length 0 with a round [strokeCap] draws a dot. MapLibre
  /// repeats the pattern as given, so the pattern isn't scaled to fit the
  /// line. It measures the pattern from the start of the line in each tile,
  /// so the pattern restarts where a line crosses a tile boundary.
  final List<double>? dashes;

  /// The colors of a gradient along the length of the line, from the first
  /// point to the last, or null for a line of [color].
  ///
  /// The gradient follows the line, so a line that turns back changes color
  /// along its path.
  final List<Color>? gradientColors;

  /// The position of each of [gradientColors] along the line, from 0 for the
  /// first point to 1 for the last. Two equal consecutive stops change the
  /// color at one point instead of blending. When null, the colors are spaced
  /// evenly from 0 to 1.
  final List<double>? gradientStops;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MapigradePolyline &&
          strokeWidth == other.strokeWidth &&
          color == other.color &&
          borderStrokeWidth == other.borderStrokeWidth &&
          borderColor == other.borderColor &&
          strokeCap == other.strokeCap &&
          strokeJoin == other.strokeJoin &&
          useStrokeWidthInMeter == other.useStrokeWidthInMeter &&
          listEquals(dashes, other.dashes) &&
          listEquals(gradientColors, other.gradientColors) &&
          listEquals(gradientStops, other.gradientStops) &&
          (identical(points, other.points) ||
              listEquals(points, other.points)));

  @override
  late final int hashCode = Object.hashAll([
    ...points,
    strokeWidth,
    color,
    borderStrokeWidth,
    borderColor,
    strokeCap,
    strokeJoin,
    useStrokeWidthInMeter,
    ...?dashes,
    ...?gradientColors,
    ...?gradientStops,
  ]);

  @override
  String toString() => 'MapigradePolyline(${points.length} points)';
}

const _dashesMessage =
    'must have an even number of entries, none negative, '
    'and at least one above zero';

bool _validDashes(List<double>? dashes) =>
    dashes == null ||
    (dashes.length.isEven &&
        dashes.every((d) => d >= 0) &&
        dashes.any((d) => d > 0));

void _checkGradient(List<Color>? colors, List<double>? stops) {
  if (colors == null) {
    if (stops != null) {
      throw ArgumentError.value(
        stops,
        'gradientStops',
        'must only be given with gradientColors',
      );
    }
    return;
  }
  if (colors.isEmpty) {
    throw ArgumentError.value(colors, 'gradientColors', 'must not be empty');
  }
  if (stops == null) return;
  if (stops.length != colors.length) {
    throw ArgumentError.value(
      stops,
      'gradientStops',
      'must have one entry for each of gradientColors',
    );
  }
  for (var i = 0; i < stops.length; i++) {
    if (!(stops[i] >= 0 && stops[i] <= 1) ||
        (i > 0 && stops[i] < stops[i - 1])) {
      throw ArgumentError.value(
        stops,
        'gradientStops',
        'must not decrease, from 0 to 1',
      );
    }
  }
}
