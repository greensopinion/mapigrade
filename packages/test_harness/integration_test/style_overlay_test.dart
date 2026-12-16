// Style overlay tests (style-overlay spec; task 4.1 of the add-style-overlay
// change).
//
//   cd packages/test_harness && flutter test integration_test/style_overlay_test.dart -d macos
//
// The map is 360 by 400 logical pixels, centered on latitude 0, longitude 0
// at zoom 14. [_style] places a label "ROAD" at (180, 100), whose glyphs are
// solid blocks, and two roads of a GeoJSON source that no style layer draws:
// one with the class `primary` along y = 300 and one with the class `minor`
// along y = 340. The tests read pixel colors from a RepaintBoundary capture.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart';

import 'map_events.dart';
import 'test_counts.dart';
import 'web_skips.dart';

// Narrower than every phone screen, so that the map has this size there too.
const _size = Size(360, 400);
const _zoom = 14.0;

/// Degrees of longitude, and near the equator of latitude, per logical pixel
/// at [_zoom].
const _degreesPerPixel = 360 / (512 * 16384);

/// The longitude and latitude that the map draws at the logical position
/// ([x], [y]).
List<double> _lngLat(num x, num y) => [
  (x - _size.width / 2) * _degreesPerPixel,
  -(y - _size.height / 2) * _degreesPerPixel,
];

Map<String, Object?> _point(num x, num y, {Map<String, Object?>? properties}) =>
    {
      'type': 'Feature',
      'geometry': {'type': 'Point', 'coordinates': _lngLat(x, y)},
      'properties': properties ?? <String, Object?>{},
    };

Map<String, Object?> _lineString(
  List<(num, num)> xy, {
  Map<String, Object?>? properties,
}) => {
  'type': 'Feature',
  'geometry': {
    'type': 'LineString',
    'coordinates': [for (final (x, y) in xy) _lngLat(x, y)],
  },
  'properties': properties ?? <String, Object?>{},
};

Map<String, Object?> _collection(List<Map<String, Object?>> features) => {
  'type': 'FeatureCollection',
  'features': features,
};

/// The style of the tests. With [dark] the background is dark grey. With
/// [roads] the style has the source `roads`.
String _style({bool dark = false, bool roads = true}) => jsonEncode({
  'version': 8,
  'glyphs': 'asset://assets/fonts/{fontstack}/{range}.pbf',
  'sources': {
    if (roads)
      'roads': {
        'type': 'geojson',
        'data': _collection([
          _lineString(
            [(20, 300), (340, 300)],
            properties: {'class': 'primary'},
          ),
          _lineString([(20, 340), (340, 340)], properties: {'class': 'minor'}),
        ]),
      },
    'label': {
      'type': 'geojson',
      'data': _collection([_point(180, 100)]),
    },
  },
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': dark ? '#606060' : '#ffffff'},
    },
    {
      'id': 'label',
      'type': 'symbol',
      'source': 'label',
      'layout': {
        'text-field': 'ROAD',
        'text-font': ['Test'],
        'text-size': 16,
        // The glyph blocks of the test font are drawn above the anchor.
        'text-offset': [0, 1.1],
        'text-allow-overlap': true,
        'text-ignore-placement': true,
      },
      'paint': {'text-color': '#000000'},
    },
  ],
});

typedef _Rgb = List<int>;

bool _isRed(_Rgb c) => c[0] > 200 && c[1] < 90 && c[2] < 90;
bool _isBlue(_Rgb c) => c[2] > 200 && c[0] < 90 && c[1] < 90;
bool _isGreen(_Rgb c) => c[1] > 130 && c[0] < 90 && c[2] < 90;
bool _isWhite(_Rgb c) => c.every((v) => v > 235);
bool _isBlack(_Rgb c) => c.every((v) => v < 40);
bool _isGrey(_Rgb c) => c.every((v) => (v - 0x60).abs() < 24);

class _Shot {
  _Shot(this.bytes, this.width, this.height);

  final ByteData bytes;
  final int width;
  final int height;

  /// The color at the logical position ([x], [y]).
  _Rgb rgb(num x, num y) {
    final px = x.floor().clamp(0, width - 1);
    final py = y.floor().clamp(0, height - 1);
    final o = (py * width + px) * 4;
    return [bytes.getUint8(o), bytes.getUint8(o + 1), bytes.getUint8(o + 2)];
  }
}

