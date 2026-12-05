// Integration tests of the attribution spec (task 4.1 of the
// add-attribution-api change): MapigradeController.attribution of a
// MapigradeMap and of a MapigradeLayer reports the attribution of an asset
// style with an inline attribution and a TileJSON source, and a style switch
// changes it once.
//
//   cd packages/test_harness && flutter test integration_test/attribution_test.dart -d macos
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_mapigrade/flutter_mapigrade.dart' show MapigradeLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/mapigrade.dart';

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
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('timed out waiting for $what');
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
  );
  // The TileJSON's attribution can arrive after the style's.
  await _pumpFor(tester, const Duration(seconds: 1));
  final beforeSwitch = values.length;

  await tester.pumpWidget(app(_styleB));
  await _until(
    tester,
    () => listEquals(controller.attribution.value, _entriesB),
    'the new style\'s attribution',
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
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a MapigradeMap reports the attribution and its change', (
    tester,
  ) async {
    await _reportsAndSwitches(tester, _mapigradeMap);
  });

  testWidgets('a MapigradeLayer reports the attribution and its change', (
    tester,
  ) async {
    await _reportsAndSwitches(tester, _mapigradeLayer);
  });
}
