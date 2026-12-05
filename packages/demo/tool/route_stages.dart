// Writes assets/tdff_2026.geojson from tool/waypoints.json (design D116):
// routes each stage through its waypoints with the FOSSGIS OSRM bicycle
// profile, reads each point's elevation from Mapterhorn's tiles (design D385
// of flyover-terrain-pitch), simplifies the line and rounds the coordinates,
// so that the asset is small and a second run writes the same file. Run it by
// hand from packages/demo:
//
//   dart run tool/route_stages.dart
//
// The service allows at most one request per second and requires a user agent
// (https://routing.openstreetmap.de/about.html).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'elevation.dart';

const _service =
    'https://routing.openstreetmap.de/routed-bike/route/v1/driving';
const _userAgent =
    'mapigrade-demo-route-stages/1.0 (https://github.com/greensopinion/mapigrade)';

/// The Douglas–Peucker tolerance in metres.
const _tolerance = 10.0;

/// An elevation difference counts this many times in the distance that is
/// compared with [_tolerance], so that the line keeps the route's elevation
/// to 5 m.
const _verticalScale = 2.0;

typedef Point = (double lon, double lat);
typedef Point3 = (double lon, double lat, double elevation);

Future<void> main() async {
  final input = jsonDecode(
    await File('tool/waypoints.json').readAsString(),
  ) as Map<String, dynamic>;
  final client = HttpClient()..userAgent = _userAgent;
  final elevations = ElevationTiles((z, x, y) => _tile(client, z, x, y));
  final features = <Map<String, dynamic>>[];
  try {
    for (final stage
        in (input['stages'] as List).cast<Map<String, dynamic>>()) {
      if (features.isNotEmpty) {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      final waypoints = [
        for (final w
            in (stage['waypoints'] as List).cast<Map<String, dynamic>>())
          ((w['lon'] as num).toDouble(), (w['lat'] as num).toDouble()),
      ];
      final route = [
        for (final p in _withoutSpurs(await _route(client, waypoints)))
          (p.$1, p.$2, await elevations.at(p.$1, p.$2)),
      ];
      final line = _simplify(route, _tolerance);
      stdout.writeln(
        'stage ${stage['stage']}: ${route.length} points, ${line.length} '
        'after simplification',
      );
      features.add({
        'type': 'Feature',
        'properties': {
          for (final key in const [
            'stage',
            'date',
            'start',
            'finish',
            'distanceKm',
            'type',
            'winner',
            'team',
            'source',
          ])
            key: stage[key],
          'startPoint': _rounded(waypoints.first),
          'finishPoint': _rounded(waypoints.last),
        },
        'geometry': {
          'type': 'LineString',
          'coordinates': [
            for (final p in line) [..._rounded((p.$1, p.$2)), _round1(p.$3)],
          ],
        },
      });
    }
  } finally {
    client.close();
  }
  // One feature per line, so that a change to one stage changes one line.
  final out = StringBuffer('{"type":"FeatureCollection","features":[\n')
    ..write(features.map(jsonEncode).join(',\n'))
    ..write('\n]}\n');
  await File('assets/tdff_2026.geojson').writeAsString(out.toString());
}

Future<List<Point>> _route(HttpClient client, List<Point> waypoints) async {
  final coordinates = waypoints.map((p) => '${p.$1},${p.$2}').join(';');
  final uri = Uri.parse(
    '$_service/$coordinates?overview=full&geometries=geojson',
  );
  final response = await (await client.getUrl(uri)).close();
  final body = await response.transform(utf8.decoder).join();
  if (response.statusCode != 200) {
    throw HttpException('${response.statusCode}: $body', uri: uri);
  }
  final json = jsonDecode(body) as Map<String, dynamic>;
  final geometry =
      (json['routes'] as List).first['geometry'] as Map<String, dynamic>;
  return [
    for (final c in geometry['coordinates'] as List)
      ((c[0] as num).toDouble(), (c[1] as num).toDouble()),
  ];
}

Future<img.Image> _tile(HttpClient client, int z, int x, int y) async {
  final uri = Uri.parse(
    elevationTileUrl
        .replaceFirst('{z}', '$z')
        .replaceFirst('{x}', '$x')
        .replaceFirst('{y}', '$y'),
  );
  final response = await (await client.getUrl(uri)).close();
  final bytes = await response.fold(
    BytesBuilder(),
    (b, chunk) => b..add(chunk),
  );
  if (response.statusCode != 200) {
    throw HttpException('${response.statusCode}', uri: uri);
  }
  final tile = img.decodeWebP(bytes.takeBytes());
  if (tile == null ||
      tile.width != elevationTileSize ||
      tile.height != elevationTileSize) {
    throw FormatException(
      'not a WebP image of $elevationTileSize pixels: $uri',
    );
  }
  return tile;
}

/// [points] without out-and-back spurs: where a waypoint lies off the race
/// route, the router goes to it and back along the same road, which the race
/// doesn't ride. A point that returns to the point before the previous one
/// cancels the previous one.
List<Point> _withoutSpurs(List<Point> points) {
  bool same(Point a, Point b) =>
      (a.$1 - b.$1).abs() < 1e-6 && (a.$2 - b.$2).abs() < 1e-6;
  final out = <Point>[];
  for (final p in points) {
    if (out.isNotEmpty && same(out.last, p)) continue;
    if (out.length >= 2 && same(out[out.length - 2], p)) {
      out.removeLast();
      continue;
    }
    out.add(p);
  }
  return out;
}

List<double> _rounded(Point p) => [_round5(p.$1), _round5(p.$2)];

double _round5(double v) => (v * 1e5).round() / 1e5;

double _round1(double v) => (v * 10).round() / 10;

/// Douglas–Peucker on an equirectangular projection around the line's first
/// point, which is accurate to well under the tolerance over a stage, with
/// the elevation times [_verticalScale] as the third dimension.
List<Point3> _simplify(List<Point3> points, double tolerance) {
  if (points.length < 3) return points;
  final cosLat = math.cos(points.first.$2 * math.pi / 180);
  const metresPerDegree = 111320.0;
  (double, double, double) xyz(Point3 p) => (
    p.$1 * cosLat * metresPerDegree,
    p.$2 * metresPerDegree,
    p.$3 * _verticalScale,
  );
  final keep = List<bool>.filled(points.length, false)
    ..[0] = true
    ..[points.length - 1] = true;
  final stack = <(int, int)>[(0, points.length - 1)];
  while (stack.isNotEmpty) {
    final (first, last) = stack.removeLast();
    final (ax, ay, az) = xyz(points[first]);
    final (bx, by, bz) = xyz(points[last]);
    final dx = bx - ax, dy = by - ay, dz = bz - az;
    final length2 = dx * dx + dy * dy + dz * dz;
    var farthest = -1;
    var maxDistance = tolerance;
    for (var i = first + 1; i < last; i++) {
      final (px, py, pz) = xyz(points[i]);
      final t = length2 == 0
          ? 0.0
          : (((px - ax) * dx + (py - ay) * dy + (pz - az) * dz) / length2)
                .clamp(0.0, 1.0);
      final distance = math.sqrt(
        math.pow(px - (ax + t * dx), 2) +
            math.pow(py - (ay + t * dy), 2) +
            math.pow(pz - (az + t * dz), 2),
      );
      if (distance > maxDistance) {
        maxDistance = distance;
        farthest = i;
      }
    }
    if (farthest >= 0) {
      keep[farthest] = true;
      stack
        ..add((first, farthest))
        ..add((farthest, last));
    }
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}
