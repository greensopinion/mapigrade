// Integration tests for the map-texture spec scenarios.
//
//   cd packages/test_harness && flutter test integration_test -d macos
//   cd packages/test_harness && flutter test integration_test -d <Android device id>
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter_mapigrade/flutter_mapigrade.dart' show MapigradeLayer;
import 'package:mapigrade/src/testing.dart';
import 'package:test_harness/main.dart' as app;
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_test/flutter_test.dart' as ft show testWidgets;

import 'test_counts.dart';
import 'threads.dart';
import 'view_size.dart';
import 'web_skips.dart';

const demoStyleUrl = 'https://demotiles.maplibre.org/style.json';

// A style that loads once. MapLibre can load a style URL twice, from its cache
// and then from the network, and draws the map again after the second load
// (design D4 of the fix-flaky-tests change), so the idle tests don't use one.
// On web it has no PMTiles source, because the web server of `flutter drive`
// answers range requests with the whole file, which MapLibre refuses.
const idleStyleUrl = kIsWeb
    ? 'asset://assets/polyline_style.json'
    : 'asset://assets/style.json';
const unreachableStyleUrl = 'https://invalid.example.invalid/style.json';

String colorStyle(String color) => jsonEncode({
  'version': 8,
  'sources': {},
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': color},
    },
  ],
});

/// A loopback HTTP server for the tiles of [tileStyle]. It answers each tile
/// request with 404 at once, or while [hold] is set, keeps it open until
/// [release].
class _TileServer {
  _TileServer._(this._server) {
    _server.listen((request) {
      if (hold) {
        _held.add(request);
      } else {
        _answer(request);
      }
    });
  }

  static Future<_TileServer> start() async =>
      _TileServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final _held = <HttpRequest>[];
  bool hold = false;

  int get heldRequests => _held.length;

  /// A style with a background and a fill layer of a vector source whose
  /// tiles this server serves.
  String get tileStyle => jsonEncode({
    'version': 8,
    'sources': {
      'tiles': {
        'type': 'vector',
        'tiles': ['http://127.0.0.1:${_server.port}/{z}/{x}/{y}.pbf'],
      },
    },
    'layers': [
      {
        'id': 'background',
        'type': 'background',
        'paint': {'background-color': '#3366cc'},
      },
      {
        'id': 'fill',
        'type': 'fill',
        'source': 'tiles',
        'source-layer': 'area',
        'paint': {'fill-color': '#ff0000'},
      },
    ],
  });

  /// Stops holding requests and answers the held ones.
  void release() {
    hold = false;
    for (final request in _held) {
      _answer(request);
    }
    _held.clear();
  }

  Future<void> close() async {
    release();
    await _server.close(force: true);
  }

  static void _answer(HttpRequest request) {
    request.response.statusCode = HttpStatus.notFound;
    request.response.close().ignore();
  }
}

/// Waits for the first event on [stream] that satisfies [test].
Future<T> waitFor<T>(
  Stream<Object> stream,
  bool Function(T) test, {
  Duration timeout = const Duration(seconds: 20),
}) {
  return stream
      .where((e) => e is T && test(e as T))
      .cast<T>()
      .first
      .timeout(timeout);
}

bool near(double a, double b) => (a - b).abs() < 1e-6;

/// Marks the running test as skipped on Android, with [reason], and returns
/// true there. Tests that return early after it pass on Android.
bool skipOnAndroid(String reason) {
  if (!onAndroid) return false;
  markTestSkipped(reason);
  return true;
}

