// Integration tests for the flutter_map layer (map-layer spec, design D21 of
// the flutter-map-layer change, D67 of the public-api change, D111 of the
// layer-metrics change).
//
//   cd packages/test_harness && flutter test integration_test/map_layer_test.dart -d macos
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart' hide MapCamera;
import 'package:flutter_mapigrade/flutter_mapigrade.dart';
import 'package:flutter_mapigrade/src/testing.dart';
import 'package:mapigrade/src/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:latlong2/latlong.dart';

import 'threads.dart';
import 'view_size.dart';
import 'web_skips.dart';

final redStyle = jsonEncode({
  'version': 8,
  'sources': {},
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': '#ff0000'},
    },
  ],
});

const markerColor = Color(0xff0000ff);
const center = LatLng(51.5, -0.12);

const demoStyleUrl = 'https://demotiles.maplibre.org/style.json';
const libertyStyleUrl = 'https://tiles.openfreemap.org/styles/liberty';
const unreachableStyleUrl = 'https://invalid.example.invalid/style.json';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  // 400x300, or narrower on a narrower screen.
  final mapSize = fitView(const Size(400, 300));

  /// A [mapSize] FlutterMap with the layer, if [withLayer], and a 40x40 marker
  /// at the center.
  Widget mapApp(
    GlobalKey boundaryKey, {
    required bool withLayer,
    void Function(MapTextureController)? onController,
  }) => MaterialApp(
    home: Center(
      child: RepaintBoundary(
        key: boundaryKey,
        child: SizedBox.fromSize(
          size: mapSize,
          child: FlutterMap(
            options: const MapOptions(initialCenter: center, initialZoom: 12),
            children: [
              if (withLayer)
                MapTextureLayer(
                  style: StyleSource.json(redStyle),
                  onController: onController,
                ),
              const MarkerLayer(
                markers: [
                  Marker(
                    point: center,
                    width: 40,
                    height: 40,
                    child: ColoredBox(color: markerColor),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<List<int> Function(double x, double y)> capture(GlobalKey key) async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return (x, y) {
      final offset = (y.round() * image.width + x.round()) * 4;
      return [for (var c = 0; c < 3; c++) bytes.getUint8(offset + c)];
    };
  }

  /// Waits until the layer has created its controller, which [read]
  /// returns, and the controller reports its first displayed frame. The
  /// layer creates its map asynchronously (design D155 of the
  /// multiple-flutter-engines change).
  Future<void> firstFrame(
    WidgetTester tester,
    MapTextureController? Function() read,
  ) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (read() == null && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await read()!.frames.first.timeout(const Duration(seconds: 20));
  }

  test(
    'MapigradeLayer.isSupported is true in an app with the native library',
    () {
      expect(MapigradeLayer.isSupported, isTrue);
    },
  );

  testWidgets('the layer fills the FlutterMap below the markers', (
    tester,
  ) async {
    if (skipOnWeb(mapPixels)) return;
    final boundaryKey = GlobalKey();
    MapTextureController? controller;
    await tester.pumpWidget(
      mapApp(boundaryKey, withLayer: true, onController: (c) => controller = c),
    );
    expect(
      find.descendant(
        of: find.byType(FlutterMap),
        matching: find.byType(MapTextureLayer),
      ),
      findsOneWidget,
    );
    await firstFrame(tester, () => controller);
    // Let Flutter show the frame and the layer rebuild with it.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await tester.pump();

    final pixel = await capture(boundaryKey);
    // The map fills the viewport up to its corners.
    final right = mapSize.width - 3;
    final bottom = mapSize.height - 3;
    for (final (x, y) in [
      (2.0, 2.0),
      (right, 2.0),
      (2.0, bottom),
      (right, bottom),
    ]) {
      expect(pixel(x, y), [255, 0, 0], reason: 'map at ($x, $y)');
    }
    // The marker after the layer is drawn above it.
    expect(pixel(mapSize.width / 2, mapSize.height / 2), [0, 0, 255]);
  });

  // Spec map-layer, "Map hidden in the application" (design D300 of the
  // light-sleep-when-covered change).
  testWidgets('an opaque page sleeps the layer\'s map, and after the pop the '
      'kept frame and the children are displayed', (tester) async {
    if (skipOnWeb(nativeHooks)) return;
    // In CI, the capture sometimes shows no map. The failure's message includes
    // the trace, to find the cause.
    setTraceForTesting(true);
    addTearDown(() => setTraceForTesting(false));
    final boundaryKey = GlobalKey();
    MapTextureController? controller;
    await tester.pumpWidget(
      mapApp(boundaryKey, withLayer: true, onController: (c) => controller = c),
    );
    await firstFrame(tester, () => controller);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await tester.pump();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const ColoredBox(color: Colors.black),
        ),
      ),
    );
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (controller!.stats().sleeps == 0) {
      if (DateTime.now().isAfter(deadline)) fail('the map did not sleep');
      await tester.pump(const Duration(milliseconds: 20));
    }

    // Listens before the wake: an idle map has no later frame.
    final afterWake = controller!.frames.first;
    addTraceForTesting('pop');
    navigator.pop();
    await tester.pump();
    // The route transition repaints the boundary, which can't be captured
    // until it is painted.
    List<int> Function(double, double)? pixel;
    for (var i = 0; pixel == null; i++) {
      try {
        addTraceForTesting(
          'capture, frame ${controller!.selectedFrame?.frameId}',
        );
        pixel = await capture(boundaryKey);
        addTraceForTesting('captured ${pixel(2, 2)}');
      } on AssertionError {
        if (i == 5) rethrow;
        await tester.pump();
      }
    }
    const red = [255, 0, 0];
    var reason = 'the kept frame\n${traceForTesting()}';
    if (!listEquals(pixel(2, 2), red)) {
      // Whether only one capture misses the map, and when it is back.
      setTraceForTesting(true);
      List<int>? again;
      for (var i = 0; i < 10 && !listEquals(again, red); i++) {
        addTraceForTesting(
          'capture again, frame ${controller!.selectedFrame?.frameId}',
        );
        try {
          final captured = await capture(boundaryKey);
          again = captured(2, 2);
          addTraceForTesting(
            'captured again $again, '
            'marker ${captured(mapSize.width / 2, mapSize.height / 2)}',
          );
        } on AssertionError {
          addTraceForTesting('not painted');
        }
        await tester.pump(const Duration(milliseconds: 20));
      }
      reason += '\ncaptured again:\n${traceForTesting()}';
    }
    expect(pixel(2, 2), red, reason: reason);
    expect(pixel(mapSize.width / 2, mapSize.height / 2), [0, 0, 255]);
    await afterWake.timeout(const Duration(seconds: 20));
    expect(controller!.stats().sessionAttachments, 2);
  });

  testWidgets('a camera jump larger than the viewport shows the new camera', (
    tester,
  ) async {
    final mapController = MapController();
    MapTextureController? controller;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: mapSize,
            child: FlutterMap(
              mapController: mapController,
              options: const MapOptions(initialCenter: center, initialZoom: 12),
              children: [
                MapTextureLayer(
                  style: StyleSource.json(redStyle),
                  onController: (c) => controller = c,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await firstFrame(tester, () => controller);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // Two viewport widths east at flutter_map zoom 12.
    final degreesPerPx = 360 / (256 * (1 << 12));
    final target = LatLng(
      center.latitude,
      center.longitude + 800 * degreesPerPx,
    );
    mapController.move(target, 12);
    final shown = await controller!.frames
        .firstWhere((f) => (f.camera.longitude - target.longitude).abs() < 1e-9)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => fail(
            'no frame with the new camera was '
            'displayed; last ${controller!.displayedFrame}',
          ),
        );
    expect(shown.camera.longitude, closeTo(target.longitude, 1e-9));
  });

  // MapLibre's default locks the bearing to 0 at low zoom (design D482 of the
  // adopt-ffi-0-202612-3 change).
  testWidgets('the map turns with the FlutterMap at low zoom', (tester) async {
    final mapController = MapController();
    MapTextureController? controller;
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: mapSize,
            child: FlutterMap(
              mapController: mapController,
              options: const MapOptions(initialCenter: center, initialZoom: 12),
              children: [
                MapTextureLayer(
                  style: StyleSource.json(redStyle),
                  onController: (c) => controller = c,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await firstFrame(tester, () => controller);
    mapController.moveAndRotate(center, 4, 30);
    final shown = await controller!.frames
        .firstWhere((f) => (f.camera.zoom - 3).abs() < 1e-9)
        .timeout(const Duration(seconds: 5));
    expect(shown.camera.bearing % 360, closeTo(330, 1e-6));
  });

  /// A [mapSize] FlutterMap at [center] with only the layer, with [alignment]
  /// or, if null, the layer's default.
  Widget layerApp(
    MapController mapController, {
    LayerAlignment? alignment,
    required void Function(MapTextureController) onController,
  }) => MaterialApp(
    home: Center(
      child: SizedBox.fromSize(
        size: mapSize,
        child: FlutterMap(
          mapController: mapController,
          options: const MapOptions(initialCenter: center, initialZoom: 12),
          children: [
            if (alignment == null)
              MapTextureLayer(
                style: StyleSource.json(redStyle),
                onController: onController,
              )
            else
              MapTextureLayer(
                style: StyleSource.json(redStyle),
                alignment: alignment,
                onController: onController,
              ),
          ],
        ),
      ),
    ),
  );

  final transformInLayer = find.descendant(
    of: find.byType(MapTextureLayer),
    matching: find.byType(Transform),
  );

  for (final (name, alignment) in const [
    ('the default layer (prediction, lead 1)', null),
    ('the layer with no alignment', LayerAlignment.none),
    ('the layer with prediction, lead 2', LayerAlignment.prediction(lead: 2)),
  ]) {
    testWidgets('$name has no Transform while the camera moves', (
      tester,
    ) async {
      final mapController = MapController();
      MapTextureController? controller;
      await tester.pumpWidget(
        layerApp(
          mapController,
          alignment: alignment,
          onController: (c) => controller = c,
        ),
      );
      await firstFrame(tester, () => controller);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await tester.pump();

      // Each step builds the layer with a camera that no displayed frame has
      // yet, because the layer sets the camera during the build.
      for (var i = 1; i <= 10; i++) {
        mapController.move(
          LatLng(center.latitude, center.longitude + 0.002 * i),
          12,
        );
        await tester.pump();
        expect(controller!.displayedFrame, isNotNull);
        expect(transformInLayer, findsNothing, reason: 'step $i');
      }
    });
  }

  testWidgets('with the default layer (prediction, lead 1), the map shows the '
      'converted camera after a camera move stops', (tester) async {
    final mapController = MapController();
    MapTextureController? controller;
    await tester.pumpWidget(
      layerApp(mapController, onController: (c) => controller = c),
    );
    await firstFrame(tester, () => controller);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    final displayed = <double>[];
    final subscription = controller!.frames.listen(
      (f) => displayed.add(f.camera.longitude),
    );
    final steps = [for (var i = 1; i <= 20; i++) center.longitude + 0.01 * i];
    for (final longitude in steps) {
      mapController.move(LatLng(center.latitude, longitude), 12);
      await tester.pump();
    }
    final last = LatLng(center.latitude, steps.last);
    final shown = await controller!.frames
        .firstWhere(
          (f) =>
              (f.camera.longitude - last.longitude).abs() < 1e-9 &&
              (f.camera.latitude - last.latitude).abs() < 1e-9,
        )
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => fail(
            'no frame with the converted camera was '
            'displayed; last ${controller!.displayedFrame}',
          ),
        );
    await subscription.cancel();
    expect(shown.camera.zoom, closeTo(11, 1e-9));
    // During the move the map rendered predicted cameras, which lie between
    // or beyond the steps.
    expect(
      displayed.where(
        (lon) =>
            !steps.any((step) => (lon - step).abs() < 1e-9) &&
            lon > center.longitude + 1e-9,
      ),
      isNotEmpty,
      reason: 'displayed longitudes $displayed',
    );
  });

  testWidgets('removing the layer disposes its map', (tester) async {
    final boundaryKey = GlobalKey();
    MapTextureController? controller;
    await tester.pumpWidget(
      mapApp(boundaryKey, withLayer: true, onController: (c) => controller = c),
    );
    await firstFrame(tester, () => controller);
    expect(controller!.isDisposed, isFalse);

    await tester.pumpWidget(mapApp(boundaryKey, withLayer: false));
    expect(controller!.isDisposed, isTrue);
  });

  testWidgets('50 layer insert/remove cycles keep threads and memory stable', (
    tester,
  ) async {
    if (skipOnWeb(nativeHooks)) return;
    final boundaryKey = GlobalKey();
    Future<void> cycle() async {
      MapTextureController? controller;
      await tester.pumpWidget(
        mapApp(
          boundaryKey,
          withLayer: true,
          onController: (c) => controller = c,
        ),
      );
      await firstFrame(tester, () => controller);
      await tester.pumpWidget(mapApp(boundaryKey, withLayer: false));
      expect(controller!.isDisposed, isTrue);
    }

    // The first cycle starts process-wide threads that stay, such as
    // MapLibre's shared worker threads.
    await cycle();
    expect(waitForReleasesForTesting(), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final threadsBefore = ThreadCensus();
    final footprintBefore = memoryFootprintForTesting();
    final footprints = <int>[];
    for (var i = 0; i < 50; i++) {
      await cycle();
      footprints.add(memoryFootprintForTesting());
    }
    // Threads and memory settle within a few seconds after the last cycle;
    // a plain MapTextureView shows the same rise and settling without
    // flutter_map.
    expect(waitForReleasesForTesting(), isTrue);
    await Future<void>.delayed(const Duration(seconds: 3));
    final threadsAfter = ThreadCensus();
    final footprintAfter = memoryFootprintForTesting();
    String mib(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
    debugPrint(
      'LAYER_LIFECYCLE threads ${threadsBefore.count} -> '
      '${threadsAfter.count}, without pools ${threadsBefore.counted} -> '
      '${threadsAfter.counted} (${threadsAfter.changesSince(threadsBefore)}); '
      'footprint ${mib(footprintBefore)} MiB -> ${mib(footprintAfter)} MiB; '
      'after cycles 10/20/30/40/50: '
      '${[
        for (final i in [9, 19, 29, 39, 49]) mib(footprints[i]),
      ]}',
    );
    expect(threadsAfter.counted, lessThanOrEqualTo(threadsBefore.counted));
    expect(footprintAfter - footprintBefore, lessThan(100 * 1024 * 1024));
  });

  /// A [mapSize] FlutterMap at [center] with [layer] as its only child.
  Widget appWith(Widget layer) => MaterialApp(
    home: Center(
      child: SizedBox.fromSize(
        size: mapSize,
        child: FlutterMap(
          options: const MapOptions(initialCenter: center, initialZoom: 12),
          children: [layer],
        ),
      ),
    ),
  );

  testWidgets('onStyleLoaded is called once after the style has loaded', (
    tester,
  ) async {
    var loads = 0;
    final loaded = Completer<void>();
    await tester.pumpWidget(
      appWith(
        MapigradeLayer(
          // A style URL from the network can load twice, from the cache and
          // then from the network.
          style: StyleSource.url('asset://assets/polyline_style.json'),
          onStyleLoaded: () {
            loads++;
            if (!loaded.isCompleted) loaded.complete();
          },
          onError: (e) => fail('unexpected failure $e'),
        ),
      ),
    );
    await loaded.future.timeout(const Duration(seconds: 20));
    // Later events, such as MapIdle, don't call the handler again.
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(loads, 1);
  });

  testWidgets('changing the style URL loads it into the same map', (
    tester,
  ) async {
    final controllers = <MapTextureController>[];
    var loads = 0;
    var loaded = Completer<void>();
    Widget app(String styleUrl) => appWith(
      MapTextureLayer(
        style: StyleSource.url(styleUrl),
        onController: controllers.add,
        onStyleLoaded: () {
          loads++;
          if (!loaded.isCompleted) loaded.complete();
        },
        onError: (e) => fail('unexpected failure $e'),
      ),
    );

    await tester.pumpWidget(app(demoStyleUrl));
    await loaded.future.timeout(const Duration(seconds: 20));
    final controller = controllers.single;
    await controller.frames.first.timeout(const Duration(seconds: 20));

    // As when the platform switches between light and dark mode.
    loaded = Completer<void>();
    await tester.pumpWidget(app(libertyStyleUrl));
    await loaded.future.timeout(const Duration(seconds: 20));
    final frame = await controller.frames.first.timeout(
      const Duration(seconds: 20),
    );

    expect(loads, 2);
    expect(controllers, [controller], reason: 'no other map was created');
    expect(controller.isDisposed, isFalse);
    expect(frame.frameId, greaterThan(1));
  });

  testWidgets('a style that fails to load is reported to onError', (
    tester,
  ) async {
    final failed = Completer<MapigradeException>();
    await tester.pumpWidget(
      appWith(
        MapigradeLayer(
          style: StyleSource.url(unreachableStyleUrl),
          onError: (e) {
            if (!failed.isCompleted) failed.complete(e);
          },
        ),
      ),
    );
    final exception = await failed.future.timeout(const Duration(seconds: 20));
    expect(exception, isA<MapigradeLoadException>());
    expect(exception.message, isNotEmpty);
    // The application continues to run.
    await tester.pump();
    expect(find.byType(MapigradeLayer), findsOneWidget);
  });

  testWidgets('without onError a load failure goes to FlutterError once', (
    tester,
  ) async {
    final reports = <FlutterErrorDetails>[];
    final reported = Completer<void>();
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      reports.add(details);
      if (!reported.isCompleted) reported.complete();
    };
    try {
      await tester.pumpWidget(
        appWith(
          const MapigradeLayer(style: StyleSource.url(unreachableStyleUrl)),
        ),
      );
      await reported.future.timeout(const Duration(seconds: 20));
      // MapLibre retries after 1 s and 3 s more, with the same message, and
      // the layer reports only the first.
      await Future<void>.delayed(const Duration(seconds: 5));
      await tester.pump();
    } finally {
      FlutterError.onError = previous;
    }
    expect(reports, hasLength(1), reason: '$reports');
    expect(reports.single.exception, isA<MapigradeLoadException>());
    expect(reports.single.library, 'flutter_mapigrade');
    expect(find.byType(MapigradeLayer), findsOneWidget);
  });

  // Metrics scenarios of the map-layer spec. The metrics come from the main
  // library only.
  testWidgets('metrics increase while the camera moves', (tester) async {
    final mapController = MapController();
    final metrics = MapigradeMetrics();
    final loaded = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox.fromSize(
            size: mapSize,
            child: FlutterMap(
              mapController: mapController,
              options: const MapOptions(initialCenter: center, initialZoom: 12),
              children: [
                MapigradeLayer(
                  style: StyleSource.json(redStyle),
                  metrics: metrics,
                  onStyleLoaded: () {
                    if (!loaded.isCompleted) loaded.complete();
                  },
                  onError: (e) => fail('unexpected failure $e'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await loaded.future.timeout(const Duration(seconds: 20));
    await Future<void>.delayed(const Duration(milliseconds: 500));

    final first = metrics.snapshot();
    final pan = Stopwatch()..start();
    var longitude = center.longitude;
    while (pan.elapsed < const Duration(seconds: 2)) {
      longitude += 0.001;
      mapController.move(LatLng(center.latitude, longitude), 12);
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 16));
    }
    final second = metrics.snapshot();
    debugPrint('LAYER_METRICS $first -> $second');

    expect(second.time, greaterThan(first.time));
    expect(second.displayedFrames, greaterThan(first.displayedFrames));
    expect(second.renderedFrames, greaterThan(first.renderedFrames));
    expect(second.renderTime, greaterThan(first.renderTime));
    expect(second.displayedFrames, lessThanOrEqualTo(second.renderedFrames));
  });

  testWidgets('metrics stay the same while the map is at rest', (tester) async {
    final metrics = MapigradeMetrics();
    MapTextureController? controller;
    // Subscribed before the style loads, so that no idle event is missed.
    final idle = Completer<void>();
    await tester.pumpWidget(
      appWith(
        MapTextureLayer(
          style: StyleSource.json(redStyle),
          metrics: metrics,
          onController: (c) {
            controller = c;
            c.events.firstWhere((e) => e is MapIdle).then((_) {
              if (!idle.isCompleted) idle.complete();
            });
          },
        ),
      ),
    );
    // The layer creates its map asynchronously; on web after the browser
    // module has loaded.
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    while (controller == null && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(controller, isNotNull);
    await idle.future.timeout(const Duration(seconds: 20));
    // On macOS and iOS, Flutter can take the last rendered frame for display
    // after the idle event.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await tester.pump();

    final first = metrics.snapshot();
    await Future<void>.delayed(const Duration(seconds: 1));
    final second = metrics.snapshot();

    expect(first.renderedFrames, greaterThan(0));
    expect(second.displayedFrames, first.displayedFrames);
    expect(second.renderedFrames, first.renderedFrames);
    expect(second.renderTime, first.renderTime);
    expect(second.time, greaterThan(first.time));
  });
}