class _Map {
  final controller = MapigradeController();
  final boundary = GlobalKey();
  final errors = <MapigradeException>[];
  int stylesLoaded = 0;

  MapigradeMapState state(WidgetTester tester) =>
      tester.state<MapigradeMapState>(find.byType(MapigradeMap));

  List<MapigradeOverlayException> get overlayErrors =>
      errors.whereType<MapigradeOverlayException>().toList();

  Future<_Shot> capture() async {
    final repaint =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await repaint.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return _Shot(bytes, image.width, image.height);
  }
}

Widget _app(_Map map, {String? style, List<Widget> children = const []}) =>
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: map.boundary,
          child: SizedBox.fromSize(
            size: _size,
            child: MapigradeMap(
              style: StyleSource.json(style ?? _style()),
              initialCamera: const MapigradeCamera(
                center: LatLng(0, 0),
                zoom: _zoom,
              ),
              gestures: const MapigradeGestures.none(),
              controller: map.controller,
              onError: map.errors.add,
              onStyleLoaded: () => map.stylesLoaded++,
              children: children,
            ),
          ),
        ),
      ),
    );

/// Pumps until [condition] holds, for at most 20 seconds.
Future<void> _until(
  WidgetTester tester,
  FutureOr<bool> Function() condition,
  String what,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) failTimedOut(what);
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Whether a query at [at] finds a feature of the source [source]. On web,
/// where a capture has no map pixels, the tests check with it what the map
/// draws.
Future<bool> _drawsSource(_Map map, Offset at, String source) async {
  final features = await map.controller.queryRenderedFeatures(at, radius: 2);
  return features.any((f) => f.sourceId == source);
}

