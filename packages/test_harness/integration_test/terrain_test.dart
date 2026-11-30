// Integration tests of MapigradeMap over terrain (task 4.1 of the
// terrain-markers change): conversions, markers and taps on the ground that
// the displayed frame draws, and the default maximum pitch. The terrain is a
// DEM tile that the test writes, and a red circle that the map drapes on it
// marks the target coordinate, so that the tests check against what the map
// draws.
//
//   cd packages/test_harness && flutter test integration_test/terrain_test.dart -d macos
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart';

const _size = Size(360, 400);
const _center = LatLng(0, 0);
// North of the center, so that the pitched camera looks at it.
const _target = LatLng(0.004, 0);
const _initial = MapigradeCamera(center: _center, zoom: 13, pitch: 60);
// One logical pixel at zoom 13 at the equator is about 9.6 m.
const _metersPerPixel = 40075016.68557849 / (512 * 8192);

class _Map {
  final camera = MapigradeCameraController();
  final boundary = GlobalKey();
  final taps = <MapigradeTap>[];
  final errors = <MapigradeException>[];
  int stylesLoaded = 0;

  MapigradeMapState state(WidgetTester tester) =>
      tester.state<MapigradeMapState>(find.byType(MapigradeMap));

  MapigradeFrame frame(WidgetTester tester) => state(tester).displayedFrame!;

  // The center of the red pixels of the map, in logical pixels.
  Future<Offset?> red() async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var sx = 0.0, sy = 0.0, n = 0;
    for (var y = 0; y < image.height; ++y) {
      for (var x = 0; x < image.width; ++x) {
        final o = (y * image.width + x) * 4;
        if (bytes.getUint8(o) > 200 &&
            bytes.getUint8(o + 1) < 80 &&
            bytes.getUint8(o + 2) < 80) {
          sx += x + 0.5;
          sy += y + 0.5;
          ++n;
        }
      }
    }
    return n == 0 ? null : Offset(sx / n, sy / n);
  }
}

// A DEM tile for tile 0/0/0 in terrarium encoding, a cone of 3,000 m around
// 0, 0, written once. Returns the style that drapes a red circle at _target
// on it.
Future<String> _terrainStyle() async {
  final dir = Directory('${Directory.systemTemp.path}/mapigrade-terrain-test');
  final file = File('${dir.path}/0/0/0.png');
  if (!file.existsSync()) {
    const size = 256;
    final pixels = Uint8List(size * size * 4);
    for (var y = 0; y < size; ++y) {
      for (var x = 0; x < size; ++x) {
        final r = math.sqrt(
          math.pow(x + 0.5 - size / 2, 2) + math.pow(y + 0.5 - size / 2, 2),
        );
        final v = 3000 * math.max(0, 1 - r / 100) + 32768;
        final o = (y * size + x) * 4;
        pixels[o] = v ~/ 256;
        pixels[o + 1] = v.floor() % 256;
        pixels[o + 2] = ((v - v.floor()) * 256).floor();
        pixels[o + 3] = 255;
      }
    }
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      size,
      size,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final image = await completer.future;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(png!.buffer.asUint8List());
  }
  return '{"version": 8, "transition": {"duration": 0, "delay": 0}, '
      '"sources": {"dem": {"type": "raster-dem", "encoding": "terrarium", '
      '"tileSize": 256, "maxzoom": 0, '
      '"tiles": ["file://${dir.path}/{z}/{x}/{y}.png"]}, '
      '"target": {"type": "geojson", "data": {"type": "Point", '
      '"coordinates": [${_target.longitude}, ${_target.latitude}]}}}, '
      '"terrain": {"source": "dem", "exaggeration": 1}, '
      '"layers": [{"id": "background", "type": "background", '
      '"paint": {"background-color": "#ffffff"}}, '
      '{"id": "target", "type": "circle", "source": "target", '
      '"paint": {"circle-radius": 6, "circle-color": "#ff0000", '
      '"circle-pitch-alignment": "map"}}]}';
}

