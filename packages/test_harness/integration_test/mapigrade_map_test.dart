// Integration tests of MapigradeMap (tasks 7.1 and 7.2 of the
// add-mapigrade-map change): the camera, its commands, limits and streams,
// markers and the frame projection, polylines and feature queries, driven by
// the camera controller, and a few tests from gesture to camera.
//
//   cd packages/test_harness && flutter test integration_test/mapigrade_map_test.dart -d macos
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart';
import 'package:test_harness/feature_query_style.dart';

import 'map_events.dart';
import 'test_counts.dart';

// Narrower than every phone screen, so that the map has this size there too.
const _size = Size(360, 400);
const _center = LatLng(0, 0);

const _plainStyle =
    '{"version": 8, "sources": {}, "layers": [{"id": "background", '
    '"type": "background", "paint": {"background-color": "#ffffff"}}]}';

class _Map {
  final camera = MapigradeCameraController();
  final controller = MapigradeController();
  final boundary = GlobalKey();
  final taps = <MapigradeTap>[];
  final errors = <MapigradeException>[];
  int stylesLoaded = 0;

  MapigradeMapState state(WidgetTester tester) =>
      tester.state<MapigradeMapState>(find.byType(MapigradeMap));

  MapigradeFrame frame(WidgetTester tester) => state(tester).displayedFrame!;

  MapTextureController texture(WidgetTester tester) => state(tester).map!;

  Future<List<int>> pixelAt(Offset p) async {
    final boundary =
        this.boundary.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final o = (p.dy.floor() * image.width + p.dx.floor()) * 4;
    return [bytes.getUint8(o), bytes.getUint8(o + 1), bytes.getUint8(o + 2)];
  }
}

