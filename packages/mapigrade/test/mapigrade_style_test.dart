// Unit tests of MapigradeStyle on a fake map controller, and of the mapping of
// the FFI's mln_status to style failures.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/mapigrade_controller.dart';
import 'package:mapigrade/src/mapigrade_exception.dart';
import 'package:mapigrade/src/overlay_host.dart';
import 'package:mapigrade/src/overlay_placement.dart';
import 'package:mapigrade/src/style_overlay/overlay_source.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';

import 'map/fake_map_controller.dart';

/// A controller attached to a widget state whose map is [map].
MapigradeController attached(FakeMapController map) {
  final controller = MapigradeController();
  final owner = Object();
  bindControllerWithWorld(
    controller,
    owner,
    (_) => null,
    onConflict: (_) {},
    overlays: OverlayHost(report: (_) {}),
  );
  setControllerMap(controller, owner, map);
  return controller;
}

Matcher styleFailure(MapigradeStyleFailure failure, String message) => throwsA(
  isA<MapigradeStyleException>()
      .having((e) => e.failure, 'failure', failure)
      .having((e) => e.message, 'message', message),
);

void main() {
  group('styleErrorOf', () {
    test('maps each documented status to its failure', () {
      expect(
        styleErrorOf(-2, 'm'),
        const MapigradeStyleException(
          MapigradeStyleFailure.styleNotLoaded,
          'm',
        ),
      );
      expect(
        styleErrorOf(-1, 'm'),
        const MapigradeStyleException(MapigradeStyleFailure.invalidValue, 'm'),
      );
      expect(
        styleErrorOf(-4, 'm'),
        const MapigradeStyleException(MapigradeStyleFailure.unsupported, 'm'),
      );
      expect(
        styleErrorOf(-10, 'm'),
        const MapigradeStyleException(MapigradeStyleFailure.notFound, 'm'),
      );
    });

    test('maps another status to a StateError that names it', () {
      final error = styleErrorOf(-5, 'native error');
      expect(error, isA<StateError>());
      expect((error as StateError).message, contains('-5'));
    });
  });

  test('MapigradeStyleException is equal by failure and message', () {
    var message = 'm';
    expect(
      MapigradeStyleException(MapigradeStyleFailure.notFound, message),
      const MapigradeStyleException(MapigradeStyleFailure.notFound, 'm'),
    );
    expect(
      const MapigradeStyleException(MapigradeStyleFailure.notFound, 'm'),
      isNot(
        const MapigradeStyleException(MapigradeStyleFailure.unsupported, 'm'),
      ),
    );
    expect(
      const MapigradeStyleException(MapigradeStyleFailure.notFound, 'm'),
      isA<MapigradeException>(),
    );
  });

  group('MapigradeStyle', () {
    late FakeMapController map;
    late MapigradeController controller;

    setUp(() {
      map = FakeMapController();
      controller = attached(map);
    });

    test('every controller has one style', () {
      expect(identical(controller.style, controller.style), isTrue);
    });

    test('setters pass the target, layer ID, name and JSON value', () async {
      await controller.style.setRootProperty('terrain', {
        'source': 'dem',
        'exaggeration': 2,
      });
      await controller.style.setLayerProperty('water', 'visibility', 'none');
      await controller.style.setGlobalStateProperty('theme', null);
      expect(map.styleCalls, [
        (
          StyleTarget.root,
          null,
          'terrain',
          '{"source":"dem","exaggeration":2}',
        ),
        (StyleTarget.layer, 'water', 'visibility', '"none"'),
        (StyleTarget.globalState, null, 'theme', 'null'),
      ]);
    });

    test('getters complete with the decoded value', () async {
      map.onStyleCall = (target, layerId, name) async => switch (target) {
        StyleTarget.root => {'exaggeration': 2},
        StyleTarget.layer => 'none',
        StyleTarget.globalState => {'theme': 'dark'},
      };
      expect(await controller.style.rootProperty('terrain'), {
        'exaggeration': 2,
      });
      expect(
        await controller.style.layerProperty('water', 'visibility'),
        'none',
      );
      expect(await controller.style.globalState(), {'theme': 'dark'});
      expect(map.styleCalls, [
        (StyleTarget.root, null, 'terrain', null),
        (StyleTarget.layer, 'water', 'visibility', null),
        (StyleTarget.globalState, null, null, null),
      ]);
    });

    test('globalState completes with an empty map without a value', () async {
      expect(await controller.style.globalState(), isEmpty);
    });

    test('a rejected call completes with a MapigradeStyleException', () async {
      map.onStyleCall = (_, _, _) =>
          Future.error(const MapTextureStyleException(-10, "no layer 'x'"));
      await expectLater(
        controller.style.setLayerProperty('x', 'visibility', 'none'),
        styleFailure(MapigradeStyleFailure.notFound, "no layer 'x'"),
      );
    });

    test('an undocumented status completes with a StateError', () async {
      map.onStyleCall = (_, _, _) =>
          Future.error(const MapTextureStyleException(-5, 'native error'));
      await expectLater(
        controller.style.rootProperty('terrain'),
        throwsA(isA<StateError>()),
      );
    });

    test('a map disposed during a call completes it with a StateError', () {
      map.onStyleCall = (_, _, _) =>
          Future.error(StateError('the map was disposed'));
      expect(
        controller.style.setRootProperty('terrain', null),
        throwsA(isA<StateError>()),
      );
    });

    test('invalid arguments complete the Future with an ArgumentError, '
        'without a call to the map', () async {
      final style = controller.style;
      await expectLater(style.setRootProperty('', 1), throwsArgumentError);
      await expectLater(style.rootProperty(''), throwsArgumentError);
      await expectLater(
        style.setLayerProperty('', 'a', 1),
        throwsArgumentError,
      );
      await expectLater(
        style.setLayerProperty('water', '', 1),
        throwsArgumentError,
      );
      await expectLater(style.layerProperty('', 'a'), throwsArgumentError);
      await expectLater(style.layerProperty('water', ''), throwsArgumentError);
      await expectLater(
        style.setGlobalStateProperty('', 1),
        throwsArgumentError,
      );
      await expectLater(
        style.setRootProperty('terrain', DateTime(2026)),
        throwsArgumentError,
      );
      await expectLater(
        style.setLayerProperty('water', 'filter', [double.nan]),
        throwsArgumentError,
      );
      await expectLater(
        style.setLayerProperty('mapigrade-polyline-1-0', 'visibility', 1),
        throwsArgumentError,
      );
      expect(map.styleCalls, isEmpty);
    });

    test('setLayerProperty completes with an ArgumentError for a layer of an '
        'overlay, and layerProperty reads it', () async {
      final map = FakeMapController();
      final host = OverlayHost(report: (_) {});
      final controller = MapigradeController();
      final owner = Object();
      bindControllerWithWorld(
        controller,
        owner,
        (_) => null,
        onConflict: (_) {},
        overlays: host,
      );
      setControllerMap(controller, owner, map);
      host
          .register(childIndex: 0)
          .update(
            sources: {'route': OverlaySource.geoJsonText('{}')},
            layers: [
              {'id': 'route-line', 'type': 'line', 'source': 'route'},
            ],
            placement: const OverlayPlacement.belowLabels(),
          );
      final overlayError = throwsA(
        isA<ArgumentError>().having(
          (e) => e.message,
          'message',
          contains('belongs to an overlay'),
        ),
      );

      await expectLater(
        controller.style.setLayerProperty('route-line', 'line-width', 2),
        overlayError,
      );
      await expectLater(
        controller.style.setLayerProperty(
          'mapigrade-polyline-1-0',
          'line-width',
          2,
        ),
        overlayError,
      );
      expect(map.styleCalls, isEmpty);

      map.onStyleCall = (_, _, _) async => 4;
      expect(
        await controller.style.layerProperty('route-line', 'line-width'),
        4,
      );
      expect(map.styleCalls, [
        (StyleTarget.layer, 'route-line', 'line-width', null),
      ]);
    });
  });

  group('a detached controller', () {
    test('completes style calls with a StateError', () async {
      final style = MapigradeController().style;
      await expectLater(
        style.setRootProperty('terrain', null),
        throwsA(isA<StateError>()),
      );
      await expectLater(style.globalState(), throwsA(isA<StateError>()));
    });

    test('completes style calls with a StateError after release', () async {
      final map = FakeMapController();
      final controller = MapigradeController();
      final owner = Object();
      bindControllerWithWorld(
        controller,
        owner,
        (_) => null,
        onConflict: (_) {},
        overlays: OverlayHost(report: (_) {}),
      );
      setControllerMap(controller, owner, map);
      releaseController(controller, owner);
      await expectLater(
        controller.style.layerProperty('water', 'visibility'),
        throwsA(isA<StateError>()),
      );
      expect(map.styleCalls, isEmpty);
    });

    test(
      'completes style calls with a StateError for a disposed map',
      () async {
        final map = FakeMapController();
        final controller = attached(map);
        map.dispose();
        await expectLater(
          controller.style.rootProperty('terrain'),
          throwsA(isA<StateError>()),
        );
      },
    );
  });
}
