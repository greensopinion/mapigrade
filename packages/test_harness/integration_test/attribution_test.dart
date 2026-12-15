// Integration tests of the attribution spec (task 4.1 of the
// add-attribution-api change): MapigradeController.attribution of a
// MapigradeMap and of a MapigradeLayer reports the attribution of an asset
// style with an inline attribution and a TileJSON source, and a style switch
// changes it once.
//
//   cd packages/test_harness && flutter test integration_test/attribution_test.dart -d macos
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_mapigrade/flutter_mapigrade.dart' show MapigradeLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';

import 'map_events.dart';
import 'test_counts.dart';

const _styleA = 'asset://assets/attribution_style.json';
const _styleB = 'asset://assets/attribution_style_b.json';
const _initial = MapigradeCamera(center: LatLng(0, 0), zoom: 3);

final _entriesA = [
  MapigradeAttribution(
    '© OpenStreetMap contributors',
    link: Uri.parse('https://www.openstreetmap.org/copyright'),
  ),
  MapigradeAttribution(
    'Tiles © Example',
    link: Uri.parse('https://tiles.example'),
  ),
];
const _entriesB = [MapigradeAttribution('© Other Data')];

typedef _MapBuilder = Widget Function(
  MapigradeController controller,
  String styleUrl,
  List<MapigradeException> errors,
);

Widget _mapigradeMap(
  MapigradeController controller,
  String styleUrl,
  List<MapigradeException> errors,
) => MapigradeMap(
  style: StyleSource.url(styleUrl),
  initialCamera: _initial,
  controller: controller,
  onError: errors.add,
);

/// A flutter_map zoom is one more than a MapLibre zoom.
Widget _mapigradeLayer(
  MapigradeController controller,
  String styleUrl,
  List<MapigradeException> errors,
) => fm.FlutterMap(
  options: fm.MapOptions(
    initialCenter: _initial.center!,
    initialZoom: _initial.zoom! + 1,
  ),
  children: [
    MapigradeLayer(
      style: StyleSource.url(styleUrl),
      controller: controller,
      onError: errors.add,
    ),
  ],
);

/// Pumps until [condition] holds, for at most 20 seconds.
Future<void> _until(
  WidgetTester tester,
  bool Function() condition,
  String what,
  List<MapigradeException> errors,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) failTimedOut(what, errors: errors);
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

bool _sameEntries(List<MapigradeAttribution> a, List<MapigradeAttribution> b) =>
    a.length == b.length && a.toSet().containsAll(b);

Future<void> _reportsAndSwitches(WidgetTester tester, _MapBuilder map) async {
  final controller = MapigradeController();
  final errors = <MapigradeException>[];
  final values = <List<MapigradeAttribution>>[];
  controller.attribution.addListener(
    () => values.add(controller.attribution.value),
  );
  Widget app(String styleUrl) => MaterialApp(
    home: SizedBox(
      width: 360,
      height: 280,
      child: map(controller, styleUrl, errors),
    ),
  );

  await tester.pumpWidget(app(_styleA));
  await _until(
    tester,
    () => _sameEntries(controller.attribution.value, _entriesA),
    'the inline and TileJSON attribution',
    errors,
  );
  // The TileJSON's attribution can arrive after the style's.
  await _pumpFor(tester, const Duration(seconds: 1));
  final beforeSwitch = values.length;

  await tester.pumpWidget(app(_styleB));
  await _until(
    tester,
    () => listEquals(controller.attribution.value, _entriesB),
    'the new style\'s attribution',
    errors,
  );
  await _pumpFor(tester, const Duration(seconds: 1));
  expect(values.length, beforeSwitch + 1, reason: '$values');
  expect(values.last, _entriesB);
  expect(errors, isEmpty);

  await tester.pumpWidget(const SizedBox());
  await tester.pump();
  expect(controller.attribution.value, isEmpty);
}

void main() {
  initializeBinding();
  recordMapEvents();

  testWidgets('a MapigradeMap reports the attribution and its change', (
    tester,
  ) async {
    await _reportsAndSwitches(tester, _mapigradeMap);
  });

  // Scenarios "Style overlay with an attributed raster source" and "Style
  // overlay GeoJSON data changes" (add-style-overlay change).
  testWidgets('a style overlay with an attributed raster source adds its '
      'attribution, and new GeoJSON data notifies nobody', (tester) async {
    final String tiles;
    if (kIsWeb) {
      // The map on web can't read data: URLs.
      tiles = 'asset://assets/transparent_tile.png';
    } else {
      // Answers every tile request with 404, which MapLibre takes as a tile
      // without content.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        request.response.statusCode = HttpStatus.notFound;
        request.response.close().ignore();
      });
      tiles = 'http://127.0.0.1:${server.port}/{z}/{x}/{y}.png';
    }
    const radar = MapigradeAttribution('© Example Radar');
    final controller = MapigradeController();
    final errors = <MapigradeException>[];
    var notifications = 0;
    controller.attribution.addListener(() => notifications++);

    MapigradeStyleOverlay points(double longitude) => MapigradeStyleOverlay(
      sources: {
        'points': OverlaySource.geoJsonMap({
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [longitude, 0],
          },
          'properties': <String, Object?>{},
        }),
      },
      layers: const [
        {'id': 'points-circle', 'type': 'circle', 'source': 'points'},
      ],
    );
    final radarOverlay = MapigradeStyleOverlay(
      sources: {
        'radar': OverlaySource.json({
          'type': 'raster',
          'tiles': [tiles],
          'tileSize': 256,
          'attribution': '&copy; Example Radar',
        }),
      },
      layers: const [
        {'id': 'radar-raster', 'type': 'raster', 'source': 'radar'},
      ],
    );
    Widget app(List<Widget> children) => MaterialApp(
      home: SizedBox(
        width: 360,
        height: 280,
        child: MapigradeMap(
          style: const StyleSource.url(_styleB),
          initialCamera: _initial,
          controller: controller,
          onError: errors.add,
          children: children,
        ),
      ),
    );

    await tester.pumpWidget(app([points(0)]));
    await _until(
      tester,
      () => listEquals(controller.attribution.value, _entriesB),
      "the style's attribution",
      errors,
    );
    await _pumpFor(tester, const Duration(seconds: 1));
    final beforeData = notifications;
    await tester.pumpWidget(app([points(1)]));
    await _pumpFor(tester, const Duration(seconds: 1));
    expect(notifications, beforeData);

    await tester.pumpWidget(app([points(1), radarOverlay]));
    await _until(
      tester,
      () => _sameEntries(controller.attribution.value, [..._entriesB, radar]),
      "the raster source's attribution",
      errors,
    );

    await tester.pumpWidget(app([points(1)]));
    await _until(
      tester,
      () => listEquals(controller.attribution.value, _entriesB),
      'the attribution without the raster source',
      errors,
    );
    expect(errors, isEmpty);
  });

  testWidgets('a MapigradeLayer reports the attribution and its change', (
    tester,
  ) async {
    await _reportsAndSwitches(tester, _mapigradeLayer);
  });
}
