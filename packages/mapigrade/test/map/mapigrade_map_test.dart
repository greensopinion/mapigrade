import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/experimental.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/map/mapigrade_frame.dart';
import 'package:mapigrade/src/map/mapigrade_map.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';

import 'fake_map_controller.dart';
import 'test_matrix.dart';

void main() {
  late FakeMapController map;
  late List<({NativeCamera camera, NativeLimits limits})> creations;
  late List<MapigradeException> errors;
  late List<String?> userAgents;
  late List<int?> drapeLimits;

  setUp(() {
    map = FakeMapController();
    creations = [];
    userAgents = [];
    drapeLimits = [];
    errors = [];
    debugCreateMapigradeMap =
        ({
          required pixelRatio,
          required httpHeaders,
          required defaultUserAgent,
          required initialCamera,
          required limits,
          required terrainDrapeMemoryLimitBytes,
        }) async {
          creations.add((camera: initialCamera, limits: limits));
          userAgents.add(defaultUserAgent);
          drapeLimits.add(terrainDrapeMemoryLimitBytes);
          return map;
        };
  });
  tearDown(() => debugCreateMapigradeMap = null);

  const initial = MapigradeCamera(
    center: LatLng(48.2, 16.37),
    zoom: 14,
    pitch: 45,
  );

  Widget app(Widget child) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(400, 600)),
      child: Center(child: SizedBox(width: 400, height: 600, child: child)),
    ),
  );

  Widget mapWidget({
    StyleSource style = const StyleSource.url('https://example.com/style.json'),
    CameraLimits? limits,
    VoidCallback? onStyleLoaded,
    MapigradeController? controller,
    MapigradeCameraController? cameraController,
    List<Widget> children = const [],
    String? defaultUserAgent,
    ExperimentalMapOptions experimental = const ExperimentalMapOptions(),
    Key? key,
  }) => app(
    MapigradeMap(
      key: key,
      experimental: experimental,
      style: style,
      initialCamera: initial,
      defaultUserAgent: defaultUserAgent,
      limits: limits,
      onStyleLoaded: onStyleLoaded,
      onError: errors.add,
      controller: controller,
      cameraController: cameraController,
      children: children,
    ),
  );

  FrameCamera frame({int id = 1, double pitch = 45}) => fakeFrame(
    id: id,
    latitude: 48.2,
    longitude: 16.37,
    zoom: 14,
    pitch: pitch,
    logicalSize: const Size(400, 600),
    matrix: testMatrix(
      center: const LatLng(48.2, 16.37),
      zoom: 14,
      size: const Size(400, 600),
      pitch: pitch,
    ),
  );

  testWidgets('the map starts at the initial camera and loads the style', (
    tester,
  ) async {
    var loaded = 0;
    await tester.pumpWidget(mapWidget(onStyleLoaded: () => loaded++));
    await tester.pump();
    final created = creations.single;
    expect(created.camera.fields, 1 | 2 | 8);
    expect(created.camera.latitude, 48.2);
    expect(created.camera.zoom, 14);
    expect(created.camera.pitch, 45);
    expect(created.limits.maxPitch, 85);
    expect(created.limits.hasBounds, isFalse);
    expect(map.styles, ['https://example.com/style.json']);
    expect(map.sizes.last, const Size(400, 600));
    map.send(const StyleLoaded());
    expect(loaded, 1);
  });

  group('hidden in the application', () {
    final navigator = GlobalKey<NavigatorState>();

    Widget routed(Widget child) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(400, 600)),
        child: Navigator(
          key: navigator,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) =>
                Center(child: SizedBox(width: 400, height: 600, child: child)),
          ),
        ),
      ),
    );

    Widget plainMap() => MapigradeMap(
      style: StyleSource.url('https://example.com/style.json'),
      initialCamera: initial,
      onError: errors.add,
    );

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    testWidgets('an opaque page hides the map until it is popped', (
      tester,
    ) async {
      await tester.pumpWidget(routed(plainMap()));
      await tester.pump();
      expect(map.hiddenCalls, [false]);

      navigator.currentState!.push(
        PageRouteBuilder<void>(pageBuilder: (_, _, _) => const SizedBox()),
      );
      await settle(tester);
      expect(map.hiddenCalls, [false, true]);

      navigator.currentState!.pop();
      await tester.pump();
      await tester.pump();
      // The map is shown as soon as the pop starts.
      expect(map.hiddenCalls, [false, true, false]);
      await settle(tester);
      expect(map.hiddenCalls, [false, true, false]);
    });

    testWidgets('a dialog does not hide the map', (tester) async {
      await tester.pumpWidget(routed(plainMap()));
      await tester.pump();
      navigator.currentState!.push(
        PageRouteBuilder<void>(
          opaque: false,
          pageBuilder: (_, _, _) =>
              const Center(child: SizedBox(width: 100, height: 100)),
        ),
      );
      await settle(tester);
      expect(map.hiddenCalls, [false]);
    });

    testWidgets('an IndexedStack child that is not shown hides the map', (
      tester,
    ) async {
      Widget stack(int index) => app(
        IndexedStack(index: index, children: [plainMap(), const SizedBox()]),
      );
      await tester.pumpWidget(stack(0));
      await tester.pump();
      expect(map.hiddenCalls, [false]);
      await tester.pumpWidget(stack(1));
      expect(map.hiddenCalls, [false, true]);
      await tester.pumpWidget(stack(0));
      expect(map.hiddenCalls, [false, true, false]);
    });
  });

  testWidgets('an initial focus outside the widget throws at the map', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        MapigradeMap(
          style: const StyleSource.url('https://example.com/style.json'),
          initialCamera: const MapigradeCamera(
            center: LatLng(48.2, 16.37),
            zoom: 14,
            focus: FractionalOffset(0.5, 1.5),
          ),
        ),
      ),
    );
    final error = tester.takeException();
    expect(error, isA<ArgumentError>().having((e) => e.name, 'name', 'focus'));
    expect(creations, isEmpty);
  });

  testWidgets('a new style keeps the camera and calls onStyleLoaded again', (
    tester,
  ) async {
    var loaded = 0;
    await tester.pumpWidget(mapWidget(onStyleLoaded: () => loaded++));
    await tester.pump();
    map.send(const StyleLoaded());
    await tester.pumpWidget(
      mapWidget(
        style: StyleSource.url('https://example.com/other.json'),
        onStyleLoaded: () => loaded++,
      ),
    );
    expect(map.styles.last, 'https://example.com/other.json');
    expect(map.commands, isEmpty);
    map.send(const StyleLoaded());
    expect(loaded, 2);
  });

  testWidgets('a style that fails to load is reported once', (tester) async {
    await tester.pumpWidget(mapWidget());
    await tester.pump();
    map.send(const LoadingFailed('no connection'));
    map.send(const LoadingFailed('no connection'));
    map.send(const RenderError('bad layer'));
    expect(errors.map((e) => e.runtimeType), [
      MapigradeLoadException,
      MapigradeRenderException,
    ]);
  });

  testWidgets('a map that can\'t be created reports one create exception '
      'and builds its children', (tester) async {
    debugCreateMapigradeMap = ({
      required pixelRatio,
      required httpHeaders,
      required defaultUserAgent,
      required initialCamera,
      required limits,
      required terrainDrapeMemoryLimitBytes,
    }) async => throw const MapTextureException('not supported');
    await tester.pumpWidget(mapWidget(children: [const Text('child')]));
    await tester.pump();
    await tester.pump();
    expect(errors.single, isA<MapigradeCreateException>());
    expect(find.text('child'), findsOneWidget);
  });

  testWidgets('the default User-Agent is passed to the map', (tester) async {
    await tester.pumpWidget(mapWidget(defaultUserAgent: 'ExampleApp/1.2'));
    await tester.pump();
    expect(userAgents, ['ExampleApp/1.2']);
  });

  testWidgets('no default User-Agent is passed as null', (tester) async {
    await tester.pumpWidget(mapWidget());
    await tester.pump();
    expect(userAgents, [null]);
  });

  final throwsForDefaultUserAgent = isA<ArgumentError>().having(
    (e) => e.name,
    'name',
    'defaultUserAgent',
  );

  testWidgets('an invalid default User-Agent throws when the widget is '
      'inserted, and no map is created', (tester) async {
    for (final value in ['', 'Caf\u00e9/1.0', 'ExampleApp\n']) {
      await tester.pumpWidget(mapWidget(defaultUserAgent: value));
      expect(tester.takeException(), throwsForDefaultUserAgent);
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
    }
    expect(creations, isEmpty);
  });

  testWidgets('an invalid default User-Agent throws when the widget is '
      'rebuilt', (tester) async {
    await tester.pumpWidget(mapWidget(defaultUserAgent: 'ExampleApp/1.2'));
    await tester.pump();
    await tester.pumpWidget(mapWidget(defaultUserAgent: ' '));
    expect(tester.takeException(), throwsForDefaultUserAgent);
    expect(creations, hasLength(1));
  });

  testWidgets('a different default User-Agent creates no other map', (
    tester,
  ) async {
    await tester.pumpWidget(mapWidget(defaultUserAgent: 'ExampleApp/1.2'));
    await tester.pump();
    await tester.pumpWidget(mapWidget(defaultUserAgent: 'ExampleApp/1.3'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(userAgents, ['ExampleApp/1.2']);
  });

  group('terrain drape memory limit', () {
    testWidgets('the map is created with 256 MiB by default', (tester) async {
      await tester.pumpWidget(mapWidget());
      await tester.pump();
      expect(drapeLimits, [268435456]);
    });

    testWidgets('null creates the map without a limit', (tester) async {
      await tester.pumpWidget(
        mapWidget(
          experimental: const ExperimentalMapOptions(
            terrainDrapeMemoryLimitBytes: null,
          ),
        ),
      );
      await tester.pump();
      expect(drapeLimits, [null]);
    });

    testWidgets('options changed on a map in the tree create no other map', (
      tester,
    ) async {
      await tester.pumpWidget(mapWidget());
      await tester.pump();
      await tester.pumpWidget(
        mapWidget(
          experimental: const ExperimentalMapOptions(
            terrainDrapeMemoryLimitBytes: null,
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(drapeLimits, [268435456]);
    });

    testWidgets('a new key creates a map with the new options', (tester) async {
      await tester.pumpWidget(mapWidget(key: const ValueKey(1)));
      await tester.pump();
      await tester.pumpWidget(
        mapWidget(
          key: const ValueKey(2),
          experimental: const ExperimentalMapOptions(
            terrainDrapeMemoryLimitBytes: null,
          ),
        ),
      );
      await tester.pump();
      expect(drapeLimits, [268435456, null]);
    });

    final throwsForLimit = isA<ArgumentError>().having(
      (e) => e.name,
      'name',
      'terrainDrapeMemoryLimitBytes',
    );
    const negative = ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: -1);

    testWidgets('a negative limit throws when the widget is inserted, and no '
        'map is created', (tester) async {
      await tester.pumpWidget(mapWidget(experimental: negative));
      expect(tester.takeException(), throwsForLimit);
      await tester.pump();
      expect(creations, isEmpty);
    });

    testWidgets('a negative limit throws when the widget is rebuilt', (
      tester,
    ) async {
      await tester.pumpWidget(mapWidget());
      await tester.pump();
      await tester.pumpWidget(mapWidget(experimental: negative));
      expect(tester.takeException(), throwsForLimit);
      expect(creations, hasLength(1));
    });
  });

  testWidgets('new limits are sent to the map', (tester) async {
    await tester.pumpWidget(mapWidget());
    await tester.pump();
    final limits = CameraLimits(
      maxPitch: 30,
      bounds: GeoBounds(const LatLng(1, 2), const LatLng(3, 4)),
    );
    await tester.pumpWidget(mapWidget(limits: limits));
    final sent = map.limits.single;
    expect(sent.maxPitch, 30);
    expect(sent.hasBounds, isTrue);
    expect((sent.south, sent.west, sent.north, sent.east), (1, 2, 3, 4));
  });

  testWidgets('the camera controller commands the map and reads the '
      'displayed frame', (tester) async {
    final cameraController = MapigradeCameraController();
    await tester.pumpWidget(mapWidget(cameraController: cameraController));
    expect(cameraController.camera.pitch, 45);
    await tester.pump();
    final jump = cameraController.jumpTo(const MapigradeCamera(zoom: 12));
    map.send(CameraTransitionEnded(map.commands.single.$1, 0));
    expect(await jump, CameraTransitionOutcome.completed);
    map.finish(frame(pitch: 30));
    await tester.pump();
    expect(cameraController.camera.pitch, 30);
    await tester.pumpWidget(app(const SizedBox()));
    expect(() => cameraController.camera, throwsStateError);
  });

  group('controller claims (api-conventions D350)', () {
    Widget twoMaps({
      MapigradeController? controller,
      MapigradeCameraController? cameraController,
    }) => app(
      Column(
        children: [
          for (var i = 0; i < 2; i++)
            Expanded(
              child: MapigradeMap(
                style: const StyleSource.url('https://example.com/style.json'),
                initialCamera: initial,
                onError: errors.add,
                controller: controller,
                cameraController: cameraController,
              ),
            ),
        ],
      ),
    );

    testWidgets('a controller given to two maps makes the second throw', (
      tester,
    ) async {
      await tester.pumpWidget(twoMaps(controller: MapigradeController()));
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(
        tester.takeException(),
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('MapigradeController'),
        ),
      );
    });

    testWidgets('a camera controller given to two maps makes the second '
        'throw', (tester) async {
      await tester.pumpWidget(
        twoMaps(cameraController: MapigradeCameraController()),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(
        tester.takeException(),
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('MapigradeCameraController'),
        ),
      );
    });

    testWidgets('controllers move to a new map in one rebuild', (tester) async {
      debugCreateMapigradeMap = ({
        required pixelRatio,
        required httpHeaders,
        required defaultUserAgent,
        required initialCamera,
        required limits,
        required terrainDrapeMemoryLimitBytes,
      }) async => FakeMapController();
      final controller = MapigradeController();
      final cameraController = MapigradeCameraController();
      Widget keyed(Key key) => KeyedSubtree(
        key: key,
        child: mapWidget(
          controller: controller,
          cameraController: cameraController,
        ),
      );
      await tester.pumpWidget(keyed(const Key('a')));
      await tester.pump();
      await tester.pumpWidget(keyed(const Key('b')));
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(cameraController.camera.pitch, 45);
      await controller.queryRenderedFeatures(Offset.zero);
    });

    testWidgets('a map moved with a GlobalKey keeps its pending camera '
        'commands', (tester) async {
      final cameraController = MapigradeCameraController();
      final key = GlobalKey();
      Widget placed({required bool wrapped}) {
        final mapigradeMap = MapigradeMap(
          key: key,
          style: const StyleSource.url('https://example.com/style.json'),
          initialCamera: initial,
          onError: errors.add,
          cameraController: cameraController,
        );
        return app(
          wrapped ? SizedBox.expand(child: mapigradeMap) : mapigradeMap,
        );
      }

      await tester.pumpWidget(placed(wrapped: false));
      await tester.pump();
      final jump = cameraController.jumpTo(const MapigradeCamera(zoom: 12));
      await tester.pumpWidget(placed(wrapped: true));
      expect(tester.takeException(), isNull);
      map.send(CameraTransitionEnded(map.commands.single.$1, 0));
      expect(await jump, CameraTransitionOutcome.completed);
    });
  });

  testWidgets('children read the displayed frame', (tester) async {
    final seen = <MapigradeFrame?>[];
    await tester.pumpWidget(
      mapWidget(
        children: [
          Builder(
            builder: (context) {
              seen.add(MapigradeFrame.maybeOf(context));
              return const SizedBox();
            },
          ),
        ],
      ),
    );
    await tester.pump();
    expect(seen.last, isNull);
    map.finish(frame());
    await tester.pump();
    final displayed = seen.last!;
    expect(displayed.camera.pitch, 45);
    expect(displayed.size, const Size(400, 600));
    final center = displayed.project(const LatLng(48.2, 16.37))!;
    expect(center.dx, closeTo(200, 1e-6));
  });

  testWidgets('a polyline layer in the children gives the map its polylines', (
    tester,
  ) async {
    await tester.pumpWidget(
      mapWidget(
        children: [
          MapigradePolylineLayer(
            polylines: [
              MapigradePolyline(
                points: const [LatLng(48.2, 16.37), LatLng(48.21, 16.38)],
              ),
            ],
          ),
        ],
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(map.overlayCallsOf('set_layers'), isNotEmpty);
    expect(map.overlayCallsOf('set_source'), isNotEmpty);
  });

  testWidgets('a feature query converts its square with the displayed frame', (
    tester,
  ) async {
    final controller = MapigradeController();
    await tester.pumpWidget(mapWidget(controller: controller));
    await tester.pump();
    map.finish(frame());
    await tester.pump();
    map.queryResult = [
      {
        'feature': {
          'type': 'Feature',
          'id': 7,
          'geometry': null,
          'properties': <String, Object?>{},
        },
        'source': 'roads',
        'sourceLayer': null,
        'state': <String, Object?>{},
      },
    ];
    final features = await controller.queryRenderedFeatures(
      const Offset(200, 400),
      radius: 4,
    );
    expect(features.single.id, 7);
    final corners = map.queries.single;
    final displayed = tester
        .state<MapigradeMapState>(find.byType(MapigradeMap))
        .displayedFrame!;
    for (final (i, position) in [
      const Offset(196, 396),
      const Offset(204, 396),
      const Offset(204, 404),
      const Offset(196, 404),
    ].indexed) {
      expect(corners[i], displayed.worldOf(position));
    }
  });

  testWidgets('the controller reports the attribution, and a listener that '
      'rebuilds survives the map\'s removal', (tester) async {
    final controller = MapigradeController();
    map.attributionTexts.value = ['<a href="https://a.example">A</a>'];
    Widget tree(bool withMap) => app(
      Column(
        children: [
          ValueListenableBuilder(
            valueListenable: controller.attribution,
            builder: (_, entries, _) => Text(
              entries.map((e) => e.text).join(','),
              textDirection: TextDirection.ltr,
            ),
          ),
          if (withMap)
            Expanded(
              child: MapigradeMap(
                style: const StyleSource.url('https://example.com/style.json'),
                initialCamera: initial,
                controller: controller,
              ),
            ),
        ],
      ),
    );
    await tester.pumpWidget(tree(true));
    await tester.pump();
    await tester.pump();
    expect(find.text('A'), findsOneWidget);
    expect(
      controller.attribution.value.single.link,
      Uri.parse('https://a.example'),
    );

    await tester.pumpWidget(tree(false));
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(controller.attribution.value, isEmpty);
    expect(find.text('A'), findsNothing);
  });
}
