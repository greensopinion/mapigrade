// The web controller in Chrome (design D451 of the add-web-map change).
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/src/map/gestures/map_gesture_adapter.dart';
import 'package:mapigrade/src/map/gestures/mapigrade_gestures.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/map_texture_controller_web.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';

import 'web_test_support.dart';

const _sanFrancisco = LatLng(37.7749, -122.4194);

NativeCamera _camera({double zoom = 12, double pitch = 0}) => NativeCamera(
  fields: 1 | 2 | 8,
  latitude: _sanFrancisco.latitude,
  longitude: _sanFrancisco.longitude,
  zoom: zoom,
  pitch: pitch,
);

const _limits = NativeLimits(
  minZoom: 0,
  maxZoom: 22,
  minPitch: 0,
  maxPitch: 85,
);

/// A style with a background and, with [terrain], terrain of 1000 m
/// everywhere from test/web/fixtures/dem_1000m.png.
String _style({bool terrain = false}) {
  if (!terrain) return backgroundStyle();
  final dem = Uri.base.resolve('/web/fixtures/dem_1000m.png');
  return '{"version":8,"sources":{"dem":{"type":"raster-dem",'
      '"tiles":["$dem"],"tileSize":256,"encoding":"terrarium"}},'
      '"terrain":{"source":"dem","exaggeration":1},'
      '"layers":[{"id":"background","type":"background",'
      '"paint":{"background-color":"#2060a0"}}]}';
}

/// Creates a map, loads [style] and pumps until it has chosen a frame.
Future<(MapTextureController, List<MapEvent>)> _loadedMap(
  WidgetTester tester, {
  NativeCamera? initialCamera,
  String? style,
  Size size = const Size(300, 200),
}) async {
  final map = await createMap(
    tester,
    size: size,
    initialCamera: initialCamera,
    limits: initialCamera == null ? null : _limits,
  );
  final events = recordEvents(map);
  map.loadStyleJson(style ?? backgroundStyle());
  await pumpUntil(
    tester,
    () => events.any((e) => e is StyleLoaded),
    reason: 'style loaded',
  );
  await pumpChosenFrame(tester, map);
  return (map, events);
}

/// Moves the camera of [map], so that it renders a frame: an idle map renders
/// none when its markers change.
void _zoomTo(MapTextureController map, double zoom) =>
    map.cameraCommand(99, 0, NativeCamera(fields: 2, zoom: zoom));