/// Shows a map with [style] and [children], which are built before the map
/// exists, and waits until it has loaded the style and displayed a frame.
Future<_Map> _show(
  WidgetTester tester, {
  String? style,
  List<Widget> children = const [],
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  final map = _Map();
  await tester.pumpWidget(_app(map, style: style, children: children));
  await _until(tester, () => map.stylesLoaded > 0, 'the style');
  await _until(
    tester,
    () => map.state(tester).displayedFrame != null,
    'a displayed frame',
  );
  return map;
}

/// Pumps until [future] completes.
Future<T> _await<T>(WidgetTester tester, Future<T> future, String what) async {
  T? value;
  Object? error;
  var done = false;
  unawaited(
    future.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  await _until(tester, () => done, what);
  if (error case final error?) throw error;
  return value as T;
}

/// Returns null when a capture is as expected, and what is wrong otherwise.
typedef _Problem = String? Function(_Shot shot);

_Problem _pixel(num x, num y, bool Function(_Rgb) test, String expected) =>
    (shot) {
      final c = shot.rgb(x, y);
      return test(c) ? null : 'the pixel at ($x, $y) is $c, not $expected';
    };

_Problem _all(List<_Problem> problems) => (shot) {
  for (final problem in problems) {
    final p = problem(shot);
    if (p != null) return p;
  }
  return null;
};

/// Some pixel of [rect] passes [test].
_Problem _somePixel(Rect rect, bool Function(_Rgb) test, String expected) =>
    (shot) {
      for (var y = rect.top; y <= rect.bottom; y++) {
        for (var x = rect.left; x <= rect.right; x++) {
          if (test(shot.rgb(x, y))) return null;
        }
      }
      return 'no pixel in $rect is $expected';
    };

/// The label of [_style], which is drawn in black blocks around (180, 100),
/// has a pixel left of the center.
final _label = _somePixel(
  const Rect.fromLTRB(150, 90, 172, 110),
  _isBlack,
  'the black of the label',
);

/// Polls until [problem] finds nothing wrong, for at most 20 seconds, then
/// checks again after the map has had time to display a later frame.
Future<_Shot> _eventually(
  WidgetTester tester,
  _Map map,
  _Problem problem,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  var shot = await map.capture();
  var found = problem(shot);
  while (found != null) {
    if (DateTime.now().isAfter(deadline)) fail(found);
    await tester.pump(const Duration(milliseconds: 100));
    shot = await map.capture();
    found = problem(shot);
  }
  await tester.pump(const Duration(milliseconds: 300));
  await Future<void>.delayed(const Duration(milliseconds: 300));
  shot = await map.capture();
  expect(problem(shot), isNull, reason: 'the map changed after it matched');
  return shot;
}

/// Captures after each pumped Flutter frame until [done] finds nothing
/// wrong, for at most 20 seconds, and returns what [always] found wrong in
/// the captures before that.
Future<List<String>> _violationsUntil(
  WidgetTester tester,
  _Map map, {
  required _Problem always,
  required _Problem done,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  final violations = <String>[];
  while (true) {
    await tester.pump(const Duration(milliseconds: 16));
    final shot = await map.capture();
    if (always(shot) case final violation?) violations.add(violation);
    final pending = done(shot);
    if (pending == null) return violations;
    if (DateTime.now().isAfter(deadline)) fail(pending);
  }
}

/// A PNG of [width] by [height] pixels of [color].
Future<Uint8List> _png(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    Paint()..color = color,
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// A loopback HTTP server that answers a request whose path starts with
/// `/<name>/` with the body of that name, and any other request with 404.
class _Server {
  _Server._(this._server, this._bodies) {
    _server.listen((request) {
      final port = request.connectionInfo?.remotePort;
      _log('request ${request.uri} from port $port');
      final segments = request.uri.pathSegments;
      final body = segments.isEmpty ? null : _bodies[segments.first];
      if (body == null) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        request.response.add(body);
      }
      final status = request.response.statusCode;
      request.response.close().then(
        (_) => _log('response $status to ${request.uri}'),
        onError: (Object e) => _log('response to ${request.uri} failed: $e'),
      );
    });
  }

  final _record = <String>[];

  void _log(String event) =>
      _record.add('${DateTime.now().toIso8601String()} $event');

  /// Each request and how its response ended, with the time, for the reason
  /// of a failed expectation: a tile error event has no cause (Pixel 4a (5G),
  /// 2026-12-16: one tile failed in 215 runs).
  String get record => 'requests to ${url('')}:\n${_record.join('\n')}';

  static Future<_Server> start(Map<String, List<int>> bodies) async =>
      _Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0), bodies);

  final HttpServer _server;
  final Map<String, List<int>> _bodies;

  String url(String path) => 'http://127.0.0.1:${_server.port}/$path';

  Future<void> close() => _server.close(force: true);
}

Map<String, Object?> _circle(
  String id,
  String source, {
  String color = '#ff0000',
  double radius = 10,
}) => {
  'id': id,
  'type': 'circle',
  'source': source,
  'paint': {'circle-color': color, 'circle-radius': radius},
};

Map<String, Object?> _line(
  String id,
  String source, {
  String color = '#ff0000',
  Object width = 8,
  Object? filter,
}) => {
  'id': id,
  'type': 'line',
  'source': source,
  'paint': {'line-color': color, 'line-width': width},
  'filter': ?filter,
};

Map<String, Object?> _icon(String id, String source, String image) => {
  'id': id,
  'type': 'symbol',
  'source': source,
  'layout': {
    'icon-image': image,
    'icon-allow-overlap': true,
    'icon-ignore-placement': true,
  },
};

/// A style overlay with the source `route`, a line along y = [y], and the
/// line layer `route-line`.
MapigradeStyleOverlay _route({
  double y = 250,
  String color = '#ff0000',
  Object width = 8,
  OverlayPlacement placement = const OverlayPlacement.belowLabels(),
  Key? key,
}) => MapigradeStyleOverlay(
  key: key,
  sources: {
    'route': OverlaySource.geoJsonMap(
      _collection([
        _lineString([(40, y), (320, y)]),
      ]),
    ),
  },
  layers: [_line('route-line', 'route', color: color, width: width)],
  placement: placement,
);

void main() {
  initializeBinding();
  recordMapEvents();

  group('Style overlay in the children of a map widget', () {
    testWidgets('Circle layer from GeoJSON, inside another widget, queried '
        'by its layer ID', (tester) async {
      final rebuilds = ValueNotifier(0);
      final map = await _show(
        tester,
        children: [
          ValueListenableBuilder(
            valueListenable: rebuilds,
            builder: (context, _, _) => MapigradeStyleOverlay(
              sources: {
                'points': OverlaySource.geoJsonMap(
                  _collection([
                    _point(120, 150, properties: {'name': 'a'}),
                  ]),
                ),
              },
              layers: [_circle('points-circle', 'points')],
            ),
          ),
        ],
      );
      if (kIsWeb) {
        await _until(
          tester,
          () => _drawsSource(map, const Offset(120, 150), 'points'),
          'the circle',
        );
      } else {
        // A circle of radius 10 whose center is within 1 logical pixel of
        // (120, 150).
        await _eventually(
          tester,
          map,
          _all([
            for (final (dx, dy) in [(0, 0), (8, 0), (-8, 0), (0, 8), (0, -8)])
              _pixel(120 + dx, 150 + dy, _isRed, 'the red circle'),
            for (final (dx, dy) in [(12, 0), (-12, 0), (0, 12), (0, -12)])
              _pixel(120 + dx, 150 + dy, _isWhite, 'white outside the circle'),
          ]),
        );
      }

      final features = await _await(
        tester,
        map.controller.queryRenderedFeatures(
          const Offset(120, 150),
          layerIds: ['points-circle'],
        ),
        'the query',
      );
      expect(features, hasLength(1));
      expect(features.single.sourceId, 'points');
      expect(features.single.properties['name'], 'a');
      expect(map.errors, isEmpty);
    });
  });

  group('Overlay sources', () {
    testWidgets('Raster source', (tester) async {
      if (skipOnWeb(appServer)) return;
      final server = await _Server.start({
        'radar': await _png(256, 256, const Color(0xFF00A000)),
      });
      addTearDown(server.close);
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'radar': OverlaySource.json({
                'type': 'raster',
                'tiles': [server.url('radar/{z}/{x}/{y}.png')],
                'tileSize': 256,
              }),
            },
            layers: const [
              {'id': 'radar-raster', 'type': 'raster', 'source': 'radar'},
            ],
          ),
        ],
      );
      await _eventually(
        tester,
        map,
        _all([
          _pixel(60, 60, _isGreen, 'the raster tiles'),
          _pixel(300, 340, _isGreen, 'the raster tiles'),
          _label,
        ]),
      );
      expect(map.errors, isEmpty);
    });

    testWidgets('GeoJSON source from bytes', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'route': OverlaySource.geoJsonBytes(
                utf8.encode(
                  jsonEncode(
                    _collection([
                      _lineString([(40, 250), (320, 250)]),
                    ]),
                  ),
                ),
              ),
            },
            layers: [_line('route-line', 'route')],
          ),
        ],
      );
      await _eventually(tester, map, _pixel(180, 250, _isRed, 'the line'));
    });

    testWidgets('GeoJSON data at a URL', (tester) async {
      if (skipOnWeb(appServer)) return;
      final server = await _Server.start({
        'data': utf8.encode(
          jsonEncode(
            _collection([
              _lineString([(40, 250), (320, 250)]),
            ]),
          ),
        ),
      });
      addTearDown(server.close);
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'route': OverlaySource.json({
                'type': 'geojson',
                'data': server.url('data/route.geojson'),
              }),
            },
            layers: [_line('route-line', 'route')],
          ),
        ],
      );
      await _eventually(tester, map, _pixel(180, 250, _isRed, 'the line'));
      expect(map.errors, isEmpty);
    });

    testWidgets('Clustered points', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'points': OverlaySource.geoJsonMap(
                _collection([
                  for (var i = 0; i < 1000; i++)
                    _point(170 + (i % 40) / 2, 240 + (i ~/ 40) / 2),
                ]),
                options: const {'cluster': true},
              ),
            },
            layers: [_circle('points-circle', 'points', radius: 6)],
          ),
        ],
      );
      await _eventually(
        tester,
        map,
        _somePixel(
          const Rect.fromLTRB(160, 230, 200, 262),
          _isRed,
          'the red of a circle',
        ),
      );
      final features = await _await(
        tester,
        map.controller.queryRenderedFeaturesInRect(
          Offset.zero & _size,
          layerIds: ['points-circle'],
        ),
        'the query',
      );
      expect(features, isNotEmpty);
      expect(features.length, lessThan(1000));
      expect(features.first.properties['cluster'], isTrue);
    });
  });

  group('Overlay style images', () {
    testWidgets('Icon from an asset', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      // The asset is 16 by 16 red pixels, and its 2.0x variant is 32 by 32
      // blue pixels.
      final map = await _show(
        tester,
        children: [
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(devicePixelRatio: 2),
              child: MapigradeStyleOverlay(
                sources: {
                  'places': OverlaySource.geoJsonMap(
                    _collection([_point(240, 150)]),
                  ),
                },
                images: const {
                  'pin': OverlayStyleImage(AssetImage('assets/icons/pin.png')),
                },
                layers: [_icon('places-icon', 'places', 'pin')],
              ),
            ),
          ),
        ],
      );
      await _eventually(
        tester,
        map,
        _all([
          for (final (dx, dy) in [(0, 0), (6, 0), (-6, 0), (0, 6), (0, -6)])
            _pixel(240 + dx, 150 + dy, _isBlue, 'the blue 2.0x variant'),
          for (final (dx, dy) in [(11, 0), (-11, 0), (0, 11), (0, -11)])
            _pixel(240 + dx, 150 + dy, _isWhite, 'white outside the icon'),
        ]),
      );
      expect(map.errors, isEmpty);
    });

    testWidgets('SDF icon colored by the layer', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final black = await _png(16, 16, const Color(0xFF000000));
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'places': OverlaySource.geoJsonMap(
                _collection([_point(240, 150)]),
              ),
            },
            images: {'mark': OverlayStyleImage(MemoryImage(black), sdf: true)},
            layers: [
              {
                ..._icon('places-icon', 'places', 'mark'),
                'paint': {'icon-color': '#ff0000'},
              },
            ],
          ),
        ],
      );
      await _eventually(tester, map, _pixel(240, 150, _isRed, 'the red icon'));
      expect(map.errors, isEmpty);
    });

    testWidgets('Image that fails to load', (tester) async {
      if (skipOnWeb(appServer)) return;
      final server = await _Server.start(const {});
      addTearDown(server.close);
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'places': OverlaySource.geoJsonMap(
                _collection([_point(240, 150)]),
              ),
            },
            images: {
              'pin': OverlayStyleImage(NetworkImage(server.url('pin.png'))),
            },
            layers: [
              {
                'id': 'places-icon',
                'type': 'symbol',
                'source': 'places',
                'layout': {
                  'icon-image': 'pin',
                  'text-field': 'ROAD',
                  'text-font': ['Test'],
                  'text-size': 16,
                  'text-offset': [0, 1.1],
                  'text-allow-overlap': true,
                  'icon-allow-overlap': true,
                },
              },
            ],
          ),
        ],
      );
      await _until(tester, () => map.errors.isNotEmpty, 'the load failure');
      await _eventually(
        tester,
        map,
        _somePixel(
          const Rect.fromLTRB(210, 140, 232, 160),
          _isBlack,
          'the black of the text',
        ),
      );
      expect(map.errors, hasLength(1));
      expect(map.errors.single, isA<MapigradeLoadException>());
      expect(map.errors.single.message, contains('"pin"'));
    });
  });

  group('Overlay style layers', () {
    testWidgets('Layer on a source of the style', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            layers: [
              _line(
                'primary-roads',
                'roads',
                filter: [
                  '==',
                  ['get', 'class'],
                  'primary',
                ],
              ),
            ],
          ),
        ],
      );
      await _eventually(
        tester,
        map,
        _all([
          _pixel(180, 300, _isRed, 'the primary road'),
          _pixel(180, 340, _isWhite, 'no line on the minor road'),
        ]),
      );
      expect(map.errors, isEmpty);
    });

    testWidgets('Layers in list order', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'route': OverlaySource.geoJsonMap(
                _collection([
                  _lineString([(40, 250), (320, 250)]),
                ]),
              ),
            },
            layers: [
              _line('route-red', 'route', width: 14),
              _line('route-blue', 'route', color: '#0000ff', width: 6),
            ],
          ),
        ],
      );
      await _eventually(
        tester,
        map,
        _all([
          _pixel(180, 250, _isBlue, 'the blue line above'),
          _pixel(180, 245, _isRed, 'the red line beside it'),
        ]),
      );
    });
  });

  group('Collisions with the loaded style', () {
    testWidgets('Layer ID that the style has', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'route': OverlaySource.geoJsonMap(
                _collection([
                  _lineString([(40, 250), (320, 250)]),
                ]),
              ),
            },
            layers: [_line('route-line', 'route'), _line('label', 'route')],
          ),
        ],
      );
      await _until(tester, () => map.errors.isNotEmpty, 'the failure');
      await _eventually(
        tester,
        map,
        _all([_pixel(180, 250, _isWhite, 'no line of the overlay'), _label]),
      );
      expect(map.errors, hasLength(1));
      expect(
        map.overlayErrors.single.failure,
        MapigradeOverlayFailure.idConflict,
      );
      expect(map.overlayErrors.single.id, 'label');
    });

    testWidgets('Collision in one style only', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final overlay = MapigradeStyleOverlay(
        sources: {
          'roads': OverlaySource.geoJsonMap(
            _collection([
              _lineString([(40, 250), (320, 250)]),
            ]),
          ),
        },
        layers: [_line('own-roads', 'roads')],
      );
      final map = await _show(tester, children: [overlay]);
      await _until(tester, () => map.errors.isNotEmpty, 'the failure');
      await _eventually(
        tester,
        map,
        _pixel(180, 250, _isWhite, 'no line of the overlay'),
      );
      expect(
        map.overlayErrors.single.failure,
        MapigradeOverlayFailure.idConflict,
      );
      expect(map.overlayErrors.single.id, 'roads');

      await tester.pumpWidget(
        _app(map, style: _style(roads: false), children: [overlay]),
      );
      await _eventually(
        tester,
        map,
        _pixel(180, 250, _isRed, 'the line of the overlay'),
      );
      expect(map.errors, hasLength(1));
    });
  });

  group('Sources that layers name', () {
    testWidgets('Casing below the labels, arrows above, and the source '
        'owner removed', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final blue = await _png(10, 10, const Color(0xFF0000FF));
      // The source has the line and a point at the label.
      final casing = MapigradeStyleOverlay(
        key: const ValueKey('casing'),
        sources: {
          'route': OverlaySource.geoJsonMap(
            _collection([
              _lineString([(40, 100), (320, 100)]),
              _point(180, 100),
            ]),
          ),
        },
        layers: [
          _line(
            'route-line',
            'route',
            width: 30,
            filter: [
              '==',
              ['geometry-type'],
              'LineString',
            ],
          ),
        ],
      );
      final arrows = MapigradeStyleOverlay(
        key: const ValueKey('arrows'),
        images: {'arrow': OverlayStyleImage(MemoryImage(blue))},
        layers: [
          {
            'id': 'route-arrows',
            'type': 'symbol',
            'source': 'route',
            'filter': [
              '==',
              ['geometry-type'],
              'Point',
            ],
            'layout': {
              'icon-image': 'arrow',
              'icon-allow-overlap': true,
              'icon-ignore-placement': true,
            },
          },
        ],
        placement: const OverlayPlacement.top(),
      );
      // The style overlay with the layer comes before the one with its
      // source.
      final map = await _show(tester, children: [arrows, casing]);
      await _eventually(
        tester,
        map,
        _all([
          _pixel(60, 100, _isRed, 'the line'),
          _label,
          _pixel(180, 100, _isBlue, 'the icon above the label'),
        ]),
      );
      expect(map.errors, isEmpty);

      await tester.pumpWidget(_app(map, children: [arrows]));
      await _eventually(
        tester,
        map,
        _all([
          _pixel(60, 100, _isWhite, 'no line'),
          _pixel(180, 100, (c) => !_isBlue(c), 'no icon'),
          _label,
        ]),
      );
      expect(map.errors, isEmpty);
    });

    testWidgets('Source missing in the style', (tester) async {
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'route': OverlaySource.geoJsonMap(
                _collection([
                  _lineString([(40, 250), (320, 250)]),
                ]),
              ),
            },
            layers: [
              _line('route-line', 'route'),
              {
                ..._line('tiles-line', 'openmaptiles'),
                'source-layer': 'transportation',
              },
            ],
          ),
        ],
      );
      await _until(tester, () => map.errors.isNotEmpty, 'the failure');
      if (kIsWeb) {
        expect(
          await _drawsSource(map, const Offset(180, 250), 'route'),
          isFalse,
          reason: 'a line of the overlay',
        );
      } else {
        await _eventually(
          tester,
          map,
          _pixel(180, 250, _isWhite, 'no line of the overlay'),
        );
      }
      expect(map.errors, hasLength(1));
      expect(
        map.overlayErrors.single.failure,
        MapigradeOverlayFailure.sourceMissing,
      );
      expect(map.overlayErrors.single.id, 'openmaptiles');
    });
  });

  group('Placement and order of style overlays', () {
    testWidgets('Default placement, and a style overlay after a polyline '
        'layer', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradePolylineLayer(
            polylines: [
              MapigradePolyline(
                points: [
                  for (final [lng, lat] in [
                    _lngLat(100, 60),
                    _lngLat(100, 140),
                  ])
                    LatLng(lat, lng),
                ],
                color: const Color(0xFFFF0000),
                strokeWidth: 12,
              ),
            ],
          ),
          _route(y: 100, color: '#0000ff', width: 12),
        ],
      );
      await _eventually(
        tester,
        map,
        _all([
          _pixel(100, 70, _isRed, 'the polyline'),
          _pixel(100, 100, _isBlue, 'the line of the style overlay above'),
          _pixel(60, 100, _isBlue, 'the line of the style overlay'),
          _label,
        ]),
      );
      expect(map.errors, isEmpty);
    });
  });

  group('Style overlays across style loads', () {
    testWidgets('Light and dark style', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final overlay = _route(y: 100, width: 30);
      final map = await _show(tester, children: [overlay]);
      await _eventually(
        tester,
        map,
        _all([_pixel(60, 100, _isRed, 'the line'), _label]),
      );

      await tester.pumpWidget(
        _app(map, style: _style(dark: true), children: [overlay]),
      );
      await _eventually(
        tester,
        map,
        _all([
          _pixel(20, 20, _isGrey, 'the background of the dark style'),
          _pixel(60, 100, _isRed, 'the line'),
          _label,
        ]),
      );
      expect(map.stylesLoaded, 2);
      expect(map.errors, isEmpty);
    });
  });

  group('Style overlay updates', () {
    testWidgets('New GeoJSON data', (tester) async {
      MapigradeStyleOverlay overlay(List<(num, num)> points) =>
          MapigradeStyleOverlay(
            sources: {
              'points': OverlaySource.geoJsonMap(
                _collection([for (final (x, y) in points) _point(x, y)]),
              ),
            },
            layers: [_circle('points-circle', 'points')],
          );
      final map = await _show(
        tester,
        children: [
          overlay([(120, 150)]),
        ],
      );
      if (kIsWeb) {
        const first = Offset(120, 150);
        const second = Offset(240, 250);
        await _until(
          tester,
          () => _drawsSource(map, first, 'points'),
          'the first point',
        );
        expect(await _drawsSource(map, second, 'points'), isFalse);
        await tester.pumpWidget(
          _app(
            map,
            children: [
              overlay([(120, 150), (240, 250)]),
            ],
          ),
        );
        // A removed source would leave the first point undrawn for a while.
        var firstMissing = 0;
        await _until(tester, () async {
          if (!await _drawsSource(map, first, 'points')) firstMissing++;
          return _drawsSource(map, second, 'points');
        }, 'the second point');
        expect(firstMissing, 0, reason: 'queries without the first point');
        expect(map.errors, isEmpty);
        return;
      }
      final first = _pixel(120, 150, _isRed, 'the first point');
      await _eventually(
        tester,
        map,
        _all([first, _pixel(240, 250, _isWhite, 'no second point yet')]),
      );

      await tester.pumpWidget(
        _app(
          map,
          children: [
            overlay([(120, 150), (240, 250)]),
          ],
        ),
      );
      final violations = await _violationsUntil(
        tester,
        map,
        always: first,
        done: _pixel(240, 250, _isRed, 'the second point'),
      );
      expect(violations, isEmpty);
      expect(map.errors, isEmpty);
    });

    testWidgets('Raster opacity animation', (tester) async {
      if (skipOnWeb(appServer)) return;
      const colors = [Color(0xFFFF0000), Color(0xFF00A000), Color(0xFF0000FF)];
      const tests = [_isRed, _isGreen, _isBlue];
      final server = await _Server.start({
        for (var i = 0; i < 3; i++) 'step$i': await _png(256, 256, colors[i]),
      });
      addTearDown(server.close);
      MapigradeStyleOverlay overlay(int step) => MapigradeStyleOverlay(
        sources: {
          for (var i = 0; i < 3; i++)
            'radar-$i': OverlaySource.json({
              'type': 'raster',
              'tiles': [server.url('step$i/{z}/{x}/{y}.png')],
              'tileSize': 256,
            }),
        },
        layers: [
          for (var i = 0; i < 3; i++)
            {
              'id': 'radar-$i',
              'type': 'raster',
              'source': 'radar-$i',
              'paint': {
                'raster-opacity': i == step ? 1 : 0,
                'raster-fade-duration': 0,
              },
            },
        ],
      );
      _Problem drawn(int step) =>
          _pixel(60, 300, tests[step], 'the tiles of time step $step');

      final map = await _show(tester, children: [overlay(0)]);
      // Each time step once, so that its tiles have loaded.
      for (final step in [0, 1, 2]) {
        await tester.pumpWidget(_app(map, children: [overlay(step)]));
        await _eventually(tester, map, drawn(step));
      }
      final violations = <String>[];
      for (final step in [0, 1, 2, 0]) {
        final started = DateTime.now();
        await tester.pumpWidget(_app(map, children: [overlay(step)]));
        violations.addAll(
          await _violationsUntil(
            tester,
            map,
            always: _pixel(60, 300, (c) => !_isWhite(c), 'raster tiles'),
            done: drawn(step),
          ),
        );
        final rest =
            const Duration(milliseconds: 500) -
            DateTime.now().difference(started);
        if (rest > Duration.zero) await tester.pump(rest);
      }
      expect(violations, isEmpty);
      expect(map.errors, isEmpty, reason: server.record);
    });

    testWidgets('Style overlay removed', (tester) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(tester, children: [_route()]);
      await _eventually(tester, map, _pixel(180, 250, _isRed, 'the line'));
      expect(
        await _await(
          tester,
          map.controller.style.layerProperty('route-line', 'line-width'),
          'the property',
        ),
        8,
      );

      await tester.pumpWidget(_app(map));
      await _eventually(tester, map, _pixel(180, 250, _isWhite, 'no line'));
      await expectLater(
        _await(
          tester,
          map.controller.style.layerProperty('route-line', 'line-width'),
          'the property',
        ),
        throwsA(
          isA<MapigradeStyleException>().having(
            (e) => e.failure,
            'failure',
            MapigradeStyleFailure.notFound,
          ),
        ),
      );
      // The style has no source `route`: another overlay's layer that names
      // it draws nothing. The map reports no missing source for a source
      // that an overlay had since the style loaded.
      await tester.pumpWidget(
        _app(
          map,
          children: [
            MapigradeStyleOverlay(layers: [_line('other-line', 'route')]),
          ],
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      await _eventually(tester, map, _pixel(180, 250, _isWhite, 'no line'));
      expect(map.errors, isEmpty);
    });
  });

  group('Overlay failures', () {
    testWidgets('Layer that MapLibre rejects, and the corrected layer', (
      tester,
    ) async {
      if (skipOnWeb(mapPixels)) return;
      final map = await _show(
        tester,
        children: [
          MapigradeStyleOverlay(
            sources: {
              'route': OverlaySource.geoJsonMap(
                _collection([
                  _lineString([(40, 250), (320, 250)]),
                  _lineString([(40, 280), (320, 280)]),
                ]),
              ),
            },
            layers: [
              _line('route-line', 'route'),
              _line('route-wide', 'route', width: 'wide'),
            ],
          ),
        ],
      );
      await _until(tester, () => map.errors.isNotEmpty, 'the failure');
      await _eventually(
        tester,
        map,
        _pixel(180, 250, _isWhite, 'no line of the overlay'),
      );
      expect(map.errors, hasLength(1));
      final error = map.overlayErrors.single;
      expect(error.failure, MapigradeOverlayFailure.rejected);
      expect(error.id, 'route-wide');
      // MapLibre's diagnostic.
      expect(error.message, contains('value must be a number'));

      await tester.pumpWidget(_app(map, children: [_route()]));
      await _eventually(tester, map, _pixel(180, 250, _isRed, 'the line'));
      expect(map.errors, hasLength(1));
    });
  });
}