Widget _app(
  _Map map, {
  String style = _plainStyle,
  MapigradeCamera initial = const MapigradeCamera(center: _center, zoom: 14),
  CameraLimits? limits,
  MapigradeGestures gestures = const MapigradeGestures(),
  List<Widget> children = const [],
}) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: map.boundary,
      child: SizedBox.fromSize(
        size: _size,
        child: MapigradeMap(
          style: StyleSource.json(style),
          initialCamera: initial,
          limits: limits,
          gestures: gestures,
          controller: map.controller,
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
    if (DateTime.now().isAfter(deadline)) failTimedOut(what);
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Pumps [app] and waits until the map has loaded its style and displayed a
/// frame. The map's events can come before a test could subscribe to them, so
/// the wait for the style uses the widget's callback.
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

/// Two fingers on the map.
class _Fingers {
  _Fingers(this._a, this._b, this._time);

  final TestGesture _a, _b;
  final Duration _time;

  /// Puts two fingers down and moves them through the positions that [at]
  /// gives for 0 to 1. They stay down, and still for long enough that nothing
  /// glides.
  static Future<_Fingers> drag(
    WidgetTester tester,
    (Offset, Offset) Function(double t) at,
  ) async {
    const steps = 30;
    final a = await tester.startGesture(at(0).$1, pointer: 1);
    final b = await tester.startGesture(at(0).$2, pointer: 2);
    for (var i = 1; i <= steps; ++i) {
      final time = Duration(milliseconds: 16 * i);
      await a.moveTo(at(i / steps).$1, timeStamp: time);
      await b.moveTo(at(i / steps).$2, timeStamp: time);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await _settle(tester);
    return _Fingers(a, b, const Duration(milliseconds: 16 * steps + 500));
  }

  Future<void> lift() async {
    await _a.up(timeStamp: _time);
    await _b.up(timeStamp: _time);
  }
}

/// Two fingers that move up by [distance] together, or down if negative.
(Offset, Offset) Function(double) _tilt(double distance) => (t) {
  final y = 200 + distance / 2 - distance * t;
  return (Offset(130, y), Offset(230, y));
};

/// The distance that the map moves on after a pan to the right, released at
/// [speed] logical pixels per second, until the camera rests.
Future<double> _glide(WidgetTester tester, double speed) async {
  final map = _Map();
  await _show(tester, map, _app(map));
  final changes = _Changes(map);
  const start = Offset(20, 200);
  const steps = 20;
  final grabbed = map.frame(tester).unproject(start)!;
  final gesture = await tester.startGesture(start);
  var end = start;
  for (var i = 1; i <= steps; ++i) {
    end = start + Offset(speed * 0.016 * i, 0);
    await gesture.moveTo(end, timeStamp: Duration(milliseconds: 16 * i));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await gesture.up(timeStamp: const Duration(milliseconds: 16 * steps));
  await _until(tester, () => changes.rests.isNotEmpty, 'a rest');
  await _settle(tester);
  return map.frame(tester).project(grabbed)!.dx - end.dx;
}

/// Records the camera changes and rests of [map].
class _Changes {
  _Changes(_Map map) {
    addTearDown(map.camera.cameraChanges.listen(changes.add).cancel);
    addTearDown(map.camera.rests.listen(rests.add).cancel);
  }

  final changes = <CameraChange>[];
  final rests = <MapigradeCamera>[];
}

void main() {
  initializeBinding();
  recordMapEvents();

  // Spec map-widget, "Map hidden in the application" (design D300 of the
  // light-sleep-when-covered change).
  group('hidden in the application', () {
    testWidgets('an opaque page sleeps the map, and the pop displays the '
        'kept frame, then the latest camera', (tester) async {
      // False when the application lacks a method that the native library
      // calls, for example in a build that R8 shrank with a wrong keep rule.
      expect(Mapigrade.isSupported, isTrue);
      final map = _Map();
      await _show(tester, map, _app(map));
      final texture = map.texture(tester);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const ColoredBox(color: Colors.black),
          ),
        ),
      );
      await _until(tester, () => texture.stats().sleeps == 1, 'the sleep');
      unawaited(
        map.camera.jumpTo(
          const MapigradeCamera(center: LatLng(0.01, 0.01), zoom: 14),
        ),
      );

      navigator.pop();
      await tester.pump();
      // On web a capture has no map pixels (web_skips.dart), so only the
      // sleep and the latest camera are checked there.
      if (!kIsWeb) {
        // The route transition repaints the boundary, which can't be
        // captured until it is painted.
        List<int>? pixel;
        for (var i = 0; pixel == null; i++) {
          try {
            pixel = await map.pixelAt(
              Offset(_size.width / 2, _size.height / 2),
            );
          } on AssertionError {
            if (i == 5) rethrow;
            await tester.pump();
          }
        }
        expect(pixel, [
          255,
          255,
          255,
        ], reason: 'the kept frame is displayed while the map wakes');
      }
      await _until(
        tester,
        () => (map.frame(tester).camera.center!.latitude - 0.01).abs() < 1e-6,
        'the latest camera',
      );
      expect(map.stylesLoaded, 1);
      expect(map.errors, isEmpty);
    });

    testWidgets('a dialog does not sleep the map', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        showDialog<void>(
          context: navigator.context,
          builder: (_) => const AlertDialog(content: Text('dialog')),
        ),
      );
      await _settle(tester);
      await _settle(tester);
      expect(map.texture(tester).stats().sleeps, 0);
      navigator.pop();
      await _settle(tester);
    });
  });

  group('camera', () {
    testWidgets('the first frame has the initial camera', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(
            center: _center,
            zoom: 14,
            bearing: 30,
            pitch: 45,
            roll: 10,
            fieldOfView: 50,
          ),
        ),
      );
      final camera = map.frame(tester).camera;
      expect(camera.zoom, closeTo(14, 0.001));
      expect(camera.bearing, closeTo(30, 0.001));
      expect(camera.pitch, closeTo(45, 0.001));
      expect(camera.roll, closeTo(10, 0.001));
      expect(camera.fieldOfView, closeTo(50, 0.001));
      expect(map.camera.camera, camera);
    });

    // The scenarios of the map-widget spec name a map 800 logical pixels
    // tall, which doesn't fit the macOS test window. These tests use the
    // same fractions in a map 400 logical pixels tall; the native tests
    // check the 800-pixel values.
    testWidgets('focus moves the center', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(
            center: _center,
            zoom: 14,
            focus: FractionalOffset(0.5, 0.75),
          ),
        ),
      );
      final frame = map.frame(tester);
      final p = frame.project(_center)!;
      expect(p.dy, closeTo(_size.height / 2 + _size.height / 4, 0.5));
      expect(p.dx, closeTo(_size.width / 2, 0.5));
      expect(frame.camera.focus!.dx, closeTo(0.5, 0.001));
      expect(frame.camera.focus!.dy, closeTo(0.75, 0.001));
    });

    testWidgets('without a focus the center is in the middle', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      final frame = map.frame(tester);
      final p = frame.project(_center)!;
      expect(p.dy, closeTo(_size.height / 2, 0.5));
      expect(p.dx, closeTo(_size.width / 2, 0.5));
      expect(frame.camera.focus, FractionalOffset.center);
    });

    testWidgets('a fit with uneven padding centers the bounds in the rest', (
      tester,
    ) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      final bounds = GeoBounds(
        const LatLng(10, 20),
        const LatLng(10.01, 20.02),
      );
      const padding = EdgeInsets.fromLTRB(20, 200, 20, 20);
      final fit = await _await(
        tester,
        map.camera.fitBounds(bounds, padding: padding, pitch: 0),
        'the fit',
      );
      expect(fit, CameraTransitionOutcome.completed);
      await _settle(tester);
      final frame = map.frame(tester);
      for (final corner in [
        bounds.southWest,
        bounds.northEast,
        LatLng(bounds.southWest.latitude, bounds.northEast.longitude),
        LatLng(bounds.northEast.latitude, bounds.southWest.longitude),
      ]) {
        final p = frame.project(corner)!;
        expect(p.dx, inInclusiveRange(20 - 0.5, _size.width - 20 + 0.5));
        expect(p.dy, inInclusiveRange(200 - 0.5, _size.height - 20 + 0.5));
      }
      final middle = frame.project(
        LatLng(
          (bounds.southWest.latitude + bounds.northEast.latitude) / 2,
          (bounds.southWest.longitude + bounds.northEast.longitude) / 2,
        ),
      )!;
      // The middle of the 180 logical pixels below the top padding.
      expect(middle.dy, closeTo(200 + 180 / 2, 1));
      expect(middle.dx, closeTo(_size.width / 2, 1));
      expect(frame.camera.focus!.dx, closeTo(0.5, 0.001));
      expect(frame.camera.focus!.dy, closeTo(290 / 400, 0.001));
    });

    testWidgets('the frame projection matches MapLibre\'s projection', (
      tester,
    ) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(
            center: LatLng(48.2, 16.37),
            zoom: 14,
            bearing: 30,
            pitch: 60,
          ),
        ),
      );
      final frame = map.frame(tester);
      for (final c in const [
        LatLng(48.2, 16.37),
        LatLng(48.205, 16.375),
        LatLng(48.197, 16.36),
        LatLng(48.21, 16.38),
      ]) {
        final mine = frame.project(c)!;
        final theirs = map
            .texture(tester)
            .projectForTesting(c.latitude, c.longitude)!;
        expect((mine - theirs).distance, lessThan(0.1), reason: '$c');
      }
    });

    testWidgets('commands complete with their outcomes', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      final jump = await _await(
        tester,
        map.camera.jumpTo(const MapigradeCamera(zoom: 12)),
        'the jump',
      );
      expect(jump, CameraTransitionOutcome.completed);
      await _settle(tester);
      expect(map.frame(tester).camera.zoom, closeTo(12, 1e-6));

      final ease = map.camera.easeTo(
        const MapigradeCamera(zoom: 16),
        duration: const Duration(seconds: 5),
      );
      await _settle(tester);
      map.camera.cancelTransitions();
      expect(
        await _await(tester, ease, 'the ease'),
        CameraTransitionOutcome.cancelled,
      );

      final route = [
        const LatLng(0.01, -0.02),
        const LatLng(-0.015, 0.01),
        const LatLng(0.005, 0.03),
      ];
      final fit = await _await(
        tester,
        map.camera.fitBounds(
          GeoBounds.fromPoints(route),
          padding: const EdgeInsets.all(20),
        ),
        'the fit',
      );
      expect(fit, CameraTransitionOutcome.completed);
      await _settle(tester);
      final frame = map.frame(tester);
      for (final point in route) {
        final p = frame.project(point)!;
        expect(p.dx, inInclusiveRange(19, _size.width - 19), reason: '$point');
        expect(p.dy, inInclusiveRange(19, _size.height - 19), reason: '$point');
      }
    });

    testWidgets('limits hold the camera', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(center: _center, zoom: 14, pitch: 45),
        ),
      );
      await tester.pumpWidget(
        _app(
          map,
          initial: const MapigradeCamera(center: _center, zoom: 14, pitch: 45),
          limits: CameraLimits(
            maxPitch: 30,
            bounds: GeoBounds(
              const LatLng(-0.01, -0.01),
              const LatLng(0.01, 0.01),
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(map.frame(tester).camera.pitch, closeTo(30, 0.001));
      await _await(
        tester,
        map.camera.jumpTo(
          const MapigradeCamera(center: LatLng(1, 1), pitch: 60),
        ),
        'the jump',
      );
      await _settle(tester);
      final camera = map.frame(tester).camera;
      expect(camera.pitch, closeTo(30, 0.001));
      expect(camera.center!.latitude, lessThanOrEqualTo(0.01 + 1e-9));
      expect(camera.center!.longitude, lessThanOrEqualTo(0.01 + 1e-9));
    });

    // Designs D482 and D483 of the adopt-ffi-0-202612-3 change.
    testWidgets('a jump sets the pitch and the bearing at low zoom', (
      tester,
    ) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      await _await(
        tester,
        map.camera.jumpTo(
          const MapigradeCamera(zoom: 2, pitch: 50, bearing: 90),
        ),
        'the jump',
      );
      await _settle(tester);
      final camera = map.frame(tester).camera;
      expect(camera.zoom, closeTo(2, 0.001));
      expect(camera.pitch, closeTo(50, 0.001));
      expect(camera.bearing, closeTo(90, 0.001));
    });

    testWidgets('an ease past a limit stops at the limit', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map, limits: CameraLimits(maxZoom: 16)));
      final recorded = _Changes(map);
      await _await(
        tester,
        map.camera.easeTo(
          const MapigradeCamera(zoom: 18),
          duration: const Duration(milliseconds: 500),
        ),
        'the ease',
      );
      await _settle(tester);
      expect(recorded.changes, isNotEmpty);
      for (final change in recorded.changes) {
        expect(change.camera.zoom, lessThanOrEqualTo(16 + 1e-9));
      }
      expect(map.frame(tester).camera.zoom, closeTo(16, 1e-6));
    });

    testWidgets('an ease reports command changes and one rest', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map));
      final changes = <CameraChange>[];
      final rests = <MapigradeCamera>[];
      final subscriptions = [
        map.camera.cameraChanges.listen(changes.add),
        map.camera.rests.listen(rests.add),
      ];
      await _await(
        tester,
        map.camera.easeTo(
          const MapigradeCamera(zoom: 15),
          duration: const Duration(milliseconds: 500),
        ),
        'the ease',
      );
      await _until(tester, () => rests.isNotEmpty, 'a rest');
      await _settle(tester);
      for (final s in subscriptions) {
        await s.cancel();
      }
      expect(changes.length, greaterThan(2));
      expect(
        changes.map((c) => c.source),
        everyElement(CameraChangeSource.command),
      );
      expect(rests, hasLength(1));
      expect(rests.single.zoom, closeTo(15, 1e-6));
    });
  });

  group('children', () {
    testWidgets('a marker is at the coordinate where MapLibre draws it under '
        'pitch, and a marker behind the camera is hidden', (tester) async {
      final map = _Map();
      const pin = Key('pin');
      const coordinate = LatLng(0.002, 0.001);
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(center: _center, zoom: 14, pitch: 45),
          children: [
            MapigradeMarkers(
              markers: const [
                MapigradeMarker(
                  coordinate: coordinate,
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(key: pin, width: 20, height: 30),
                ),
                MapigradeMarker(
                  coordinate: LatLng(-5, 0),
                  child: SizedBox(width: 20, height: 30),
                ),
              ],
            ),
          ],
        ),
      );
      final box = tester.renderObject<RenderBox>(find.byKey(pin));
      final drawn = box.localToGlobal(const Offset(10, 30));
      final theirs = map
          .texture(tester)
          .projectForTesting(coordinate.latitude, coordinate.longitude)!;
      expect((drawn - theirs).distance, lessThan(1));
      await _await(
        tester,
        map.camera.jumpTo(const MapigradeCamera(pitch: 80)),
        'the jump',
      );
      await _settle(tester);
      final markers = tester.renderObject<RenderMapigradeMarkers>(
        find.byType(MapigradeMarkers),
      );
      expect(markers.paintedChildren, [box]);
    });

    testWidgets('a raised marker is where the frame projects its point, above '
        'the coordinate on the ground', (tester) async {
      final map = _Map();
      const pin = Key('pin');
      const coordinate = LatLng(0.002, 0.001);
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(center: _center, zoom: 13, pitch: 60),
          children: [
            MapigradeMarkers(
              markers: const [
                MapigradeMarker(
                  coordinate: coordinate,
                  altitude: 1000,
                  alignment: Alignment.bottomCenter,
                  child: SizedBox(key: pin, width: 20, height: 30),
                ),
              ],
            ),
          ],
        ),
      );
      final drawn = tester
          .renderObject<RenderBox>(find.byKey(pin))
          .localToGlobal(const Offset(10, 30));
      final expected = map.frame(tester).project(coordinate, altitude: 1000)!;
      expect((drawn - expected).distance, lessThan(1));
      final ground = map
          .texture(tester)
          .projectForTesting(coordinate.latitude, coordinate.longitude)!;
      expect(drawn.dy, lessThan(ground.dy - 10));
    });

    testWidgets('a polyline is drawn at its coordinates under pitch', (
      tester,
    ) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(center: _center, zoom: 14, pitch: 45),
          children: [
            MapigradePolylineLayer(
              polylines: [
                MapigradePolyline(
                  points: const [LatLng(-0.002, 0), LatLng(0.002, 0)],
                  color: const Color(0xFFFF0000),
                  strokeWidth: 6,
                ),
              ],
            ),
          ],
        ),
      );
      if (kIsWeb) {
        // A capture has no map pixels on web: a query at the projected point
        // that finds the polyline shows that the map draws it there.
        var found = false;
        for (var i = 0; i < 500 && !found; ++i) {
          await tester.pump(const Duration(milliseconds: 20));
          final p = map.frame(tester).project(const LatLng(0.0005, 0))!;
          final features = await _await(
            tester,
            map.controller.queryRenderedFeatures(p, radius: 2),
            'the query',
          );
          found = features.any(
            (f) => f.sourceId.startsWith('mapigrade-polyline-'),
          );
        }
        expect(found, isTrue);
        return;
      }
      // The frame that has the polyline is displayed an unknown time after the
      // style loads, so wait for the pixel and not for a duration.
      var c = <int>[];
      bool red() => c.isNotEmpty && c[0] > 200 && c[1] < 80;
      for (var i = 0; i < 500 && !red(); ++i) {
        await tester.pump(const Duration(milliseconds: 20));
        final p = map.frame(tester).project(const LatLng(0.0005, 0))!;
        c = await map.pixelAt(p);
      }
      expect(red(), isTrue, reason: '$c');
    });

    testWidgets('a feature query finds the road at its position under pitch', (
      tester,
    ) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          style: featureQueryStyle(),
          initial: const MapigradeCamera(center: _center, zoom: 12, pitch: 45),
        ),
      );
      final p = map
          .frame(tester)
          .project(const LatLng(0.003, primaryRouteLongitude))!;
      final features = await _await(
        tester,
        map.controller.queryRenderedFeatures(p),
        'the query',
      );
      expect(features.map((f) => f.id), contains(1));
    });
  });

  group('gestures', () {
    const noGlides = MapigradeGestures(glides: false, doubleTapZoom: false);

    testWidgets('a drag pans by its distance on the ground', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map, gestures: noGlides));
      const start = Offset(180, 250), end = Offset(240, 210);
      final grabbed = map.frame(tester).unproject(start)!;
      final gesture = await tester.startGesture(start);
      for (var i = 1; i <= 20; ++i) {
        await gesture.moveTo(
          Offset.lerp(start, end, i / 20)!,
          timeStamp: Duration(milliseconds: 16 * i),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      await gesture.up(timeStamp: const Duration(milliseconds: 400));
      await _settle(tester);
      final p = map.frame(tester).project(grabbed)!;
      expect((p - end).distance, lessThan(1));
    });

    testWidgets('a pinch zooms by its scale', (tester) async {
      final map = _Map();
      await _show(tester, map, _app(map, gestures: noGlides));
      final zoom = map.frame(tester).camera.zoom!;
      final a = await tester.startGesture(const Offset(130, 200), pointer: 1);
      final b = await tester.startGesture(const Offset(230, 200), pointer: 2);
      for (var i = 1; i <= 20; ++i) {
        final t = Duration(milliseconds: 16 * i);
        await a.moveTo(Offset(130 - 2.5 * i, 200), timeStamp: t);
        await b.moveTo(Offset(230 + 2.5 * i, 200), timeStamp: t);
        await tester.pump(const Duration(milliseconds: 16));
      }
      await a.up(timeStamp: const Duration(milliseconds: 400));
      await b.up(timeStamp: const Duration(milliseconds: 400));
      await _settle(tester);
      // The fingers went from 100 to 200 logical pixels apart. The recognizer
      // starts a pinch once half the change of the spread passes its touch
      // slop of 8 pixels, which the move to 117.5 pixels does, and the zoom
      // follows the spread from the position before that move, 115 pixels.
      expect(
        map.frame(tester).camera.zoom,
        closeTo(zoom + math.log(200 / 115) / math.ln2, 0.01),
      );
    });

    // Design D484 of the adopt-ffi-0-202612-3 change.
    testWidgets('a pinch past the minimum zoom returns to it', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          initial: const MapigradeCamera(center: _center, zoom: 4),
          limits: CameraLimits(minZoom: 4),
        ),
      );
      final recorded = _Changes(map);
      final fingers = await _Fingers.drag(
        tester,
        (t) => (Offset(180, 60 + 110 * t), Offset(180, 340 - 110 * t)),
      );
      expect(map.frame(tester).camera.zoom, lessThan(3.9));
      for (final change in recorded.changes) {
        expect(change.camera.zoom, greaterThanOrEqualTo(3.25));
      }
      expect(recorded.rests, isEmpty);
      recorded.changes.clear();
      await fingers.lift();
      await _until(tester, () => recorded.rests.isNotEmpty, 'the rest');
      await _settle(tester);
      expect(recorded.rests, hasLength(1));
      expect(recorded.rests.single.zoom, closeTo(4, 1e-6));
      expect(recorded.changes, isNotEmpty);
      expect(
        recorded.changes.map((c) => c.source),
        everyElement(CameraChangeSource.gesture),
      );
    });

    for (final (limits, maximum) in [
      (CameraLimits(maxPitch: 60), 60.0),
      (null, 85.0),
    ]) {
      testWidgets('a tilt past the maximum pitch $maximum returns to it', (
        tester,
      ) async {
        final map = _Map();
        await _show(
          tester,
          map,
          _app(
            map,
            initial: MapigradeCamera(
              center: _center,
              zoom: 14,
              pitch: maximum - 5,
            ),
            limits: limits,
          ),
        );
        final recorded = _Changes(map);
        final fingers = await _Fingers.drag(tester, _tilt(200));
        expect(map.frame(tester).camera.pitch, greaterThan(maximum + 1));
        for (final change in recorded.changes) {
          expect(change.camera.pitch, lessThanOrEqualTo(maximum + 12));
        }
        await fingers.lift();
        await _until(tester, () => recorded.rests.isNotEmpty, 'the rest');
        await _settle(tester);
        expect(map.frame(tester).camera.pitch, closeTo(maximum, 1e-6));
      });
    }

    // Design D485 of the adopt-ffi-0-202612-3 change.
    testWidgets('a twist meets resistance near north while the snap to north '
        'is on', (tester) async {
      Future<(double held, double lifted)> twist({required bool snap}) async {
        final map = _Map();
        await _show(
          tester,
          map,
          _app(
            map,
            initial: const MapigradeCamera(
              center: _center,
              zoom: 14,
              bearing: 40,
            ),
            gestures: MapigradeGestures(glides: false, snapToNorth: snap),
          ),
        );
        // Clockwise by 50 degrees, of which the recognizer uses 14 to tell a
        // twist from a pinch. The rest turns the bearing towards north.
        final fingers = await _Fingers.drag(tester, (t) {
          final angle = 50 * t * math.pi / 180;
          final arm = Offset(math.cos(angle), math.sin(angle)) * 100;
          return (const Offset(180, 200) - arm, const Offset(180, 200) + arm);
        });
        final held = map.frame(tester).camera.bearing!;
        await fingers.lift();
        await _settle(tester);
        final lifted = map.frame(tester).camera.bearing!;
        await tester.pumpWidget(const SizedBox());
        return (held, lifted);
      }

      final (free, freeLifted) = await twist(snap: false);
      final (resisted, _) = await twist(snap: true);
      expect(free, inInclusiveRange(2, 12));
      expect(resisted - free, greaterThan(0.5));
      expect(freeLifted, closeTo(free, 0.5));
    });

    // Design D484 of the adopt-ffi-0-202612-3 change: the positions of a frame
    // whose camera a gesture holds past a limit.
    for (final (name, limits, at, held)
        in <
          (
            String,
            CameraLimits,
            (Offset, Offset) Function(double),
            bool Function(MapigradeCamera),
          )
        >[
          (
            'past the bounds',
            CameraLimits(
              bounds: GeoBounds(
                const LatLng(-0.001, -0.001),
                const LatLng(0.001, 0.001),
              ),
            ),
            (t) => (Offset(80 + 180 * t, 150), Offset(80 + 180 * t, 250)),
            (c) => c.center!.longitude < -0.0011,
          ),
          (
            'at a negative pitch',
            CameraLimits(),
            _tilt(-200),
            (c) => c.pitch! < -1,
          ),
        ]) {
      testWidgets('markers and the projection while a gesture holds the '
          'camera $name', (tester) async {
        const coordinate = LatLng(0.002, 0.001);
        const marker = Key('marker');
        final map = _Map();
        await _show(
          tester,
          map,
          _app(
            map,
            limits: limits,
            children: [
              MapigradeMarkers(
                markers: const [
                  MapigradeMarker(
                    coordinate: coordinate,
                    child: SizedBox(key: marker, width: 20, height: 20),
                  ),
                ],
              ),
            ],
          ),
        );
        final fingers = await _Fingers.drag(tester, at);
        final frame = map.frame(tester);
        expect(held(frame.camera), isTrue, reason: '${frame.camera}');
        final projected = frame.project(coordinate)!;
        final theirs = map
            .texture(tester)
            .projectForTesting(coordinate.latitude, coordinate.longitude)!;
        expect((projected - theirs).distance, lessThan(0.1));
        expect(
          (tester.getCenter(find.byKey(marker)) - projected).distance,
          lessThan(1),
        );
        for (final p in const [
          Offset(20, 20),
          Offset(180, 200),
          Offset(340, 380),
        ]) {
          final back = frame.project(frame.unproject(p)!)!;
          expect((back - p).distance, lessThan(1), reason: '$p');
        }
        await fingers.lift();
        await _settle(tester);
      });
    }

    testWidgets('a tap reports the coordinate that the displayed frame draws '
        'at its position', (tester) async {
      final map = _Map();
      await _show(
        tester,
        map,
        _app(
          map,
          gestures: noGlides,
          initial: const MapigradeCamera(center: _center, zoom: 14, pitch: 45),
        ),
      );
      const at = Offset(150, 260);
      await tester.tapAt(at);
      await _settle(tester);
      final tap = map.taps.single;
      expect(tap.position, at);
      final theirs = map
          .texture(tester)
          .projectForTesting(
            tap.coordinate!.latitude,
            tap.coordinate!.longitude,
          )!;
      expect((theirs - at).distance, lessThan(1));
    });

    // Spec map-gestures, "Glide decay" (design D561 of the
    // adopt-ffi-0-202612-5 change).
    testWidgets('a pan released at 1000 px/s glides as the platform does', (
      tester,
    ) async {
      final glide = await _glide(tester, 1000);
      final scrollView =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.macOS);
      expect(
        glide,
        scrollView ? inInclusiveRange(450, 520) : inInclusiveRange(180, 220),
      );
    });

    testWidgets('a pan released at 150 px/s doesn\'t glide', (tester) async {
      expect((await _glide(tester, 150)).abs(), lessThan(1));
    });

    for (final eased in [false, true]) {
      testWidgets('a fit${eased ? ' with a duration' : ''} stops a glide', (
        tester,
      ) async {
        final map = _Map();
        await _show(tester, map, _app(map));
        const start = Offset(60, 200);
        final gesture = await tester.startGesture(start);
        for (var i = 1; i <= 8; ++i) {
          await gesture.moveTo(
            start + Offset(30.0 * i, 0),
            timeStamp: Duration(milliseconds: 16 * i),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
        await gesture.up(timeStamp: const Duration(milliseconds: 144));
        await tester.pump(const Duration(milliseconds: 50));

        final bounds = GeoBounds(
          const LatLng(10, 20),
          const LatLng(10.01, 20.02),
        );
        final fit = await _await(
          tester,
          map.camera.fitBounds(
            bounds,
            duration: eased ? const Duration(milliseconds: 200) : null,
          ),
          'the fit',
        );
        expect(fit, CameraTransitionOutcome.completed);
        await _settle(tester);
        final center = map.camera.camera.center!;
        expect(center.latitude, closeTo(10.005, 1e-4));
        expect(center.longitude, closeTo(20.01, 1e-4));
      });
    }
  });
}