void main() {
  setUpWebTests();

  testWidgets('a runtime starts from the assets', (tester) async {
    final module = (await tester.runAsync(loadWebModule))!;
    final runtime = module.binding.runtimeHandle.create(JSObject());
    runtime.dispose();
  });

  group('controller (task 2.4)', () {
    testWidgets('style load', (tester) async {
      final (map, events) = await _loadedMap(tester);
      expect(events.whereType<StyleLoaded>(), hasLength(1));
      expect(events.whereType<RenderError>(), isEmpty);
      final canvas = (map as WebMapTextureController).canvas;
      expect(canvas.style.pointerEvents, 'none');
      expect(map.copyFree, isTrue);
      map.dispose();
    });

    testWidgets('style failure', (tester) async {
      final map = await createMap(tester);
      final events = recordEvents(map);
      map.loadStyleUrl(
        Uri.base.resolve('/web/fixtures/missing.json').toString(),
      );
      await pumpUntil(tester, () => events.any((e) => e is LoadingFailed));
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(events.whereType<LoadingFailed>(), hasLength(1));
      expect(events.whereType<StyleLoaded>(), isEmpty);
      map.dispose();
    });

    testWidgets('resize', (tester) async {
      final (map, _) = await _loadedMap(tester);
      final canvas = (map as WebMapTextureController).canvas;
      expect(canvas.width, 600);
      map.resize(const Size(400, 250), 2);
      final frame = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.physicalSize == const Size(800, 500),
      );
      expect(frame.scaleFactor, 2);
      expect(canvas.width, 800);
      expect(canvas.height, 500);
      expect(canvas.style.width, '400px');
      expect(canvas.style.height, '250px');
      map.resize(const Size(400, 250), 1.5);
      await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.physicalSize == const Size(600, 375),
      );
      expect(canvas.width, 600);
      map.dispose();
    });

    testWidgets('50 creates and disposes without errors', (tester) async {
      final errors = <Object>[];
      for (var i = 0; i < 50; ++i) {
        final map = await createMap(tester);
        map.events.listen((e) {
          if (e is RenderError || e is LoadingFailed) errors.add(e);
        });
        map.loadStyleJson(backgroundStyle());
        // Every fifth map renders before its dispose; the others are
        // disposed while they attach and load.
        if (i % 5 == 0) await pumpChosenFrame(tester, map);
        map.dispose();
        expect(
          () => map.setCamera(
            const MapCamera(latitude: 0, longitude: 0, zoom: 1),
          ),
          throwsA(isA<MapTextureDisposedException>()),
        );
        expect(map.stats, throwsA(isA<MapTextureDisposedException>()));
      }
      await pumpFor(tester, const Duration(seconds: 1));
      expect(errors, isEmpty);
      final (map, events) = await _loadedMap(tester);
      expect(events.whereType<RenderError>(), isEmpty);
      map.dispose();
    });
  });

  group('frame choice (task 2.5)', () {
    testWidgets('no new rendered frame on web', (tester) async {
      final (map, _) = await _loadedMap(tester);
      final chosen = map.selectedFrame;
      expect(chosen, isNotNull);
      expect(map.selectNewest(), isNull);
      expect(map.selectedFrame, same(chosen));
      expect(map.textureIds, isEmpty);
      map.dispose();
    });

    testWidgets('camera updates faster than the map renders', (tester) async {
      final (map, _) = await _loadedMap(tester);
      for (var i = 1; i <= 3; ++i) {
        expect(
          map.setCamera(MapCamera(latitude: 10, longitude: i * 10, zoom: 3)),
          i,
        );
      }
      final frame = await pumpChosenFrame(tester, map, where: (f) => f.seq > 0);
      expect(frame.seq, 3);
      expect(frame.camera.longitude, closeTo(30, 1e-6));
      map.dispose();
    });

    testWidgets('no display time on web', (tester) async {
      final (map, _) = await _loadedMap(tester);
      final displayed = <FrameCamera>[];
      map.frames.listen(displayed.add);
      map.setCamera(const MapCamera(latitude: 1, longitude: 2, zoom: 4));
      final chosen = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.seq == 1,
      );
      await pumpUntil(tester, () => displayed.isNotEmpty);
      final frame = displayed.last;
      expect(frame.frameId, chosen.frameId);
      expect(frame.displayTime, isNull);
      expect(frame.slot, 0);
      expect(frame.physicalSize, const Size(600, 400));
      expect(map.displayedFrame, same(frame));
      map.dispose();
    });
  });

  group('camera owner (task 2.6)', () {
    testWidgets('a command moves the camera, ends and settles', (tester) async {
      final (map, events) = await _loadedMap(tester, initialCamera: _camera());
      expect(
        () =>
            map.setCamera(const MapCamera(latitude: 0, longitude: 0, zoom: 1)),
        throwsA(isA<MapTextureException>()),
      );
      map.cameraCommand(
        7,
        1,
        const NativeCamera(fields: 2, zoom: 9),
        durationMs: 200,
      );
      await pumpUntil(
        tester,
        () => events.any((e) => e is CameraTransitionEnded),
        reason: 'transition ended',
      );
      final ended = events.whereType<CameraTransitionEnded>().single;
      expect((ended.requestId, ended.outcome), (7, 0));
      await pumpUntil(tester, () => events.any((e) => e is CameraSettled));
      final frame = await pumpChosenFrame(
        tester,
        map,
        where: (f) => (f.camera.zoom - 9).abs() < 1e-6,
      );
      expect(frame.view!.cameraSource, NativeCameraSource.command);
      map.dispose();
    });

    testWidgets('a cancelled transition reports its outcome', (tester) async {
      final (map, events) = await _loadedMap(tester, initialCamera: _camera());
      map.cameraCommand(
        8,
        1,
        const NativeCamera(fields: 2, zoom: 3),
        durationMs: 5000,
      );
      await pumpFor(tester, const Duration(milliseconds: 200));
      map.cancelTransitions();
      await pumpUntil(
        tester,
        () => events.any((e) => e is CameraTransitionEnded),
      );
      final ended = events.whereType<CameraTransitionEnded>().single;
      expect((ended.requestId, ended.outcome), (8, 1));
      map.dispose();
    });

    testWidgets('a fit and the limits move the camera', (tester) async {
      final (map, events) = await _loadedMap(tester, initialCamera: _camera());
      map.fitBounds(
        9,
        0,
        const NativeFit(south: 37.7, west: -122.5, north: 37.8, east: -122.4),
      );
      await pumpUntil(
        tester,
        () => events.any((e) => e is CameraTransitionEnded),
      );
      final fitted = await pumpChosenFrame(
        tester,
        map,
        where: (f) => (f.camera.longitude + 122.45).abs() < 0.01,
      );
      expect(fitted.camera.latitude, closeTo(37.75, 0.01));
      map.setLimits(
        const NativeLimits(minZoom: 0, maxZoom: 4, minPitch: 0, maxPitch: 60),
      );
      final limited = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.camera.zoom <= 4 + 1e-9,
      );
      expect(limited.camera.zoom, closeTo(4, 1e-6));
      map.dispose();
    });
  });

  // Design D482 of the adopt-ffi-0-202612-3 change.
  testWidgets('the bearing and the pitch are free at low zoom', (tester) async {
    final (layer, _) = await _loadedMap(tester);
    layer.setCamera(
      const MapCamera(latitude: 0, longitude: 0, zoom: 3, bearing: 330),
    );
    final rotated = await pumpChosenFrame(
      tester,
      layer,
      where: (f) => f.seq == 1,
    );
    expect(rotated.camera.bearing % 360, closeTo(330, 1e-6));
    layer.dispose();

    final (map, _) = await _loadedMap(
      tester,
      initialCamera: const NativeCamera(
        fields: 1 | 2 | 4 | 8,
        zoom: 2,
        bearing: 90,
        pitch: 50,
      ),
    );
    final tilted = map.selectedFrame!;
    expect(tilted.camera.bearing, closeTo(90, 1e-6));
    expect(tilted.view!.pitch, closeTo(50, 1e-6));
    map.dispose();
  });

  testWidgets('the map has the reduced tile detail', (tester) async {
    final (map, _) = await _loadedMap(tester);
    expect((map as WebMapTextureController).lodZoomToleranceForTesting, 1);
    map.dispose();
  });

  group('terrain drape memory limit', () {
    Future<int?> limitOf(
      WidgetTester tester, {
      required bool given,
      int? limit,
    }) async {
      final map = (await tester.runAsync(
        () => given
            ? MapTextureController.create(
                pixelRatio: 2,
                terrainDrapeMemoryLimitBytes: limit,
              )
            : MapTextureController.create(pixelRatio: 2),
      ))!;
      final result =
          (map as WebMapTextureController).terrainDrapeMemoryLimitForTesting;
      map.dispose();
      return result;
    }

    testWidgets('the map is created with 256 MiB by default', (tester) async {
      expect(await limitOf(tester, given: false), 268435456);
    });

    testWidgets('the map is created with a given limit', (tester) async {
      expect(await limitOf(tester, given: true, limit: 134217728), 134217728);
    });

    testWidgets('null creates the map without a limit', (tester) async {
      expect(await limitOf(tester, given: true), isNull);
    });
  });

  group('markers on the drawn ground (task 2.7)', () {
    final markers = [
      _sanFrancisco,
      const LatLng(37.78, -122.43),
      const LatLng(37.77, -122.40),
    ];
    for (final (name, pitch, terrain) in [
      ('pitch 0', 0.0, false),
      ('pitch 60', 60.0, false),
      ('terrain', 60.0, true),
    ]) {
      testWidgets('$name: positions match the frame\'s projection', (
        tester,
      ) async {
        final (map, _) = await _loadedMap(
          tester,
          initialCamera: _camera(zoom: 12, pitch: pitch),
          style: _style(terrain: terrain),
        );
        final version = map.setMarkers(1, markers);
        _zoomTo(map, 12.1);
        // With terrain, frames before the DEM tile loaded draw no elevation.
        final frame = await pumpChosenFrame(
          tester,
          map,
          where: (f) {
            final p = map.markerPositions(f.frameId, 1, markers.length);
            return p != null && (!terrain || p.points[2] > 500);
          },
        );
        final positions = map.markerPositions(frame.frameId, 1, 3)!;
        expect(positions.version, version);
        expect(map.markerPositions(frame.frameId, 1, 2), isNull);
        expect(frame.view!.pitch, closeTo(pitch, 1e-6));
        final latest = map.projectForTesting(
          markers[1].latitude,
          markers[1].longitude,
        )!;
        for (var i = 0; i < markers.length; ++i) {
          final x = positions.points[3 * i], y = positions.points[3 * i + 1];
          final projected = map.frameProject(frame.frameId, markers[i])!;
          expect(x, closeTo(projected.x, 0.1));
          expect(y, closeTo(projected.y, 0.1));
          expect(positions.points[3 * i + 2], terrain ? closeTo(1000, 1) : 0);
          if (i == 1 && map.readyFrame!.frameId == frame.frameId) {
            expect(x, closeTo(latest.dx, 0.1));
            expect(y, closeTo(latest.dy, 0.1));
          }
          // The coordinate of a tap at the marker's position.
          final tapped = map.frameUnproject(frame.frameId, Offset(x, y))!;
          expect(tapped.latitude, closeTo(markers[i].latitude, 1e-5));
          expect(tapped.longitude, closeTo(markers[i].longitude, 1e-5));
        }
        map.dispose();
      });
    }
  });

  testWidgets('on a globe, the globe hides a marker on its far side', (
    tester,
  ) async {
    const front = LatLng(0, 0), back = LatLng(0, 180);
    final (map, _) = await _loadedMap(
      tester,
      initialCamera: const NativeCamera(
        fields: 1 | 2,
        latitude: 0,
        longitude: 0,
        zoom: 1,
      ),
      style:
          '{"version":8,"projection":{"type":"globe"},"sources":{},'
          '"layers":[{"id":"background","type":"background"}]}',
    );
    map.setMarkers(1, [front, back]);
    _zoomTo(map, 1.05);
    final frame = await pumpChosenFrame(
      tester,
      map,
      where: (f) => map.markerPositions(f.frameId, 1, 2) != null,
    );
    expect(frame.view!.globe, isTrue);
    final points = map.markerPositions(frame.frameId, 1, 2)!.points;
    expect(points[0], closeTo(150, 1));
    expect(points[1], closeTo(100, 1));
    expect(points[3].isNaN && points[4].isNaN, isTrue);
    expect(map.frameProject(frame.frameId, back)!.x.isNaN, isTrue);
    final center = map.frameUnproject(frame.frameId, const Offset(150, 100))!;
    expect(center.latitude, closeTo(0, 1e-3));
    expect(center.longitude, closeTo(0, 1e-3));
    expect(map.frameUnproject(frame.frameId, const Offset(2, 2)), isNull);
    map.dispose();
  });

  group('gestures (task 2.8)', () {
    testWidgets('a mouse drag keeps the coordinate under the pointer', (
      tester,
    ) async {
      final (map, _) = await _loadedMap(tester, initialCamera: _camera());
      final options = nativeGestureOptions(
        const MapigradeGestures(),
        TargetPlatform.android,
        web: true,
      );
      expect(options.halfLifeMs, 0);
      map.createGestureRecognizer(options);
      final before = map.selectedFrame!;
      const start = Offset(150, 100), end = Offset(250, 150);
      final grabbed = map.frameUnproject(before.frameId, start)!;
      var time = 1000.0;
      expect(
        map
            .handleGesture(
              const GestureInput(
                type: GestureInputType.pointerDown,
                pointerId: 1,
                position: start,
                dragAction: gestureDragPan,
              ),
              time,
            )
            .handled,
        isTrue,
      );
      for (var i = 1; i <= 10; ++i) {
        time += 100;
        map.handleGesture(
          GestureInput(
            type: GestureInputType.pointerMove,
            pointerId: 1,
            position: Offset.lerp(start, end, i / 10)!,
          ),
          time,
        );
      }
      // A pause before the release, so that nothing glides.
      time += 300;
      map.handleGesture(
        const GestureInput(
          type: GestureInputType.pointerUp,
          pointerId: 1,
          position: end,
        ),
        time,
      );
      map.tickGesture(time + 16);
      final after = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.view!.cameraSource != NativeCameraSource.command,
      );
      final under = map.frameUnproject(after.frameId, end)!;
      final p = map.frameProject(after.frameId, grabbed)!;
      expect((Offset(p.x, p.y) - end).distance, lessThan(1));
      expect(under.latitude, closeTo(grabbed.latitude, 1e-4));
      map.dispose();
    });

    testWidgets('a twist across north reports one notch', (tester) async {
      final (map, events) = await _loadedMap(
        tester,
        initialCamera: NativeCamera(
          fields: 1 | 2 | 4,
          latitude: _sanFrancisco.latitude,
          longitude: _sanFrancisco.longitude,
          zoom: 6,
          bearing: 20,
        ),
      );
      map.createGestureRecognizer(
        nativeGestureOptions(
          const MapigradeGestures(),
          TargetPlatform.macOS,
          web: true,
        ),
      );
      var time = 1000.0;
      map.handleGesture(
        const GestureInput(
          type: GestureInputType.pointerDown,
          pointerId: 1,
          position: Offset(300, 100),
          dragAction: gestureDragRotate,
        ),
        time,
      );
      for (var i = 1; i <= 20; ++i) {
        time += 16;
        map.handleGesture(
          GestureInput(
            type: GestureInputType.pointerMove,
            pointerId: 1,
            position: Offset(300 - 10.0 * i, 100),
          ),
          time,
        );
        await pumpFor(tester, const Duration(milliseconds: 16));
      }
      map.handleGesture(
        const GestureInput(
          type: GestureInputType.pointerUp,
          pointerId: 1,
          position: Offset(100, 100),
        ),
        time + 16,
      );
      await pumpUntil(
        tester,
        () => events.any((e) => e is CameraNotch),
        reason: 'notch',
      );
      await pumpFor(tester, const Duration(milliseconds: 500));
      final notches = events.whereType<CameraNotch>().toList();
      expect(notches, hasLength(1));
      expect(notches.single.axis, CameraAxis.bearing);
      expect(notches.single.value, closeTo(0, 1e-9));
      expect(events.whereType<RenderError>(), isEmpty);
      map.dispose();
    });

    testWidgets('options change, and a recognizer exists once', (tester) async {
      final (map, events) = await _loadedMap(tester, initialCamera: _camera());
      expect(
        () => map.handleGesture(
          const GestureInput(type: GestureInputType.pointerDown),
          0,
        ),
        throwsA(isA<MapTextureException>()),
      );
      final options = nativeGestureOptions(
        const MapigradeGestures(),
        TargetPlatform.macOS,
        web: true,
      );
      map.createGestureRecognizer(options);
      expect(
        () => map.createGestureRecognizer(options),
        throwsA(isA<MapTextureException>()),
      );
      map.setGestureOptions(
        nativeGestureOptions(
          const MapigradeGestures(
            rotate: false,
            glides: false,
            snapToNorth: false,
          ),
          TargetPlatform.macOS,
          web: true,
        ),
      );
      final result = map.handleGesture(
        const GestureInput(
          type: GestureInputType.delta,
          position: Offset(150, 100),
          zoom: 1,
          discrete: true,
        ),
        10,
      );
      expect(result.handled, isTrue);
      await pumpFor(tester, const Duration(milliseconds: 100));
      expect(events.whereType<RenderError>(), isEmpty);
      map.dispose();
    });
  });

  group('sleep (task 2.10)', () {
    testWidgets('browser tab hidden', (tester) async {
      final (map, events) = await _loadedMap(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await pumpFor(tester, const Duration(milliseconds: 100));
      final rendered = map.stats().renderedFrames;
      var seq = 0;
      final end = DateTime.now().add(const Duration(seconds: 2));
      while (DateTime.now().isBefore(end)) {
        seq = map.setCamera(
          MapCamera(latitude: 0, longitude: seq * 0.1, zoom: 3),
        );
        await pumpFor(tester, const Duration(milliseconds: 16));
      }
      expect(map.stats().renderedFrames, rendered);
      expect(map.stats().sleeps, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final frame = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.seq == seq,
      );
      expect(frame.camera.longitude, closeTo((seq - 1) * 0.1, 1e-6));
      expect(events.whereType<RenderError>(), isEmpty);
      map.dispose();
    });

    testWidgets('map covered by a page on web', (tester) async {
      final (map, events) = await _loadedMap(tester);
      map.setHidden(true);
      await pumpFor(tester, const Duration(milliseconds: 100));
      final rendered = map.stats().renderedFrames;
      final seq = map.setCamera(
        const MapCamera(latitude: 5, longitude: 6, zoom: 7),
      );
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(map.stats().renderedFrames, rendered);
      map.setHidden(false);
      final frame = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.seq == seq,
      );
      expect(frame.camera.zoom, closeTo(7, 1e-6));
      expect(events.whereType<StyleLoaded>(), hasLength(1));
      expect(map.stats().sessionAttachments, 1);
      map.dispose();
    });
  });
}
