// Integration tests of MapigradeMap on a globe (task 3.3 of the globe-markers
// change): MapigradeFrame.globe, the frame's conversions on a globe, and the
// markers on a globe.
//
//   cd packages/test_harness && flutter test integration_test/globe_test.dart -d macos
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart';

import 'map_events.dart';

// Narrower than every phone screen, so that the map has this size there too.
const _size = Size(360, 400);
const _europe = LatLng(45, 10);
const _madrid = LatLng(40.4168, -3.7038);
const _adelaide = LatLng(-34.9285, 138.6007);

String _style(String projection) =>
    '{"version": 8, "projection": {"type": "$projection"}, "sources": {}, '
    '"layers": [{"id": "background", "type": "background", '
    '"paint": {"background-color": "#ffffff"}}]}';

class _Map {
  final camera = MapigradeCameraController();
  final controller = MapigradeController();
  int stylesLoaded = 0;

  MapigradeMapState state(WidgetTester tester) =>
      tester.state<MapigradeMapState>(find.byType(MapigradeMap));

  MapigradeFrame frame(WidgetTester tester) => state(tester).displayedFrame!;

  MapTextureController texture(WidgetTester tester) => state(tester).map!;
}

Widget _app(
  _Map map, {
  String projection = 'vertical-perspective',
  MapigradeCamera initial = const MapigradeCamera(center: _europe, zoom: 2),
  List<Widget> children = const [],
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: SizedBox.fromSize(
      size: _size,
      child: MapigradeMap(
        style: StyleSource.json(_style(projection)),
        initialCamera: initial,
        controller: map.controller,
        cameraController: map.camera,
        onStyleLoaded: () => map.stylesLoaded++,
        children: children,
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

/// Pumps until [future] completes.
Future<T> _await<T>(WidgetTester tester, Future<T> future, String what) async {
  T? value;
  var done = false;
  unawaited(
    future.then((v) {
      value = v;
      done = true;
    }),
  );
  await _until(tester, () => done, what);
  return value as T;
}

/// Pumps [app] and waits until the map has loaded its style and displays a
/// frame drawn with it.
Future<_Map> _show(WidgetTester tester, _Map map, Widget app) async {
  await tester.pumpWidget(app);
  await _until(tester, () => map.stylesLoaded > 0, 'the style');
  await _until(
    tester,
    () => map.state(tester).displayedFrame != null,
    'a displayed frame',
  );
  await _settle(tester);
  return map;
}

/// Pumps for a while, so that the frames after a change are displayed.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 25; ++i) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

Future<void> _jump(WidgetTester tester, _Map map, MapigradeCamera to) async {
  await _await(tester, map.camera.jumpTo(to), 'the jump');
  await _settle(tester);
}

/// Where MapLibre's projection of the last rendered frame draws [coordinate].
Offset _theirs(WidgetTester tester, _Map map, LatLng coordinate) => map
    .texture(tester)
    .projectForTesting(coordinate.latitude, coordinate.longitude)!;

RenderMapigradeMarkers _markers(WidgetTester tester) =>
    tester.renderObject(find.byType(MapigradeMarkers));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  recordMapEvents();

  // Spec map-markers, "Frame projection".
  group('frame', () {
    testWidgets('globe follows the projection that the frame draws', (
      tester,
    ) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      expect(map.frame(tester).globe, isTrue);
      await _await(
        tester,
        map.controller.style.setRootProperty('projection', {
          'type': 'mercator',
        }),
        'the projection',
      );
      await _until(tester, () => !map.frame(tester).globe, 'a Mercator frame');
    });

    testWidgets('globe is true while the globe blends into Mercator, and '
        'false after', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          projection: 'globe',
          initial: const MapigradeCamera(center: _europe, zoom: 11.5),
        ),
      );
      expect(map.frame(tester).globe, isTrue);
      await _jump(tester, map, const MapigradeCamera(zoom: 13));
      expect(map.frame(tester).globe, isFalse);
    });

    testWidgets('a coordinate on the near side converts to where MapLibre '
        'draws it, and one on the far side has no position', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      final frame = map.frame(tester);
      final madrid = frame.project(_madrid)!;
      expect((madrid - _theirs(tester, map, _madrid)).distance, lessThan(1));
      expect(frame.project(_adelaide), isNull);
      expect(frame.project(_madrid, altitude: 1000), isNull);
    });

    testWidgets('a position on the globe round-trips, and one outside it has '
        'no coordinate', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(map, initial: const MapigradeCamera(center: _europe, zoom: 1)),
      );
      final frame = map.frame(tester);
      // The globe's radius at zoom 1 is about 163 logical pixels.
      expect(frame.unproject(const Offset(2, 2)), isNull);
      for (final position in const [
        Offset(180, 200),
        Offset(120, 150),
        Offset(250, 300),
      ]) {
        final coordinate = frame.unproject(position)!;
        final back = frame.project(coordinate)!;
        expect((back - position).distance, lessThan(0.5), reason: '$position');
      }
    });
  });

  // Spec map-markers, "Markers on a globe".
  group('markers', () {
    testWidgets('a pin is where MapLibre draws it on the near side, hidden on '
        'the far side, and keeps its State', (tester) async {
      final map = _Map();
      const madrid = Key('madrid'), adelaide = Key('adelaide');
      await _show(
        tester,
        map,
        _app(
          map,
          children: [
            MapigradeMarkers(
              markers: const [
                MapigradeMarker(
                  coordinate: _madrid,
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(key: madrid, width: 20, height: 30),
                ),
                MapigradeMarker(
                  coordinate: _adelaide,
                  alignment: Alignment.bottomCenter,
                  child: _Counter(key: adelaide),
                ),
              ],
            ),
          ],
        ),
      );
      Offset bottomOf(Key key) {
        final box = tester.renderObject<RenderBox>(find.byKey(key));
        return box.localToGlobal(Offset(box.size.width / 2, box.size.height));
      }

      final state = tester.state<_CounterState>(find.byKey(adelaide));
      // At zoom 1 the whole globe is in the map.
      for (final longitude in [10.0, 30.0, 50.0]) {
        await _jump(
          tester,
          map,
          MapigradeCamera(center: LatLng(45, longitude), zoom: 1),
        );
        expect(
          (bottomOf(madrid) - _theirs(tester, map, _madrid)).distance,
          lessThan(1),
          reason: 'longitude $longitude',
        );
        expect(_markers(tester).paintedChildren, [
          tester.renderObject(find.byKey(madrid)),
        ]);
      }
      await _jump(
        tester,
        map,
        const MapigradeCamera(center: LatLng(-30, 140), zoom: 1),
      );
      expect(_markers(tester).paintedChildren, [
        tester.renderObject(find.byKey(adelaide)),
      ]);
      expect(
        (bottomOf(adelaide) - _theirs(tester, map, _adelaide)).distance,
        lessThan(1),
      );
      expect(tester.state<_CounterState>(find.byKey(adelaide)), same(state));
      expect(state.inits, 1);
    });

    testWidgets('a tap on a pin calls its callback', (tester) async {
      final map = _Map();
      var taps = 0;
      const pin = Key('pin');
      await _show(
        tester,
        map,
        _app(
          map,
          projection: 'globe',
          children: [
            MapigradeMarkers(
              markers: [
                MapigradeMarker(
                  coordinate: _madrid,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                    child: const SizedBox(key: pin, width: 30, height: 30),
                  ),
                ),
              ],
            ),
          ],
        ),
      );
      await tester.tap(find.byKey(pin));
      await _settle(tester);
      expect(taps, 1);
    });

    testWidgets('a raised marker and a marker on the map are drawn only when '
        'the frame draws Mercator', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          projection: 'globe',
          initial: const MapigradeCamera(center: _europe, zoom: 10),
          children: [
            MapigradeMarkers(
              markers: const [
                MapigradeMarker(
                  coordinate: _europe,
                  altitude: 1000,
                  child: SizedBox(width: 20, height: 20),
                ),
                MapigradeMarker(
                  coordinate: _europe,
                  pitchAlignment: MarkerAlignment.map,
                  child: SizedBox(width: 20, height: 20),
                ),
              ],
            ),
          ],
        ),
      );
      expect(map.frame(tester).globe, isTrue);
      expect(_markers(tester).paintedChildren, isEmpty);
      await _jump(tester, map, const MapigradeCamera(zoom: 13));
      expect(map.frame(tester).globe, isFalse);
      expect(_markers(tester).paintedChildren, hasLength(2));
    });
  });
}

class _Counter extends StatefulWidget {
  const _Counter({super.key});

  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int inits = 0;

  @override
  void initState() {
    super.initState();
    inits++;
  }

  @override
  Widget build(BuildContext context) => const SizedBox(width: 20, height: 30);
}