void main() {
  final binding = initializeBinding();
  // Let the engine produce frames continuously, so Flutter takes map frames
  // from the texture without the test pumping.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  final controllers = <MapTextureController>[];
  // `--dart-define=COPY=true` runs every test with maps that copy each frame
  // instead of the default copy-free maps. The tests below that name a mode
  // run in that mode either way.
  const copyFree = !bool.fromEnvironment('COPY');

  /// Creates a controller and shows it in a 400x300 view, or narrower on a
  /// narrower screen.
  Future<MapTextureController> showMap(
    WidgetTester tester, {
    bool copyFree = copyFree,
  }) async {
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(controller);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox.fromSize(
            size: fitView(const Size(400, 300)),
            child: MapTextureView(controller: controller),
          ),
        ),
      ),
    );
    return controller;
  }

  void disposeControllers() {
    for (final c in controllers) {
      c.dispose();
    }
    controllers.clear();
  }

  tearDown(disposeControllers);

  // On web a map renders in Flutter frame callbacks, which the check after a
  // test body counts as a running animation, so the maps are disposed before
  // that check.
  void testWidgets(String description, WidgetTesterCallback callback) =>
      ft.testWidgets(description, (tester) async {
        try {
          await callback(tester);
        } finally {
          if (kIsWeb) disposeControllers();
        }
      });

  testWidgets('create and dispose', (tester) async {
    final controller = await MapTextureController.create(
      pixelRatio: 2,
      copyFree: copyFree,
    );
    // Four slots with a texture each on macOS and iOS; six slots that share
    // one texture on Android (design D135).
    expect(
      controller.textureIds,
      hasLength(kIsWeb ? 0 : (onAndroid ? 6 : 4)),
    );
    expect(controller.textureIds, everyElement(greaterThanOrEqualTo(0)));
    expect(
      controller.textureIds.toSet(),
      hasLength(onAndroid ? 1 : controller.textureIds.length),
    );
    controller.dispose();
    expect(controller.isDisposed, isTrue);
  });

  testWidgets('style loads from URL and renders', (tester) async {
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    final frame = waitFor<FrameCamera>(controller.frames, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    final displayed = await frame;
    expect(
      displayed.physicalSize.width,
      closeTo(
        fitView(const Size(400, 300)).width * tester.view.devicePixelRatio,
        1,
      ),
    );
  });

  testWidgets('style fails to load from an unreachable URL', (tester) async {
    final controller = await showMap(tester);
    final failed = waitFor<LoadingFailed>(controller.events, (_) => true);
    controller.loadStyleUrl(unreachableStyleUrl);
    final event = await failed;
    expect(event.message, isNotEmpty);
    // The map keeps working after the failure.
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#00ff00'));
    await loaded;
  });

  testWidgets('style fails to load from invalid JSON', (tester) async {
    final controller = await showMap(tester);
    final failed = waitFor<LoadingFailed>(controller.events, (_) => true);
    controller.loadStyleJson('{"version": 8, "layers": [');
    final event = await failed;
    expect(event.message, isNotEmpty);
  });

  testWidgets('style is replaced', (tester) async {
    final controller = await showMap(tester);
    var loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#ff0000'));
    await loaded;
    await waitFor<FrameCamera>(controller.frames, (_) => true);

    loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    // A frame rendered after the second style loaded.
    final frame = await waitFor<FrameCamera>(controller.frames, (_) => true);
    expect(frame.frameId, greaterThan(1));
  });

  testWidgets('camera change shows up in the frame camera', (tester) async {
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#3366cc'));
    await loaded;

    const camera = MapCamera(
      latitude: 48.8566,
      longitude: 2.3522,
      zoom: 11,
      bearing: 30,
    );
    final frame = waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, camera.latitude) &&
          near(f.camera.longitude, camera.longitude) &&
          near(f.camera.zoom, camera.zoom),
    );
    controller.setCamera(camera);
    final displayed = await frame;
    // The frame reports the bearing with the sign it was set with; the
    // layer's transform relies on it (flutter-map-layer design D23).
    expect(displayed.camera.bearing, closeTo(30, 1e-6));
  });

  testWidgets('display time increases from frame to frame', (tester) async {
    if (skipOnAndroid('Android reports no display times (design D58)')) return;
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#3366cc'));
    await loaded;

    final displayed = <FrameCamera>[];
    final sub = controller.frames.listen(displayed.add);
    for (var i = 0; i < 30; i++) {
      controller.setCamera(MapCamera(latitude: 0, longitude: i * 0.1, zoom: 3));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await sub.cancel();

    expect(displayed.length, greaterThan(10));
    if (kIsWeb) {
      expect(displayed.map((f) => f.displayTime), everyElement(isNull));
      expect(controller.textureIds, isEmpty);
      return;
    }
    expect(displayed.first.displayTime, greaterThan(0));
    for (var k = 1; k < displayed.length; k++) {
      expect(
        displayed[k].displayTime,
        greaterThan(displayed[k - 1].displayTime!),
        reason: 'frame ${displayed[k].frameId}',
      );
    }
  });

  testWidgets('rapid camera updates do not build up a backlog', (tester) async {
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;

    final sent = <double>[];
    final displayed = <FrameCamera>[];
    final sub = controller.frames.listen(displayed.add);
    // One camera per 8 ms for 3 seconds, faster than the 120 Hz display.
    final stopwatch = Stopwatch()..start();
    var i = 0;
    while (stopwatch.elapsed < const Duration(seconds: 3)) {
      final longitude = -10 + i * 0.01;
      sent.add(longitude);
      controller.setCamera(
        MapCamera(latitude: 0, longitude: longitude, zoom: 3),
      );
      i++;
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    final last = sent.last;
    final displayedBeforeLast = displayed.length;
    // The deadline only ends a hang; how soon the final camera appears
    // depends on how long a render takes on the device.
    final caughtUp = Stopwatch()..start();
    while (!displayed.any((f) => near(f.camera.longitude, last))) {
      if (caughtUp.elapsed > const Duration(seconds: 20)) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await sub.cancel();
    final lastIndex = displayed.indexWhere(
      (f) => near(f.camera.longitude, last),
    );
    // Frames with an earlier camera displayed after the last update.
    final staleFrames = lastIndex < 0 ? -1 : lastIndex - displayedBeforeLast;
    debugPrint(
      'rapid updates: sent ${sent.length} cameras, '
      'displayed ${displayed.length} frames, caught up in '
      '${caughtUp.elapsedMilliseconds} ms after $staleFrames earlier '
      'frames; ${controller.stats()}',
    );

    expect(
      lastIndex,
      greaterThanOrEqualTo(0),
      reason:
          'the last camera (longitude $last) was never displayed; the '
          'last displayed frame was '
          '${displayed.isEmpty ? 'none' : displayed.last}; '
          '${controller.stats()}',
    );
    // No backlog: when the last update arrives, at most one frame is ready
    // and one is rendering with an earlier camera, and the next render
    // takes the last camera.
    expect(staleFrames, lessThanOrEqualTo(2));
    final stats = controller.stats();
    if (onAndroid) {
      // Renders are paced to one per display refresh interval (designs D53
      // and D134), so camera updates that arrive between renders are
      // coalesced.
      final refreshRate = tester.view.display.refreshRate;
      final seconds =
          (stopwatch.elapsedMilliseconds + caughtUp.elapsedMilliseconds) / 1000;
      expect(
        stats.renderedFrames,
        lessThanOrEqualTo((seconds * refreshRate).ceil() + 1),
      );
      expect(stats.intervalWaits, greaterThan(0));
    } else {
      // The map renders at most one frame ahead of what Dart chooses, so
      // camera updates that arrive between frames are coalesced. Renders that
      // start before Dart chose the latest frame (while frames take longer
      // than a refresh interval, design D19) can replace an undisplayed
      // frame.
      expect(
        stats.renderedFrames,
        lessThanOrEqualTo(stats.presentedFrames + stats.renderAheadFrames + 1),
      );
      expect(stats.intervalWaits, 0);
    }
    // From the first frame that shows a sent camera on, displayed cameras
    // never go backwards: no stale camera is shown after a newer one. Camera
    // updates coalesce, so the first sent camera may never be displayed.
    final first = displayed.indexWhere(
      (f) => sent.any((longitude) => near(f.camera.longitude, longitude)),
    );
    expect(first, greaterThanOrEqualTo(0));
    for (var k = first + 1; k < displayed.length; k++) {
      expect(
        displayed[k].camera.longitude,
        greaterThanOrEqualTo(displayed[k - 1].camera.longitude - 1e-9),
      );
    }
  });

  // Requirement "Events don't wait for Dart": seven background isolates and
  // the UI isolate fill the 8 active-mutator slots that Dart 3.13 allows an
  // isolate group, so a thread that starts an isolate waits for a slot. With
  // eight, the UI isolate itself waits until they end.
  testWidgets('frame choice while background isolates run Dart code', (
    tester,
  ) async {
    if (skipOnWeb('web runs no background isolates')) return;
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#3366cc'));
    await loaded;

    const busyFor = Duration(seconds: 20);
    final busy = [
      for (var i = 0; i < 7; i++)
        Isolate.run(() {
          final stopwatch = Stopwatch()..start();
          var kept = <List<int>>[];
          while (stopwatch.elapsed < busyFor) {
            kept = List.generate(1000, (i) => [i]);
          }
          return kept.length;
        }),
    ];

    var flutterFrames = 0;
    void countFrames(List<FrameTiming> timings) =>
        flutterFrames += timings.length;
    SchedulerBinding.instance.addTimingsCallback(countFrames);
    var reported = 0;
    final sub = controller.frames.listen((_) => reported++);
    var longest = Duration.zero;
    var calls = 0;
    final stopwatch = Stopwatch()..start();
    var i = 0;
    while (stopwatch.elapsed < busyFor) {
      controller.setCamera(
        MapCamera(latitude: 0, longitude: -10 + i++ * 0.01, zoom: 3),
      );
      final call = Stopwatch()..start();
      controller.selectNewest();
      calls++;
      if (call.elapsed > longest) longest = call.elapsed;
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    SchedulerBinding.instance.removeTimingsCallback(countFrames);
    await sub.cancel();
    await Future.wait(busy);
    debugPrint(
      'background isolates: longest selectNewest '
      '${longest.inMicroseconds} us over $calls calls, $reported frames '
      'reported in $flutterFrames Flutter frames; ${controller.stats()}',
    );

    // Only on Android did the choice send an event. There, a choice that
    // waited for an event took at least Dart's 120 ms mutator preemption
    // timeout. Elsewhere the time depends only on CPU contention.
    if (Platform.isAndroid) {
      expect(longest, lessThan(const Duration(milliseconds: 100)));
    }
    expect(reported, greaterThanOrEqualTo(flutterFrames ~/ 2));
  });

  testWidgets('calls after dispose report an error', (tester) async {
    final controller = await MapTextureController.create(
      pixelRatio: 2,
      copyFree: copyFree,
    );
    controller.dispose();
    expect(
      () => controller.setCamera(
        const MapCamera(latitude: 0, longitude: 0, zoom: 1),
      ),
      throwsA(isA<MapTextureDisposedException>()),
    );
    expect(
      () => controller.loadStyleUrl(demoStyleUrl),
      throwsA(isA<MapTextureDisposedException>()),
    );
    expect(
      () => controller.stats(),
      throwsA(isA<MapTextureDisposedException>()),
    );
    // A second dispose is a no-op.
    controller.dispose();
  });

  testWidgets('50 create/dispose cycles keep the thread count stable', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    Future<void> cycle() async {
      final controller = await MapTextureController.create(
        pixelRatio: 2,
        copyFree: copyFree,
      );
      final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
      controller.resize(const Size(400, 300), 2);
      controller.loadStyleJson(colorStyle('#123456'));
      await loaded;
      controller.dispose();
    }

    // The first cycle starts process-wide threads that stay, such as
    // MapLibre's shared worker threads.
    await cycle();
    expect(waitForReleasesForTesting(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final before = ThreadCensus();
    final footprintBefore = memoryFootprintForTesting();
    for (var i = 0; i < 50; i++) {
      await cycle();
    }
    expect(waitForReleasesForTesting(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final after = ThreadCensus();
    String mib(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(0);
    debugPrint(
      'thread count: before ${before.count}, after 50 cycles ${after.count}, '
      'without pools ${before.counted} -> ${after.counted} '
      '(${after.changesSince(before)}); '
      'memory footprint ${mib(footprintBefore)} MiB before, '
      '${mib(memoryFootprintForTesting())} MiB after',
    );
    // A thread leaked by each cycle adds 50 threads. Two other threads are
    // allowed.
    if (after.counted > before.counted + 2) {
      // Time for `sample <pid>` on the host to record every thread's stack.
      debugPrint('THREAD_COUNT_EXCEEDED pid=$pid');
      for (var second = 5; second <= 15; second += 5) {
        await Future<void>.delayed(const Duration(seconds: 5));
        debugPrint('thread count $second s later: ${processThreadCount()}');
      }
    }
    expect(after.counted, lessThanOrEqualTo(before.counted + 2));
  });

  testWidgets('dispose while rendering', (tester) async {
    for (var round = 0; round < 5; round++) {
      final controller = await showMap(tester);
      controllers.remove(controller);
      final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
      controller.loadStyleUrl(demoStyleUrl);
      await loaded;
      // Keep the map rendering, then dispose while frames are in progress.
      for (var i = 0; i < 20; i++) {
        controller.setCamera(
          MapCamera(latitude: 0, longitude: i.toDouble(), zoom: 2),
        );
        await Future<void>.delayed(const Duration(milliseconds: 4));
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    }
  });

  // Design D579 of the post-events-without-isolate-entry change.
  testWidgets('no event after dispose, and the event port closes', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    final ports = openEventPortsForTesting();
    final controller = await showMap(tester);
    controllers.remove(controller);
    expect(openEventPortsForTesting(), ports + 1);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#3366cc'));
    await loaded;
    var disposed = false;
    final late = <Object>[];
    void record(Object value) {
      if (disposed) late.add(value);
    }

    final subs = [
      controller.events.listen(record),
      controller.frames.listen(record),
      controller.readyFrames.listen(record),
    ];
    for (var i = 0; i < 20; i++) {
      controller.setCamera(
        MapCamera(latitude: 0, longitude: i.toDouble(), zoom: 2),
      );
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    controller.dispose();
    disposed = true;
    final stopwatch = Stopwatch()..start();
    while (openEventPortsForTesting() > ports &&
        stopwatch.elapsed < const Duration(seconds: 1)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    for (final sub in subs) {
      await sub.cancel();
    }
    expect(late, isEmpty);
    expect(openEventPortsForTesting(), ports);
  });

  testWidgets('idle map renders no frames for 10 seconds', (tester) async {
    final controller = await showMap(tester);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(idleStyleUrl);
    await idle;
    final before = controller.stats();
    final seen = <String>[];
    final watch = controller.events.listen(
      (e) => seen.add(e.runtimeType.toString()),
    );
    await Future<void>.delayed(const Duration(seconds: 10));
    await watch.cancel();
    final after = controller.stats();
    debugPrint(
      'idle: rendered ${before.renderedFrames} -> '
      '${after.renderedFrames} over 10 s; events $seen',
    );
    // The map can render one more frame after it reports idle.
    expect(after.renderedFrames - before.renderedFrames, lessThanOrEqualTo(1));
  });

  testWidgets('copy-free map renders frames without copies', (tester) async {
    final controller = await showMap(tester, copyFree: true);
    expect(controller.copyFree, isTrue);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#00ff00'));
    await loaded;
    await waitFor<FrameCamera>(controller.frames, (_) => true);
    final stats = controller.stats();
    expect(stats.renderedFrames, greaterThan(0));
    expect(stats.copyCount, 0);
  });

  // Selecting a display buffer as the target before each render made the map
  // render without end before maplibre-native-ffi#807 (design D20).
  testWidgets('idle copy-free map renders no frames for 10 seconds', (
    tester,
  ) async {
    final controller = await showMap(tester, copyFree: true);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(idleStyleUrl);
    await idle;
    final before = controller.stats();
    final seen = <String>[];
    final watch = controller.events.listen(
      (e) => seen.add(e.runtimeType.toString()),
    );
    await Future<void>.delayed(const Duration(seconds: 10));
    await watch.cancel();
    final after = controller.stats();
    debugPrint(
      'idle copy-free: rendered ${before.renderedFrames} -> '
      '${after.renderedFrames} over 10 s; events $seen',
    );
    // The map can render one more frame after it reports idle.
    expect(after.renderedFrames - before.renderedFrames, lessThanOrEqualTo(1));
  });

  testWidgets('map with the copy renders frames with copies', (tester) async {
    final controller = await showMap(tester, copyFree: false);
    expect(controller.copyFree, isFalse);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#00ff00'));
    await loaded;
    await waitFor<FrameCamera>(controller.frames, (_) => true);
    var stats = controller.stats();
    expect(stats.renderedFrames, greaterThan(0));
    if (kIsWeb || onAndroid) {
      // Every map renders directly into Flutter's buffers on Android, and
      // into its canvas element on web.
      expect(stats.copyCount, 0);
    } else {
      // The map thread counts a frame as rendered before it copies it, so
      // the copy count can be one behind for a moment.
      final deadline = DateTime.now().add(const Duration(seconds: 1));
      while (stats.copyCount < stats.renderedFrames &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        stats = controller.stats();
      }
      expect(stats.copyCount, greaterThanOrEqualTo(stats.renderedFrames));
    }
  });

  testWidgets('idle map with the copy renders no frames for 10 seconds', (
    tester,
  ) async {
    final controller = await showMap(tester, copyFree: false);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(idleStyleUrl);
    await idle;
    final before = controller.stats();
    final seen = <String>[];
    final watch = controller.events.listen(
      (e) => seen.add(e.runtimeType.toString()),
    );
    await Future<void>.delayed(const Duration(seconds: 10));
    await watch.cancel();
    final after = controller.stats();
    debugPrint(
      'idle with copy: rendered ${before.renderedFrames} -> '
      '${after.renderedFrames} over 10 s; events $seen',
    );
    // The map can render one more frame after it reports idle.
    expect(after.renderedFrames - before.renderedFrames, lessThanOrEqualTo(1));
  });

  // The lifecycle tests use the test hooks, which call the same native
  // functions as the iOS background, foreground and memory warning handlers
  // (design D15).
  testWidgets('no rendering while paused; resume shows the latest camera', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    addTearDown(() => setRenderingPausedForTesting(false));
    final controller = await showMap(tester);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await idle;
    final errors = <RenderError>[];
    final sub = controller.events
        .where((e) => e is RenderError)
        .cast<RenderError>()
        .listen(errors.add);

    setRenderingPausedForTesting(true);
    final paused = controller.stats();
    // Camera changes on every Flutter frame for 2 seconds while paused.
    final stopwatch = Stopwatch()..start();
    var i = 0;
    while (stopwatch.elapsed < const Duration(seconds: 2)) {
      controller.setCamera(
        MapCamera(latitude: 0, longitude: -20 + i * 0.05, zoom: 3),
      );
      i++;
      await Future<void>.delayed(const Duration(milliseconds: 8));
    }
    const last = MapCamera(latitude: 10, longitude: 20, zoom: 4);
    controller.setCamera(last);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final whilePaused = controller.stats();

    final frame = waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, last.latitude) &&
          near(f.camera.longitude, last.longitude) &&
          near(f.camera.zoom, last.zoom),
    );
    setRenderingPausedForTesting(false);
    await frame;
    await sub.cancel();
    debugPrint(
      'paused: sent $i cameras; rendered '
      '${paused.renderedFrames} -> ${whilePaused.renderedFrames} while '
      'paused; ${controller.stats()}',
    );

    expect(whilePaused.renderedFrames, paused.renderedFrames);
    expect(whilePaused.renderUpdateCount, paused.renderUpdateCount);
    expect(whilePaused.pausedRenders, greaterThan(paused.pausedRenders));
    expect(errors, isEmpty);
  });

  testWidgets('a map created while paused renders after resume', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    addTearDown(() => setRenderingPausedForTesting(false));
    setRenderingPausedForTesting(true);
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#3366cc'));
    await loaded;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(controller.stats().renderedFrames, 0);

    final frame = waitFor<FrameCamera>(controller.frames, (_) => true);
    setRenderingPausedForTesting(false);
    await frame;
  });

  testWidgets('dispose while paused', (tester) async {
    if (skipOnWeb(nativeHooks)) return;
    addTearDown(() => setRenderingPausedForTesting(false));
    final controller = await showMap(tester);
    controllers.remove(controller);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await idle;
    final events = <Object>[];
    final sub = controller.events.listen(events.add);
    final frames = controller.frames.listen(events.add);

    setRenderingPausedForTesting(true);
    controller.setCamera(const MapCamera(latitude: 0, longitude: 5, zoom: 2));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    events.clear();
    setRenderingPausedForTesting(false);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await sub.cancel();
    await frames.cancel();
    expect(controller.isDisposed, isTrue);
    expect(events, isEmpty);
  });

  testWidgets('memory reduction keeps the map rendering', (tester) async {
    if (skipOnWeb(nativeHooks)) return;
    final controller = await showMap(tester);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await idle;
    final errors = <RenderError>[];
    final sub = controller.events
        .where((e) => e is RenderError)
        .cast<RenderError>()
        .listen(errors.add);

    final before = controller.stats();
    reduceMemoryUseForTesting();
    const camera = MapCamera(latitude: 30, longitude: -40, zoom: 3);
    final frame = waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, camera.latitude) &&
          near(f.camera.longitude, camera.longitude),
    );
    controller.setCamera(camera);
    await frame;
    await sub.cancel();
    expect(controller.stats().memoryReductions, before.memoryReductions + 1);
    expect(errors, isEmpty);
  });

  // Memory reduction is driver work, so while rendering is paused it waits
  // and runs when rendering resumes (design D185 of the
  // adopt-ffi-core-executor change).
  testWidgets('memory reduction while paused runs after resume', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    addTearDown(() => setRenderingPausedForTesting(false));
    final controller = await showMap(tester);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await idle;
    final errors = <RenderError>[];
    final sub = controller.events
        .where((e) => e is RenderError)
        .cast<RenderError>()
        .listen(errors.add);

    setRenderingPausedForTesting(true);
    final paused = controller.stats();
    reduceMemoryUseForTesting();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final whilePaused = controller.stats();

    const camera = MapCamera(latitude: -20, longitude: 50, zoom: 3);
    final frame = waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, camera.latitude) &&
          near(f.camera.longitude, camera.longitude),
    );
    setRenderingPausedForTesting(false);
    controller.setCamera(camera);
    await frame;
    await sub.cancel();

    expect(whilePaused.renderedFrames, paused.renderedFrames);
    expect(whilePaused.memoryReductions, paused.memoryReductions);
    expect(controller.stats().memoryReductions, paused.memoryReductions + 1);
    expect(errors, isEmpty);
  });

  // Spec map-texture, "Maps sleep while the application is hidden". The test
  // hook puts the maps to sleep and wakes them as the platform does when the
  // application is hidden and shown.
  group('sleep', () {
    tearDown(() => setAsleepForTesting(false));

    Future<MapTextureController> showLoadedMap(WidgetTester tester) async {
      final controller = await showMap(tester);
      final idle = waitFor<MapIdle>(controller.events, (_) => true);
      controller.loadStyleUrl(demoStyleUrl);
      await idle;
      return controller;
    }

    Future<FrameCamera> displayedWith(
      MapTextureController controller,
      MapCamera camera,
    ) => waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, camera.latitude) &&
          near(f.camera.longitude, camera.longitude) &&
          near(f.camera.zoom, camera.zoom),
    );

    testWidgets('no rendering while asleep; the wake shows the latest '
        'camera', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showLoadedMap(tester);
      final events = <MapEvent>[];
      final sub = controller.events.listen(events.add);

      final before = controller.stats();
      setAsleepForTesting(true);
      final asleep = controller.stats();
      final stopwatch = Stopwatch()..start();
      var i = 0;
      while (stopwatch.elapsed < const Duration(seconds: 2)) {
        controller.setCamera(
          MapCamera(latitude: 0, longitude: -20 + i * 0.05, zoom: 3),
        );
        i++;
        await Future<void>.delayed(const Duration(milliseconds: 8));
      }
      const last = MapCamera(latitude: 10, longitude: 20, zoom: 4);
      controller.setCamera(last);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final whileAsleep = controller.stats();

      final frame = displayedWith(controller, last);
      setAsleepForTesting(false);
      await frame;
      await sub.cancel();
      final woken = controller.stats();
      debugPrint('asleep: sent $i cameras; $woken');

      expect(whileAsleep.renderedFrames, asleep.renderedFrames);
      expect(whileAsleep.sleeps, before.sleeps + 1);
      expect(woken.sessionAttachments, asleep.sessionAttachments + 1);
      expect(events.whereType<RenderError>(), isEmpty);
      expect(
        events.whereType<StyleLoaded>(),
        isEmpty,
        reason: 'the style must not load again',
      );
    });

    for (final how in [
      HideForTesting.minimizeWindows,
      HideForTesting.hideApplication,
    ]) {
      testWidgets('macOS: ${how.name} puts the maps to sleep until restored', (
        tester,
      ) async {
        if (!onMacOS) {
          markTestSkipped('only macOS observes windows and app hiding');
          return;
        }
        addTearDown(() => hideForTesting(HideForTesting.none));
        final controller = await showLoadedMap(tester);
        final before = controller.stats();
        hideForTesting(how);
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (controller.stats().sleeps == before.sleeps) {
          if (DateTime.now().isAfter(deadline)) fail('the map did not sleep');
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        final asleep = controller.stats();
        const camera = MapCamera(latitude: 15, longitude: -40, zoom: 3);
        controller.setCamera(camera);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(controller.stats().renderedFrames, asleep.renderedFrames);

        final frame = displayedWith(controller, camera);
        hideForTesting(HideForTesting.none);
        await frame;
        expect(
          controller.stats().sessionAttachments,
          asleep.sessionAttachments + 1,
        );
      });
    }

    // Design D292: on iOS, 2 s after the sleep, the map flushes Flutter's
    // texture cache. On macOS nothing flushes it, so the test only reports.
    testWidgets('on iOS no display buffer is alive 3 s after a sleep', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      if (skipOnAndroid('the plugin owns no display buffers on Android')) {
        return;
      }
      final controller = await showLoadedMap(tester);
      await tester.pump();
      resetReleasedBuffersForTesting();
      setAsleepForTesting(true);
      await Future<void>.delayed(const Duration(seconds: 3));
      final r = releasedBuffersForTesting();
      debugPrint('sleep released ${r.released} buffers, ${r.alive} alive');
      expect(r.released, greaterThanOrEqualTo(controller.textureIds.length));
      if (onIOS) expect(r.alive, 0);
    });

    // On iOS a registration gets a new id; macOS derives the id from the
    // texture object, and the map registers new objects at the wake.
    testWidgets('the displayed frame after a wake comes from the textures '
        'registered at the wake', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showLoadedMap(tester);
      final before = List.of(controller.textureIds);
      setAsleepForTesting(true);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      const camera = MapCamera(latitude: -10, longitude: 30, zoom: 3);
      controller.setCamera(camera);
      final frame = displayedWith(controller, camera);
      setAsleepForTesting(false);
      final after = List.of(controller.textureIds);
      await frame;
      expect(after, hasLength(before.length));
      if (onIOS || onMacOS) {
        expect(after.toSet().intersection(before.toSet()), isEmpty);
      }
    });

    testWidgets('a map created while asleep renders after the wake', (
      tester,
    ) async {
      if (skipOnWeb(nativeHooks)) return;
      setAsleepForTesting(true);
      final controller = await showMap(tester);
      final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
      controller.loadStyleJson(colorStyle('#3366cc'));
      await loaded;
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(controller.stats().renderedFrames, 0);
      expect(controller.stats().sessionAttachments, 0);

      final frame = waitFor<FrameCamera>(controller.frames, (_) => true);
      setAsleepForTesting(false);
      await frame;
    });

    testWidgets('dispose while asleep', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showLoadedMap(tester);
      controllers.remove(controller);
      final events = <Object>[];
      final sub = controller.events.listen(events.add);
      final frames = controller.frames.listen(events.add);

      setAsleepForTesting(true);
      controller.setCamera(const MapCamera(latitude: 0, longitude: 5, zoom: 2));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      events.clear();
      setAsleepForTesting(false);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await sub.cancel();
      await frames.cancel();
      expect(controller.isDisposed, isTrue);
      expect(events, isEmpty);
    });

    testWidgets('a memory warning while asleep releases nothing, and the map '
        'renders after the wake', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showLoadedMap(tester);
      final errors = <RenderError>[];
      final sub = controller.events
          .where((e) => e is RenderError)
          .cast<RenderError>()
          .listen(errors.add);

      setAsleepForTesting(true);
      final asleep = controller.stats();
      reduceMemoryUseForTesting();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      const camera = MapCamera(latitude: -20, longitude: 50, zoom: 3);
      final frame = displayedWith(controller, camera);
      setAsleepForTesting(false);
      controller.setCamera(camera);
      await frame;
      await sub.cancel();
      expect(controller.stats().memoryReductions, asleep.memoryReductions);
      expect(errors, isEmpty);
    });

    // Design D296: the time from the wake until the first frame displayed
    // after it, with the demo style's tiles in the cache.
    testWidgets('time from a wake to the first displayed frame', (
      tester,
    ) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showLoadedMap(tester);
      final toFrame = <int>[];
      final toIdle = <int>[];
      for (var run = 0; run < 5; run++) {
        setAsleepForTesting(true);
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final frame = waitFor<FrameCamera>(controller.frames, (_) => true);
        final idle = waitFor<MapIdle>(
          controller.events,
          (_) => true,
          timeout: const Duration(seconds: 5),
        ).then((_) => true, onError: (Object _) => false);
        final stopwatch = Stopwatch()..start();
        setAsleepForTesting(false);
        await frame;
        toFrame.add(stopwatch.elapsedMilliseconds);
        toIdle.add(await idle ? stopwatch.elapsedMilliseconds : -1);
      }
      debugPrint('WAKE_TO_FIRST_FRAME_MS $toFrame WAKE_TO_IDLE_MS $toIdle');
    });

    // Spec map-texture, "Complete frames after a wake", scenario "Source that
    // doesn't finish loading": the tiles of the camera set while the map
    // sleeps never arrive.
    testWidgets('a tile that does not finish loading delays the first frame '
        'after a wake by the timeout', (tester) async {
      if (skipOnWeb(appServer)) return;
      final server = await _TileServer.start();
      addTearDown(server.close);
      final controller = await showMap(tester);
      final idle = waitFor<MapIdle>(controller.events, (_) => true);
      controller.loadStyleJson(server.tileStyle);
      await idle;

      setAsleepForTesting(true);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      server.hold = true;
      const camera = MapCamera(latitude: 40, longitude: 100, zoom: 6);
      controller.setCamera(camera);
      final frame = displayedWith(controller, camera);
      final stopwatch = Stopwatch()..start();
      setAsleepForTesting(false);
      await frame;
      final elapsed = stopwatch.elapsedMilliseconds;
      debugPrint(
        'WAKE_TIMEOUT_FIRST_FRAME_MS $elapsed; ${controller.stats()}',
      );
      expect(server.heldRequests, greaterThan(0));
      expect(elapsed, greaterThanOrEqualTo(1900));
      expect(elapsed, lessThan(6000));
      expect(controller.stats().wakeTimeouts, 1);
    });
  });

  // Spec map-texture, "Texture release while Flutter reads a texture" (design
  // D530 of the fix-macos-texture-unregister-crash change). A FrameCamera event
  // of a displayed frame arrives while Flutter's raster thread still reads the
  // frame's texture, which takes the delay that each test sets.
  group('texture release during a read', () {
    tearDown(() {
      if (!kIsWeb) setTextureReadDelayForTesting(Duration.zero);
      setAsleepForTesting(false);
    });

    /// Whether the running test doesn't apply to the platform. The tests on
    /// macOS only count registrations, which the hook doesn't do on iOS.
    bool skipRead({bool macOSOnly = false}) {
      if (skipOnWeb(nativeHooks)) return true;
      if (onMacOS || (onIOS && !macOSOnly)) return false;
      markTestSkipped(
        macOSOnly
            ? 'only macOS defers the release of registrations'
            : 'Flutter reads no pixel buffers on Android',
      );
      return true;
    }

    /// The displayed frame with the camera of [longitude].
    Future<FrameCamera> displayedAt(
      MapTextureController controller,
      double longitude,
    ) => waitFor<FrameCamera>(
      controller.frames,
      (f) => near(f.camera.longitude, longitude),
    );

    void moveTo(MapTextureController controller, double longitude) => controller
        .setCamera(MapCamera(latitude: 0, longitude: longitude, zoom: 3));

    Future<MapTextureController> showColorMap(WidgetTester tester) async {
      final controller = await showMap(tester);
      final frame = waitFor<FrameCamera>(controller.frames, (_) => true);
      controller.loadStyleJson(colorStyle('#3366cc'));
      await frame;
      return controller;
    }

    Future<void> untilRegistrations(int count) async {
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (textureRegistrationsForTesting() != count &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(textureRegistrationsForTesting(), count);
    }

    /// Waits until the maps of earlier tests have no registrations.
    Future<void> untilNoMaps() async {
      expect(waitForReleasesForTesting(), isTrue);
      await untilRegistrations(0);
    }

    testWidgets('100 sleeps while Flutter reads the displayed frame', (
      tester,
    ) async {
      if (skipRead()) return;
      final controller = await showColorMap(tester);
      setTextureReadDelayForTesting(const Duration(milliseconds: 3));
      for (var run = 1; run <= 100; run++) {
        setAsleepForTesting(true);
        moveTo(controller, run * 0.5);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final frame = displayedAt(controller, run * 0.5);
        setAsleepForTesting(false);
        await frame;
      }
      expect(controller.stats().sleeps, 100);
    });

    testWidgets('50 disposes while Flutter reads the displayed frame', (
      tester,
    ) async {
      if (skipRead()) return;
      setTextureReadDelayForTesting(const Duration(milliseconds: 3));
      for (var run = 0; run < 50; run++) {
        final controller = await showColorMap(tester);
        controllers.remove(controller);
        controller.dispose();
      }
      expect(waitForReleasesForTesting(), isTrue);
    });

    testWidgets('the kept frame released while Flutter reads it', (
      tester,
    ) async {
      if (skipRead(macOSOnly: true)) return;
      await untilNoMaps();
      final controller = await showColorMap(tester);
      setTextureReadDelayForTesting(const Duration(milliseconds: 3));
      for (var run = 1; run <= 50; run++) {
        final frame = displayedAt(controller, run * 0.5);
        moveTo(controller, run * 0.5);
        await frame;
        controller.setHidden(true);
        setAsleepForTesting(true);
        await untilRegistrations(0);
        setAsleepForTesting(false);
        controller.setHidden(false);
      }
    });

    testWidgets('a wake before the textures of the sleep are unregistered', (
      tester,
    ) async {
      if (skipRead(macOSOnly: true)) return;
      await untilNoMaps();
      final controller = await showColorMap(tester);
      final registrations = textureRegistrationsForTesting();
      setTextureReadDelayForTesting(const Duration(milliseconds: 3));
      var longitude = 0.0;
      Future<int> displayNext() async {
        longitude += 0.1;
        final frame = displayedAt(controller, longitude);
        moveTo(controller, longitude);
        return (await frame).slot;
      }

      await displayNext();
      for (var run = 0; run < 50; run++) {
        final ids = List.of(controller.textureIds);
        setAsleepForTesting(true);
        setAsleepForTesting(false);
        expect(
          controller.textureIds.toSet().intersection(ids.toSet()),
          isEmpty,
        );
        expect(textureRegistrationsForTesting(), greaterThan(registrations));
        await untilRegistrations(registrations);
        // A slot without a registration displays no frame, and consecutive
        // frames are in different slots.
        final slots = {for (var i = 0; i < 4; i++) await displayNext()};
        expect(slots.length, greaterThan(1));
      }
    });

    testWidgets('registrations do not accumulate over 100 sleeps', (
      tester,
    ) async {
      if (skipRead(macOSOnly: true)) return;
      await untilNoMaps();
      final controller = await showColorMap(tester);
      final registrations = textureRegistrationsForTesting();
      expect(registrations, controller.textureIds.length);
      for (var run = 1; run <= 100; run++) {
        setAsleepForTesting(true);
        moveTo(controller, run * 0.5);
        final frame = displayedAt(controller, run * 0.5);
        setAsleepForTesting(false);
        await frame;
      }
      await untilRegistrations(registrations);

      controllers.remove(controller);
      controller.dispose();
      await untilRegistrations(0);
    });
  });

  // Spec map-texture, "Maps hidden in a shown application sleep" (design D297
  // to D300 of the light-sleep-when-covered change). A page pushed over the
  // view hides the map.
  group('hidden in the application', () {
    tearDown(() => setAsleepForTesting(false));
    final navigator = GlobalKey<NavigatorState>();

    Widget view(MapTextureController controller, Size size) => Center(
      child: SizedBox.fromSize(
        size: fitView(size),
        child: MapTextureView(controller: controller),
      ),
    );

    Widget routed(Widget page) => Directionality(
      textDirection: TextDirection.ltr,
      child: Navigator(
        key: navigator,
        onGenerateRoute: (_) =>
            PageRouteBuilder<void>(pageBuilder: (_, _, _) => page),
      ),
    );

    Future<MapTextureController> create(WidgetTester tester) async {
      final controller = await MapTextureController.create(
        pixelRatio: tester.view.devicePixelRatio,
        copyFree: copyFree,
      );
      controllers.add(controller);
      return controller;
    }

    Future<void> loaded(MapTextureController controller) async {
      final idle = waitFor<MapIdle>(controller.events, (_) => true);
      controller.loadStyleUrl(demoStyleUrl);
      await idle;
    }

    Future<MapTextureController> showRouted(WidgetTester tester) async {
      final controller = await create(tester);
      await tester.pumpWidget(routed(view(controller, const Size(400, 300))));
      await loaded(controller);
      await tester.pump();
      return controller;
    }

    Future<void> until(
      WidgetTester tester,
      bool Function() condition,
      String what,
    ) async {
      final deadline = DateTime.now().add(const Duration(seconds: 10));
      while (!condition()) {
        if (DateTime.now().isAfter(deadline)) fail('timed out waiting for $what');
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    Future<void> cover(WidgetTester tester, MapTextureController c) async {
      final sleeps = c.stats().sleeps;
      navigator.currentState!.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const ColoredBox(color: Color(0xff000000)),
        ),
      );
      await until(tester, () => c.stats().sleeps > sleeps, 'the sleep');
    }

    Future<FrameCamera> displayedWith(
      MapTextureController controller,
      MapCamera camera,
    ) => waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, camera.latitude) &&
          near(f.camera.longitude, camera.longitude) &&
          near(f.camera.zoom, camera.zoom),
    );

    // Spec map-texture, "Complete frames after a wake", scenario "Kept frame
    // until the first complete frame": the tiles of the camera set while the
    // map is covered are held until the test releases them.
    testWidgets('after the pop, the kept frame stays displayed until the '
        'first complete frame', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      setWakeFullFrameTimeoutForTesting(const Duration(seconds: 30));
      addTearDown(() => setWakeFullFrameTimeoutForTesting(null));
      final server = await _TileServer.start();
      addTearDown(server.close);
      final controller = await create(tester);
      await tester.pumpWidget(routed(view(controller, const Size(400, 300))));
      final idle = waitFor<MapIdle>(controller.events, (_) => true);
      controller.loadStyleJson(server.tileStyle);
      await idle;
      await tester.pump();

      await cover(tester, controller);
      server.hold = true;
      const last = MapCamera(latitude: 40, longitude: 100, zoom: 6);
      controller.setCamera(last);
      final displayed = <FrameCamera>[];
      final sub = controller.frames.listen(displayed.add);
      // Read here, not at the idle event: a frame that finished rendering
      // before the idle event can still be selected while the page covers the
      // map.
      final shown = controller.selectedFrame!;
      navigator.currentState!.pop();
      await until(
        tester,
        () => controller.stats().wakePartialFramesHeld > 0,
        'a partial frame after the wake',
      );
      final pumpUntil = DateTime.now().add(const Duration(milliseconds: 500));
      while (DateTime.now().isBefore(pumpUntil)) {
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(server.heldRequests, greaterThan(0));
      expect(displayed, isEmpty);
      expect(controller.selectedFrame?.frameId, shown.frameId);

      final frame = displayedWith(controller, last);
      server.release();
      await frame;
      await sub.cancel();
      expect(controller.stats().wakeTimeouts, 0);
    });

    testWidgets('a page over the map: no rendering, the display buffers are '
        'released except the displayed one, and the pop shows the latest '
        'camera with the displayed texture kept', (tester) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showRouted(tester);
      final events = <MapEvent>[];
      final sub = controller.events.listen(events.add);
      final idsBefore = List.of(controller.textureIds);
      final before = controller.stats();
      resetReleasedBuffersForTesting();

      await cover(tester, controller);
      final asleep = controller.stats();
      // On Android a frame rendered before the sleep can be presented after
      // showRouted returns.
      final shown = controller.selectedFrame!;
      const last = MapCamera(latitude: 10, longitude: 20, zoom: 4);
      controller.setCamera(last);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(controller.stats().renderedFrames, asleep.renderedFrames);
      expect(controller.selectedFrame?.frameId, shown.frameId);
      if (!onAndroid) {
        final r = releasedBuffersForTesting();
        debugPrint('hidden map released ${r.released} buffers, ${r.alive} alive');
        expect(r.released, greaterThanOrEqualTo(idsBefore.length));
        if (onIOS) expect(r.alive, 1);
      }

      final frame = displayedWith(controller, last);
      navigator.currentState!.pop();
      await frame;
      await sub.cancel();
      expect(controller.textureIds[shown.slot], idsBefore[shown.slot]);
      expect(asleep.sleeps, before.sleeps + 1);
      expect(
        controller.stats().sessionAttachments,
        asleep.sessionAttachments + 1,
      );
      expect(events.whereType<RenderError>(), isEmpty);
      expect(
        events.whereType<StyleLoaded>(),
        isEmpty,
        reason: 'the style must not load again',
      );
    });

    testWidgets('the application hidden while a page covers the map releases '
        'the kept frame; shown again, the map sleeps until the pop', (
      tester,
    ) async {
      if (skipOnWeb(nativeHooks)) return;
      final controller = await showRouted(tester);
      await cover(tester, controller);
      resetReleasedBuffersForTesting();
      setAsleepForTesting(true);
      await Future<void>.delayed(const Duration(seconds: 3));
      if (onIOS) expect(releasedBuffersForTesting().alive, 0);
      final asleep = controller.stats();

      setAsleepForTesting(false);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(controller.stats().renderedFrames, asleep.renderedFrames);
      expect(controller.stats().sessionAttachments, asleep.sessionAttachments);

      const camera = MapCamera(latitude: -10, longitude: 30, zoom: 3);
      controller.setCamera(camera);
      final frame = displayedWith(controller, camera);
      navigator.currentState!.pop();
      await frame;
    });

    testWidgets('dispose while hidden', (tester) async {
      final controller = await showRouted(tester);
      await cover(tester, controller);
      controllers.remove(controller);
      final events = <Object>[];
      final sub = controller.events.listen(events.add);
      final frames = controller.frames.listen(events.add);
      controller.setCamera(const MapCamera(latitude: 0, longitude: 5, zoom: 2));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
      events.clear();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await sub.cancel();
      await frames.cancel();
      expect(controller.isDisposed, isTrue);
      expect(events, isEmpty);
    });

    testWidgets('of two maps only the hidden one sleeps', (tester) async {
      final shown = await create(tester);
      final hidden = await create(tester);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: [
              Expanded(child: view(shown, const Size(300, 150))),
              Expanded(
                child: IndexedStack(
                  index: 1,
                  children: [
                    view(hidden, const Size(300, 150)),
                    const SizedBox(),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
      await loaded(shown);
      await until(tester, () => hidden.stats().sleeps == 1, 'the sleep');
      final rendered = hidden.stats().renderedFrames;
      const camera = MapCamera(latitude: 5, longitude: 5, zoom: 3);
      final frame = displayedWith(shown, camera);
      shown.setCamera(camera);
      hidden.setCamera(camera);
      await frame;
      expect(shown.stats().sleeps, 0);
      expect(hidden.stats().renderedFrames, rendered);
    });
  });

  testWidgets('memory census counts dirty private memory', (tester) async {
    if (skipOnWeb(nativeHooks)) return;
    if (skipOnAndroid('the census reads the VM regions of macOS and iOS')) {
      return;
    }
    // The maps of earlier tests release their memory, and on iOS the texture
    // cache flush runs 2 s after a sleep, which would lower the count while
    // this test runs.
    await Future<void>.delayed(const Duration(seconds: 3));
    const size = 64 * 1024 * 1024;
    final before = memoryCensusForTesting()!;
    final touched = Uint8List(size)..fillRange(0, size, 1);
    final after = memoryCensusForTesting()!;
    debugPrint('census before $before, after touching 64 MiB $after');
    expect(before.shared, greaterThan(0));
    expect(before.private, greaterThan(0));
    expect(after.private - before.private, greaterThanOrEqualTo(60 << 20));
    expect(touched.last, 1);
  });

  // The maximum cache size is process-wide, so these tests set the default
  // again when they end. They set values above 50 MiB so that they don't
  // evict the resources that the other tests use.
  testWidgets('a map with a maximum cache size loads its style', (
    tester,
  ) async {
    addTearDown(() => MapigradeLayer.maximumCacheSizeBytes = 50 << 20);
    MapigradeLayer.maximumCacheSizeBytes = 100 << 20;
    final controller = await showMap(tester);
    final errors = <RenderError>[];
    final sub = controller.events
        .where((e) => e is RenderError)
        .cast<RenderError>()
        .listen(errors.add);
    final idle = waitFor<MapIdle>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await idle;
    await sub.cancel();
    expect(errors, isEmpty);
  });

  testWidgets('a maximum cache size set while a map exists', (tester) async {
    addTearDown(() => MapigradeLayer.maximumCacheSizeBytes = 50 << 20);
    MapigradeLayer.maximumCacheSizeBytes = 100 << 20;
    final first = await showMap(tester);
    var idle = waitFor<MapIdle>(first.events, (_) => true);
    first.loadStyleUrl(demoStyleUrl);
    await idle;

    MapigradeLayer.maximumCacheSizeBytes = 80 << 20;
    final second = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(second);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: [
            SizedBox(
              width: 180,
              height: 300,
              child: MapTextureView(controller: first),
            ),
            SizedBox(
              width: 180,
              height: 300,
              child: MapTextureView(controller: second),
            ),
          ],
        ),
      ),
    );
    final errors = <RenderError>[];
    final subs = [
      for (final c in [first, second])
        c.events
            .where((e) => e is RenderError)
            .cast<RenderError>()
            .listen(errors.add),
    ];
    final firstIdle = waitFor<MapIdle>(first.events, (_) => true);
    idle = waitFor<MapIdle>(second.events, (_) => true);
    first.setCamera(const MapCamera(latitude: 20, longitude: 30, zoom: 3));
    second.loadStyleUrl(demoStyleUrl);
    await Future.wait([firstIdle, idle]);
    for (final sub in subs) {
      await sub.cancel();
    }
    expect(errors, isEmpty);
    expect(MapigradeLayer.maximumCacheSizeBytes, 80 << 20);
  });

  testWidgets('resizing on every frame for 10 seconds', (tester) async {
    if (skipOnWeb(nativeHooks)) return;
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(controller);
    final size = ValueNotifier(const Size(400, 300));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder<Size>(
            valueListenable: size,
            builder: (context, s, _) => SizedBox(
              width: s.width,
              height: s.height,
              child: MapTextureView(controller: controller),
            ),
          ),
        ),
      ),
    );
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    final footprintBefore = memoryFootprintForTesting();
    var footprintMax = footprintBefore;

    // Sizes that fit the view: a 1600x1000 window on macOS, a 402x874 screen
    // on an iPhone 16 Pro.
    final ratio = tester.view.devicePixelRatio;
    final view = tester.view.physicalSize / ratio;
    final minSize = Size(view.width * 0.3, view.height * 0.2);
    final maxSize = Size(view.width * 0.9, view.height * 0.7);
    final stopwatch = Stopwatch()..start();
    var i = 0;
    while (stopwatch.elapsed < const Duration(seconds: 10)) {
      // Sizes between minSize and maxSize, changing every frame.
      final t = (i % 120) / 120;
      size.value = Size(
        minSize.width + (maxSize.width - minSize.width) * t,
        minSize.height + (maxSize.height - minSize.height) * (1 - t),
      );
      i++;
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 8));
      if (i % 30 == 0) {
        footprintMax = math.max(footprintMax, memoryFootprintForTesting());
      }
    }
    // The core rounds the physical size to whole pixels; with a device pixel
    // ratio such as 2.625 (Android) whole logical pixels don't give whole
    // physical pixels.
    final finalSize = Size(
      (view.width * 0.8).floorToDouble(),
      (view.height * 0.6).floorToDouble(),
    );
    size.value = finalSize;
    FrameCamera? lastFrame;
    final lastFrames = controller.frames.listen((f) => lastFrame = f);
    await tester.pump();
    final FrameCamera frame;
    try {
      frame = await waitFor<FrameCamera>(
        controller.frames,
        (f) =>
            f.physicalSize.width == (finalSize.width * ratio).roundToDouble() &&
            f.physicalSize.height == (finalSize.height * ratio).roundToDouble(),
      );
    } on TimeoutException {
      debugPrint(
        'resize: no frame of ${finalSize * ratio} (rounded); last frame '
        '$lastFrame; ${controller.stats()}',
      );
      rethrow;
    } finally {
      await lastFrames.cancel();
    }
    await Future<void>.delayed(const Duration(seconds: 1));
    String mib(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(0);
    debugPrint(
      'resize: $i sizes, final frame $frame; ${controller.stats()}; '
      'memory footprint ${mib(footprintBefore)} MiB before, '
      '${mib(footprintMax)} MiB max during, '
      '${mib(memoryFootprintForTesting())} MiB after',
    );
    expect(frame.scaleFactor, ratio);
  });

  // Resizes without a frame in between queue several windows on Android
  // before the map thread receives the first; the later resizes close the
  // readers of the earlier windows (design D358 of the
  // skip-closed-android-windows change).
  testWidgets('resizes in quick succession report no render error', (
    tester,
  ) async {
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(controller);
    final view = viewSize();
    Size sizeOf(int burst, int i) => Size(
      (view.width * (0.3 + 0.1 * i)).floorToDouble() + burst,
      (view.height * (0.2 + 0.1 * i)).floorToDouble() + burst,
    );
    final size = ValueNotifier(sizeOf(0, 4));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder<Size>(
            valueListenable: size,
            builder: (context, s, _) => SizedBox.fromSize(
              size: s,
              child: MapTextureView(controller: controller),
            ),
          ),
        ),
      ),
    );
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleJson(colorStyle('#336699'));
    await loaded;
    final errors = <RenderError>[];
    final sub = controller.events
        .where((e) => e is RenderError)
        .cast<RenderError>()
        .listen(errors.add);
    addTearDown(sub.cancel);
    final ratio = tester.view.devicePixelRatio;
    for (var burst = 1; burst <= 20; burst++) {
      // The view resizes the map to the burst's last size when it is built.
      for (var i = 0; i < 4; i++) {
        controller.resize(sizeOf(burst, i), ratio);
      }
      size.value = sizeOf(burst, 4);
      final physical = Size(
        (size.value.width * ratio).roundToDouble(),
        (size.value.height * ratio).roundToDouble(),
      );
      final frame = waitFor<FrameCamera>(
        controller.frames,
        (f) => f.physicalSize == physical,
      );
      await tester.pump();
      await frame;
    }
    expect(errors.map((e) => e.message), isEmpty);
  });

  // Designs D430 to D432 of the keep-android-readers-open change.
  group('Android image readers', () {
    const skipReason = 'only Android maps have image readers';

    /// A map without a view, of [size] with a pixel ratio of 1, that has
    /// finished a frame. Nothing but the test resizes it.
    Future<MapTextureController> createMap(Size size) async {
      final controller = await MapTextureController.create(
        pixelRatio: 1,
        copyFree: copyFree,
      );
      controllers.add(controller);
      final frame = waitFor<FrameCamera>(controller.readyFrames, (_) => true);
      controller.resize(size, 1);
      controller.loadStyleJson(colorStyle('#336699'));
      await frame;
      return controller;
    }

    List<RenderError> collectErrors(MapTextureController controller) {
      final errors = <RenderError>[];
      final sub = controller.events
          .where((e) => e is RenderError)
          .cast<RenderError>()
          .listen(errors.add);
      addTearDown(sub.cancel);
      return errors;
    }

    Future<FrameCamera> frameOf(MapTextureController controller, Size size) =>
        waitFor<FrameCamera>(
          controller.readyFrames,
          (f) => f.physicalSize == size,
        );

    testWidgets('a resize before the first frame of a size keeps the window in '
        'use open', (tester) async {
      if (!onAndroid) return markTestSkipped(skipReason);
      addTearDown(() => setRenderingPausedForTesting(false));
      final controller = await createMap(const Size(300, 200));
      final errors = collectErrors(controller);
      resetClosedWindowsForTesting();

      // While paused, the map thread replaces windows and renders no frame, so
      // the reader of the first resize has no image when the second replaces
      // it.
      setRenderingPausedForTesting(true);
      controller.resize(const Size(310, 210), 1);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      controller.resize(const Size(320, 220), 1);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(closedWindowsForTesting(), 0);

      final frame = frameOf(controller, const Size(320, 220));
      setRenderingPausedForTesting(false);
      await frame;
      expect(closedWindowsForTesting(), 0);
      expect(errors.map((e) => e.message), isEmpty);
    });

    testWidgets('a resize during a window replacement keeps the new window '
        'open', (tester) async {
      if (!onAndroid) return markTestSkipped(skipReason);
      addTearDown(() => setWindowDelayForTesting(Duration.zero));
      final controller = await createMap(const Size(300, 200));
      final errors = collectErrors(controller);
      resetClosedWindowsForTesting();

      final frame = frameOf(controller, const Size(320, 220))..ignore();
      setWindowDelayForTesting(const Duration(milliseconds: 500));
      controller.resize(const Size(310, 210), 1);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      controller.resize(const Size(320, 220), 1);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(closedWindowsForTesting(), 0);

      setWindowDelayForTesting(Duration.zero);
      await frame;
      expect(closedWindowsForTesting(), 0);
      expect(errors.map((e) => e.message), isEmpty);
    });

    // Design D517 of the fix-adreno-terrain-resize-crash change.
    testWidgets('a new size replaces the render target only for a new '
        'window', (tester) async {
      if (!onAndroid) return markTestSkipped(skipReason);
      final controller = await createMap(const Size(300, 200));
      final errors = collectErrors(controller);
      resetWindowCountsForTesting();

      const last = Size(300, 240);
      final frame = frameOf(controller, last);
      for (var height = 202.0; height <= last.height; height += 2) {
        controller.resize(Size(300, height), 1);
        await Future<void>.delayed(const Duration(milliseconds: 16));
      }
      await frame;
      controller.selectNewest();
      expect(controller.readyFrame?.physicalSize, last);

      final counts = windowCountsForTesting();
      expect(counts.installedWindows, greaterThan(0));
      expect(
        counts.targetReplacements,
        lessThanOrEqualTo(counts.installedWindows),
      );
      expect(errors.map((e) => e.message), isEmpty);
    });

    testWidgets('readers of replaced windows are closed', (tester) async {
      if (!onAndroid) return markTestSkipped(skipReason);
      addTearDown(() => setAsleepForTesting(false));
      Future<void> untilOpenReaders(
        int count, {
        void Function(int i)? each,
      }) async {
        final stopwatch = Stopwatch()..start();
        for (var i = 0; openReadersForTesting() != count; i++) {
          if (stopwatch.elapsed > const Duration(seconds: 20)) {
            fail('${openReadersForTesting()} open readers, expected $count');
          }
          each?.call(i);
          await Future<void>.delayed(const Duration(milliseconds: 16));
        }
      }

      expect(waitForReleasesForTesting(), isTrue);
      expect(openReadersForTesting(), 0);

      const size = Size(320, 220);
      final controller = await createMap(const Size(300, 200));
      for (var i = 0; i < 20; i++) {
        final resized = Size(301.0 + i, 201.0 + i);
        controller.resize(resized, 1);
        // Every other resize is replaced before its first frame.
        if (i.isEven) continue;
        await frameOf(controller, resized);
        controller.selectNewest();
      }
      expect(controller.readyFrame?.physicalSize, size);
      // The images of replaced readers are closed as Dart chooses later
      // frames.
      await untilOpenReaders(
        1,
        each: (i) {
          controller.setCamera(
            MapCamera(latitude: 0, longitude: i * 0.01, zoom: 3),
          );
          controller.selectNewest();
        },
      );

      setAsleepForTesting(true);
      await untilOpenReaders(0);
      final frame = waitFor<FrameCamera>(controller.readyFrames, (_) => true);
      setAsleepForTesting(false);
      await frame;
      expect(openReadersForTesting(), 1);

      controllers.remove(controller);
      controller.dispose();
      expect(waitForReleasesForTesting(), isTrue);
      expect(openReadersForTesting(), 0);
    });
  });

  testWidgets('resizes with pending frames report no render error', (
    tester,
  ) async {
    final view = viewSize();
    final ratio = tester.view.devicePixelRatio;
    Size sizeOf(int burst, int i) => Size(
      (view.width * (0.3 + 0.1 * i)).floorToDouble() + burst,
      (view.height * (0.2 + 0.1 * i)).floorToDouble() + burst,
    );
    if (onAndroid) resetClosedWindowsForTesting();
    for (var map = 0; map < 5; map++) {
      final controller = await MapTextureController.create(
        pixelRatio: ratio,
        copyFree: copyFree,
      );
      controllers.add(controller);
      final errors = <RenderError>[];
      final sub = controller.events
          .where((e) => e is RenderError)
          .cast<RenderError>()
          .listen(errors.add);
      controller.loadStyleJson(colorStyle('#336699'));
      var cameras = 0;
      void move() => controller.setCamera(
        MapCamera(latitude: 0, longitude: 0.01 * cameras++, zoom: 3),
      );
      for (var burst = 0; burst < 20; burst++) {
        final last = sizeOf(burst, 3);
        final physical = Size(
          (last.width * ratio).roundToDouble(),
          (last.height * ratio).roundToDouble(),
        );
        final frame = waitFor<FrameCamera>(
          controller.readyFrames,
          (f) => f.physicalSize == physical,
        );
        // From no wait to one that lets the map thread install the window and
        // start a frame.
        final wait = Duration(milliseconds: burst % 4 * 4);
        for (var i = 0; i <= 3; i++) {
          move();
          controller.resize(sizeOf(burst, i), ratio);
          move();
          if (wait > Duration.zero) await Future<void>.delayed(wait);
        }
        await frame;
        controller.selectNewest();
      }
      await sub.cancel();
      controllers.remove(controller);
      controller.dispose();
      expect(errors.map((e) => e.message), isEmpty);
    }
    if (onAndroid) expect(closedWindowsForTesting(), 0);
  });

  // Before the fixes in docs/flutter-texture-cache-followup.md, almost every
  // display buffer replaced by a resize stayed alive until the map was
  // disposed. Flutter's own texture cache keeps them during a burst of
  // resizes; the plugin makes it free them after the burst.
  testWidgets('display buffers replaced by resizes are freed afterwards', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    if (skipOnAndroid('the plugin owns no display buffers on Android')) {
      return;
    }
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(controller);
    final size = ValueNotifier(const Size(200, 200));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder<Size>(
            valueListenable: size,
            builder: (context, s, _) => SizedBox(
              width: s.width,
              height: s.height,
              child: MapTextureView(controller: controller),
            ),
          ),
        ),
      ),
    );
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    resetReleasedBuffersForTesting();
    final view = tester.view.physicalSize / tester.view.devicePixelRatio;
    for (var i = 0; i < 120; i++) {
      final t = i / 120;
      size.value = Size(
        view.width * (0.3 + 0.6 * t),
        view.height * (0.2 + 0.5 * (1 - t)),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    await Future<void>.delayed(const Duration(milliseconds: 2500));
    final r = releasedBuffersForTesting();
    debugPrint(
      'released buffers: ${r.alive} of ${r.released} alive '
      '2.5 s after the last resize',
    );
    expect(r.released, greaterThan(100));
    expect(r.alive, lessThanOrEqualTo(controller.textureIds.length));
  });

  testWidgets('example shows a style load failure and keeps running', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: app.MapScreen()));
    // The screen creates its map asynchronously (design D155 of the
    // multiple-flutter-engines change).
    final shown = DateTime.now().add(const Duration(seconds: 20));
    while (find.byType(MapTextureView).evaluate().isEmpty &&
        DateTime.now().isBefore(shown)) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.tap(find.byKey(const Key('style-select')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Invalid URL').last);
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (find.byKey(const Key('error')).evaluate().isEmpty &&
        DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final error = tester.widget<Text>(find.byKey(const Key('error')));
    debugPrint('example error text: ${error.data}');
    expect(error.data, startsWith('Error: '));
    expect(error.data!.length, greaterThan('Error: '.length));
    // The app still responds.
    await tester.tap(find.byKey(const Key('zoom-in')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Requested:'), findsOneWidget);
  });

  testWidgets('example panel buttons change the camera and the style switch '
      'loads another style', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: app.MapScreen()));
    Future<void> pumpUntil(bool Function() condition, String what) async {
      final deadline = DateTime.now().add(const Duration(seconds: 30));
      while (!condition()) {
        if (DateTime.now().isAfter(deadline)) fail('timed out waiting: $what');
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    String text(Finder finder) => tester.widget<Text>(finder).data!;
    String status() => text(find.byKey(const Key('status')));
    String requested() => text(find.textContaining('Requested:'));
    String displayed() => text(find.textContaining('Displayed'));
    // Parses "<lat>, <lon> z<zoom> b<bearing>" at the end of a panel line.
    List<double> camera(String line) {
      final m = RegExp(r'(-?[\d.]+), (-?[\d.]+) z([\d.]+) b(-?[\d.]+)$')
          .firstMatch(line)!;
      return [for (var i = 1; i <= 4; i++) double.parse(m.group(i)!)];
    }

    bool displaysRequested() {
      if (!displayed().contains('#')) return false;
      final r = camera(requested());
      final d = camera(displayed());
      final bearingDelta = ((r[3] - d[3]) % 360 + 360) % 360;
      return (r[0] - d[0]).abs() < 1e-3 &&
          (r[1] - d[1]).abs() < 1e-3 &&
          (r[2] - d[2]).abs() < 1e-2 &&
          (bearingDelta < 0.5 || bearingDelta > 359.5);
    }

    await pumpUntil(() => status() == 'Status: idle', 'first style idle');
    for (final key in ['zoom-in', 'rotate-right', 'pan-east', 'pan-north']) {
      final before = requested();
      await tester.tap(find.byKey(Key(key)));
      await tester.pump();
      expect(requested(), isNot(before), reason: key);
      await pumpUntil(displaysRequested, 'frame for $key');
    }
    debugPrint('panel: ${requested()} / ${displayed()}');

    await tester.tap(find.byKey(const Key('style-select')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('MapLibre demo tiles').last);
    await tester.pump();
    await pumpUntil(() => status() == 'Status: idle', 'second style idle');
    expect(find.byKey(const Key('error')), findsNothing);
  });

  // Design D123: the texture of the chosen slot is marked available
  // synchronously, so the Flutter frame displays the frame Dart chose.
  // On Android the plugin closes each image it gives to Flutter (design
  // D133). If it didn't, the image reader would run out of images and the map
  // would stop rendering after about 6 presented frames, the reader's
  // maxImages. The pan is short because the Android emulator takes about
  // 0.5 s to render one frame in software.
  testWidgets('a pan of 60 Flutter frames keeps rendering', (tester) async {
    final controller = await showMap(tester);
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    final errors = <RenderError>[];
    final sub = controller.events
        .where((e) => e is RenderError)
        .cast<RenderError>()
        .listen(errors.add);
    for (var i = 0; i < 60; i++) {
      controller.setCamera(
        MapCamera(latitude: 0, longitude: -10 + i * 0.1, zoom: 3),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    // A map that ran out of images would never display this camera.
    const last = MapCamera(latitude: 5, longitude: 5, zoom: 3);
    final shown = waitFor<FrameCamera>(
      controller.frames,
      (f) =>
          near(f.camera.latitude, last.latitude) &&
          near(f.camera.longitude, last.longitude),
    );
    controller.setCamera(last);
    await shown;
    await sub.cancel();
    final stats = controller.stats();
    debugPrint('60 frames: $stats');
    // Twice the reader's images, so that the pan would have used each image
    // more than once.
    expect(stats.presentedFrames, greaterThan(12));
    expect(errors, isEmpty);
  });

  testWidgets('a selected frame is displayed', (tester) async {
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(controller);
    final log = <_SlotEntry>[];
    final displayed = controller.frames.listen(
      (f) => log.add(_SlotEntry(selected: false, frame: f)),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox.fromSize(
            size: fitView(const Size(400, 300)),
            child: _SelectingView(controller: controller, log: log),
          ),
        ),
      ),
    );
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    for (var i = 0; i < 30; i++) {
      controller.setCamera(
        MapCamera(latitude: 10, longitude: i * 0.2, zoom: 4),
      );
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    // The map may still render the last cameras, and the view choose their
    // frames; wait until the frame chosen last has been displayed.
    bool lastSelectedDisplayed() {
      final selected = log.lastWhere((e) => e.selected);
      return log.any(
        (e) => !e.selected && e.frame.frameId == selected.frame.frameId,
      );
    }

    final settle = Stopwatch()..start();
    do {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    } while (!lastSelectedDisplayed() &&
        settle.elapsed < const Duration(seconds: 10));
    await displayed.cancel();
    final selectedIds = {
      for (final e in log)
        if (e.selected) e.frame.frameId,
    };
    final displayedFrames = [
      for (final e in log)
        if (!e.selected) e.frame,
    ];
    debugPrint(
      'select: ${selectedIds.length} frames selected, '
      '${displayedFrames.length} displayed; ${controller.stats()}',
    );
    expect(displayedFrames, isNotEmpty);
    for (final frame in displayedFrames) {
      expect(
        selectedIds,
        contains(frame.frameId),
        reason: 'displayed $frame was never selected',
      );
    }
    // The frame selected last is the frame displayed last.
    final lastSelected = log.lastWhere((e) => e.selected).frame;
    expect(displayedFrames.last.frameId, lastSelected.frameId);
    expect(displayedFrames.last.slot, lastSelected.slot);
    expect(displayedFrames.last.seq, lastSelected.seq);
  });

  // Design D126: during a resize the texture keeps showing the frame Dart
  // chose last, until Dart chooses a frame of the new size. On Android the
  // image texture keeps the image Dart chose last (design D136).
  testWidgets('resize keeps the selected frame until a new-size selection', (
    tester,
  ) async {
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
      copyFree: copyFree,
    );
    controllers.add(controller);
    final log = <_SlotEntry>[];
    final displayed = controller.frames.listen(
      (f) => log.add(_SlotEntry(selected: false, frame: f)),
    );
    // Five widenings from 200 that fit the screen: 40 each, or less on a
    // screen narrower than 400.
    final step = math.min(40.0, ((viewSize().width - 200) / 5).floorToDouble());
    final size = ValueNotifier(const Size(200, 300));
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder<Size>(
            valueListenable: size,
            builder: (context, s, _) => SizedBox(
              width: s.width,
              height: s.height,
              child: _SelectingView(controller: controller, log: log),
            ),
          ),
        ),
      ),
    );
    final loaded = waitFor<StyleLoaded>(controller.events, (_) => true);
    controller.loadStyleUrl(demoStyleUrl);
    await loaded;
    final ratio = tester.view.devicePixelRatio;
    for (var round = 0; round < 5; round++) {
      final oldWidth = (size.value.width * ratio).roundToDouble();
      if (controller.displayedFrame?.physicalSize.width != oldWidth) {
        await waitFor<FrameCamera>(
          controller.frames,
          (f) => f.physicalSize.width == oldWidth,
        );
      }
      final start = log.length;
      size.value = Size(size.value.width + step, 300);
      final newWidth = (size.value.width * ratio).roundToDouble();
      final newFrame = waitFor<FrameCamera>(
        controller.frames,
        (f) => f.physicalSize.width == newWidth,
      );
      await tester.pump();
      await newFrame;
      final entries = log.sublist(start);
      final firstNew = entries.indexWhere(
        (e) => e.selected && e.frame.physicalSize.width == newWidth,
      );
      expect(firstNew, greaterThanOrEqualTo(0));
      for (final e in entries.take(firstNew)) {
        if (e.selected) continue;
        expect(
          e.frame.physicalSize.width,
          oldWidth,
          reason:
              'round $round: displayed ${e.frame} before the first '
              'selection of a ${newWidth}px frame',
        );
      }
    }
    await displayed.cancel();
  });
}

/// A selection or a display, in the order the test saw them.
class _SlotEntry {
  _SlotEntry({required this.selected, required this.frame});
  final bool selected;
  final FrameCamera frame;
}

/// Chooses the newest finished frame in each build, as the layer does,
/// displays the slot of the frame selected last, and logs each recorded
/// selection to [log].
class _SelectingView extends StatefulWidget {
  const _SelectingView({required this.controller, required this.log});
  final MapTextureController controller;
  final List<_SlotEntry> log;

  @override
  State<_SelectingView> createState() => _SelectingViewState();
}

class _SelectingViewState extends State<_SelectingView> {
  StreamSubscription<FrameCamera>? _ready;

  @override
  void initState() {
    super.initState();
    _ready = widget.controller.readyFrames.listen((_) => setState(() {}));
  }

  @override
  void dispose() {
    _ready?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    // If no frame has finished since the last choice, the view keeps the
    // frame selected before.
    final chosen = controller.isDisposed ? null : controller.selectNewest();
    if (chosen != null) {
      widget.log.add(_SlotEntry(selected: true, frame: chosen));
    }
    return MapTextureView(
      controller: controller,
      slot: controller.selectedFrame?.slot ?? 0,
    );
  }
}