Widget _app(
  _Map map,
  String style, {
  CameraLimits? limits,
  List<Widget> children = const [],
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: map.boundary,
      child: SizedBox.fromSize(
        size: _size,
        child: MapigradeMap(
          styleJson: style,
          initialCamera: _initial,
          limits: limits,
          gestures: const MapigradeGestures(
            glides: false,
            doubleTapZoom: false,
          ),
          cameraController: map.camera,
          onTap: map.taps.add,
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
    if (DateTime.now().isAfter(deadline)) fail('timed out waiting for $what');
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Pumps for a while, so that the frames after a change are displayed.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 25; ++i) {
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Shows the terrain and waits until the red circle is drawn on it. Returns
/// the circle's center.
Future<Offset> _show(
  WidgetTester tester,
  _Map map, {
  List<Widget> children = const [],
}) async {
  await tester.pumpWidget(_app(map, await _terrainStyle(), children: children));
  await _until(tester, () => map.stylesLoaded > 0, 'the style');
  await _until(
    tester,
    () => map.state(tester).displayedFrame != null,
    'a displayed frame',
  );
  // The circle moves while the DEM tile loads; wait until it stops moving.
  Offset? last;
  var stable = 0;
  await _until(tester, () async {
    final now = await map.red();
    if (now != null && last != null && (now - last!).distance < 0.1) {
      ++stable;
    } else {
      stable = 0;
    }
    last = now;
    return stable >= 5;
  }, 'the circle on the terrain');
  expect(map.errors, isEmpty);
  return last!;
}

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

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const pin = Key('pin');
  MapigradeMarkers pinAt(LatLng coordinate) => MapigradeMarkers(
    markers: [
      MapigradeMarker(
        coordinate: coordinate,
        alignment: Alignment.bottomCenter,
        child: const SizedBox(key: pin, width: 10, height: 20),
      ),
    ],
  );
  Offset pinBottom(WidgetTester tester) => tester
      .renderObject<RenderBox>(find.byKey(pin))
      .localToGlobal(const Offset(5, 20));

  testWidgets('Coordinate on terrain', (tester) async {
    final map = _Map();
    final circle = await _show(tester, map);
    final frame = map.frame(tester);
    final position = frame.project(_target)!;
    expect((position - circle).distance, lessThan(1));
    // Over the terrain the target is drawn away from where the plane at
    // altitude 0 would put it, so the check above depends on the terrain.
    final flat = frame.positionOfClip(frame.clipOf(_target));
    expect((flat - circle).distance, greaterThan(5));
  });

  testWidgets('Position on terrain', (tester) async {
    final map = _Map();
    final circle = await _show(tester, map);
    final coordinate = map.frame(tester).unproject(circle)!;
    final meters = const Distance().as(LengthUnit.Meter, coordinate, _target);
    expect(meters, lessThan(_metersPerPixel * 1.5));
  });

  testWidgets('Pin on a summit', (tester) async {
    final map = _Map();
    final circle = await _show(tester, map, children: [pinAt(_target)]);
    expect((pinBottom(tester) - circle).distance, lessThan(1));
  });

  testWidgets('Arrow on a slope', (tester) async {
    final map = _Map();
    const arrow = Key('arrow');
    final circle = await _show(
      tester,
      map,
      children: [
        MapigradeMarkers(
          markers: const [
            MapigradeMarker(
              coordinate: _target,
              pitchAlignment: MarkerAlignment.map,
              child: SizedBox(key: arrow, width: 20, height: 20),
            ),
          ],
        ),
      ],
    );
    final center = tester
        .renderObject<RenderBox>(find.byKey(arrow))
        .localToGlobal(const Offset(10, 10));
    expect((center - circle).distance, lessThan(1));
  });

  testWidgets('Marker added while the map is idle', (tester) async {
    final map = _Map();
    final circle = await _show(tester, map);
    final frameId = map.frame(tester).frameId;
    await tester.pumpWidget(
      _app(map, await _terrainStyle(), children: [pinAt(_target)]),
    );
    expect(map.frame(tester).frameId, frameId);
    expect((pinBottom(tester) - circle).distance, lessThan(1));
  });

  testWidgets('Camera moves over terrain', (tester) async {
    final map = _Map();
    await _show(tester, map, children: [pinAt(_target)]);
    var done = false;
    unawaited(
      map.camera
          .easeTo(
            const MapigradeCamera(bearing: 30, pitch: 45, zoom: 13.3),
            duration: const Duration(seconds: 2),
          )
          .then((_) => done = true),
    );
    var checked = 0;
    while (!done) {
      await tester.pump(const Duration(milliseconds: 16));
      final frame = map.state(tester).displayedFrame!;
      final expected = frame.project(_target);
      if (expected == null) continue;
      expect((pinBottom(tester) - expected).distance, lessThan(1));
      ++checked;
    }
    // The Android emulator renders in software and shows about 10 frames in
    // the ease; the check only needs frames during the movement.
    expect(checked, greaterThan(5));
    await _settle(tester);
    final circle = await map.red();
    expect((pinBottom(tester) - circle!).distance, lessThan(1));
  });

  testWidgets('Tap on terrain', (tester) async {
    final map = _Map();
    final circle = await _show(tester, map);
    await tester.tapAt(circle);
    await _settle(tester);
    final tap = map.taps.single;
    final meters = const Distance().as(
      LengthUnit.Meter,
      tap.coordinate!,
      _target,
    );
    expect(meters, lessThan(_metersPerPixel * 1.5));
  });

  testWidgets('Default maximum pitch', (tester) async {
    final map = _Map();
    await _show(tester, map);
    await _await(
      tester,
      map.camera.jumpTo(const MapigradeCamera(pitch: 85)),
      'the jump',
    );
    await _settle(tester);
    expect(map.frame(tester).camera.pitch, closeTo(85, 1e-6));
  });
}
