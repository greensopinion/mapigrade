// Widget tests of MapigradeStyleOverlay below a MapigradeMap whose map has no
// native code: the constructor's ID checks, the errors that Flutter reports,
// images (design D337 of the add-style-overlay change) and the failures that
// the map reports (D341).
import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/map/mapigrade_map.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';

import '../map/fake_map_controller.dart';

const _data = <String, Object?>{'type': 'FeatureCollection', 'features': []};

Map<String, Object?> _line(String id, {String source = 'route'}) => {
  'id': id,
  'type': 'line',
  'source': source,
};

MapigradeStyleOverlay _route({Key? key}) => MapigradeStyleOverlay(
  key: key,
  sources: const {'route': OverlaySource.geoJsonMap(_data)},
  layers: [_line('route-line')],
);

/// Provides an image that a test completes or fails.
class _TestImage extends ImageProvider<_TestImage> {
  _TestImage(this.scale);

  final double scale;
  final completer = Completer<ImageInfo>();

  @override
  Future<_TestImage> obtainKey(ImageConfiguration configuration) =>
      Future.value(this);

  @override
  ImageStreamCompleter loadImage(_TestImage key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(completer.future);
}

void main() {
  late FakeMapController map;
  late List<MapigradeException> errors;

  setUp(() {
    map = FakeMapController();
    errors = [];
    debugCreateMapigradeMap = ({
      required pixelRatio,
      required httpHeaders,
      required defaultUserAgent,
      required initialCamera,
      required limits,
      required terrainDrapeMemoryLimitBytes,
    }) async => map;
  });
  tearDown(() => debugCreateMapigradeMap = null);

  Widget app(List<Widget> children, {double devicePixelRatio = 1}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(
            size: const Size(400, 600),
            devicePixelRatio: devicePixelRatio,
          ),
          child: MapigradeMap(
            style: const StyleSource.url('https://example.com/style.json'),
            initialCamera: const MapigradeCamera(
              center: LatLng(48.2, 16.37),
              zoom: 14,
            ),
            onError: errors.add,
            children: children,
          ),
        ),
      );

  Future<void> pump(WidgetTester tester, Widget widget) async {
    await tester.pumpWidget(widget);
    await tester.pump();
    await tester.pump();
  }

  group('the constructor', () {
    Matcher argumentError(String name, String message) => throwsA(
      isA<ArgumentError>()
          .having((e) => e.name, 'name', name)
          .having((e) => e.message, 'message', contains(message)),
    );

    test('throws for an empty ID', () {
      expect(
        () => MapigradeStyleOverlay(
          sources: const {'': OverlaySource.geoJsonMap(_data)},
        ),
        argumentError('sources', 'must not be empty'),
      );
      expect(
        () => MapigradeStyleOverlay(layers: [_line('a'), _line('')]),
        argumentError('layers[1]', 'must not be empty'),
      );
      expect(
        () => MapigradeStyleOverlay(
          images: {'': OverlayStyleImage(_TestImage(1))},
        ),
        argumentError('images', 'must not be empty'),
      );
    });

    test('throws for an ID with the reserved prefix, and names it', () {
      expect(
        () => MapigradeStyleOverlay(
          sources: const {'mapigrade-a': OverlaySource.geoJsonMap(_data)},
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.invalidValue, 'invalidValue', 'mapigrade-a')
              .having((e) => e.message, 'message', contains('"mapigrade-"')),
        ),
      );
      expect(
        () => MapigradeStyleOverlay(layers: [_line('mapigrade-overlay-1-0')]),
        argumentError('layers[0]', '"mapigrade-"'),
      );
      expect(
        () => MapigradeStyleOverlay(
          images: {'mapigrade-pin': OverlayStyleImage(_TestImage(1))},
        ),
        argumentError('images', '"mapigrade-"'),
      );
    });

    test('throws for two layers with the same ID', () {
      expect(
        () =>
            MapigradeStyleOverlay(layers: [_line('a'), _line('b'), _line('a')]),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'layers[2]')
              .having((e) => e.invalidValue, 'invalidValue', 'a'),
        ),
      );
    });

    test('throws for a layer without an id that is a String', () {
      expect(
        () => MapigradeStyleOverlay(
          layers: const [
            {'type': 'line', 'source': 'route'},
          ],
        ),
        argumentError('layers[0]', 'needs an "id"'),
      );
      expect(
        () => MapigradeStyleOverlay(
          layers: const [
            {'id': 7, 'type': 'line', 'source': 'route'},
          ],
        ),
        argumentError('layers[0]', 'needs an "id"'),
      );
    });

    test('takes a source and a layer with the same ID', () {
      MapigradeStyleOverlay(
        sources: const {'route': OverlaySource.geoJsonMap(_data)},
        layers: [_line('route')],
      );
    });
  });

  group('in the tree', () {
    testWidgets('gives the map its sources and layers with their IDs', (
      tester,
    ) async {
      await pump(tester, app([_route()]));
      expect(map.overlayLog, ['set_source 1 route', 'set_layers 1']);
      expect(errors, isEmpty);

      await pump(tester, app([_route()]));
      expect(map.overlayLog, hasLength(2));

      await pump(tester, app(const []));
      expect(map.overlayLog.last, 'remove 1');
    });

    testWidgets('throws a StateError outside a map widget', (tester) async {
      await tester.pumpWidget(_route());
      expect(
        tester.takeException(),
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('must be below a map widget'),
        ),
      );
    });

    testWidgets('throws a JsonUnsupportedObjectError for a value that is '
        'not JSON', (tester) async {
      await tester.pumpWidget(
        app([
          MapigradeStyleOverlay(
            layers: [
              {'id': 'a', 'type': 'line', 'minzoom': DateTime(2026)},
            ],
          ),
        ]),
      );
      expect(tester.takeException(), isA<JsonUnsupportedObjectError>());
      await pump(tester, app(const []));
      expect(map.overlayLog, isEmpty);
    });

    testWidgets('a second style overlay with an ID of the first throws a '
        'StateError that names the ID, and the map gets only the first', (
      tester,
    ) async {
      await tester.pumpWidget(
        app([
          _route(),
          MapigradeStyleOverlay(
            sources: const {'stops': OverlaySource.geoJsonMap(_data)},
            layers: [_line('route-line', source: 'stops')],
          ),
        ]),
      );
      expect(tester.takeException(), isNull);
      await tester.pump();
      expect(
        tester.takeException(),
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('the layer ID "route-line"'),
        ),
      );
      await tester.pump();
      expect(map.overlayLog, ['set_source 1 route', 'set_layers 1']);

      // A rebuild without the shared ID ends the error.
      await pump(
        tester,
        app([
          _route(),
          MapigradeStyleOverlay(
            sources: const {'stops': OverlaySource.geoJsonMap(_data)},
            layers: [_line('stops-line', source: 'stops')],
          ),
        ]),
      );
      expect(tester.takeException(), isNull);
      expect(map.overlayLog.sublist(2), ['set_source 2 stops', 'set_layers 2']);
    });

    testWidgets('a style overlay replaced in one frame by another with the '
        'same IDs does not throw', (tester) async {
      // Keyed siblings: Flutter inserts the new one before it deactivates
      // the old one.
      await pump(tester, app([_route(key: const ValueKey('a'))]));
      await pump(tester, app([_route(key: const ValueKey('b'))]));
      expect(tester.takeException(), isNull);
      expect(map.overlayLog.sublist(2), [
        'remove 1',
        'set_source 2 route',
        'set_layers 2',
      ]);

      // A single child of another type: Flutter deactivates the old one
      // first.
      await pump(tester, app([_route()]));
      map.overlayLog.clear();
      await pump(
        tester,
        app([Padding(padding: EdgeInsets.zero, child: _route())]),
      );
      expect(tester.takeException(), isNull);
      expect(map.overlayLog, [
        'set_source 4 route',
        'set_layers 4',
        'remove 3',
      ]);
    });

    testWidgets('a style overlay moved with a GlobalKey keeps its IDs', (
      tester,
    ) async {
      final key = GlobalKey();
      await pump(tester, app([_route(key: key)]));
      await pump(
        tester,
        app([
          const SizedBox(),
          Padding(
            padding: EdgeInsets.zero,
            child: _route(key: key),
          ),
        ]),
      );
      expect(tester.takeException(), isNull);
      expect(map.overlayLog, [
        'set_source 1 route',
        'set_layers 1',
        'set_layers 1',
      ]);
      expect(map.overlayCalls.last.child, 1);
    });
  });

  group('images (D337)', () {
    Future<ui.Image> image(WidgetTester tester) async =>
        (await tester.runAsync(() => createTestImage(width: 4, height: 2)))!;

    Widget withImage(
      _TestImage provider, {
      bool sdf = false,
      double ratio = 1,
    }) => app([
      MapigradeStyleOverlay(
        images: {'pin': OverlayStyleImage(provider, sdf: sdf)},
      ),
    ], devicePixelRatio: ratio);

    Future<void> complete(
      WidgetTester tester,
      _TestImage provider,
      ui.Image image,
    ) async {
      await tester.runAsync(() async {
        provider.completer.complete(
          ImageInfo(image: image.clone(), scale: provider.scale),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
    }

    testWidgets('gives the map the pixels, the size, the scale and sdf once '
        'the image has loaded', (tester) async {
      final pixels = await image(tester);
      final provider = _TestImage(2);
      await pump(tester, withImage(provider, sdf: true));
      expect(map.overlayCallsOf('set_image'), isEmpty);
      expect(map.overlayLog, ['set_layers 1']);

      await complete(tester, provider, pixels);
      final call = map.overlayCallsOf('set_image').single;
      expect(call.id, 'pin');
      expect(
        (call.width, call.height, call.pixelRatio, call.sdf),
        (4, 2, 2.0, true),
      );
      expect(call.data, hasLength(4 * 2 * 4));
      expect(errors, isEmpty);
    });

    testWidgets('resolves the image with the configuration of its position '
        'in the tree', (tester) async {
      ImageConfiguration? seen;
      final provider = _ConfigurationImage((c) => seen = c);
      await pump(
        tester,
        app([
          MapigradeStyleOverlay(images: {'pin': OverlayStyleImage(provider)}),
        ], devicePixelRatio: 3),
      );
      expect(seen?.devicePixelRatio, 3);
    });

    testWidgets('a rebuild with an equal image does not load it again, and '
        'a changed sdf does', (tester) async {
      final pixels = await image(tester);
      final provider = _TestImage(1);
      await pump(tester, withImage(provider));
      await complete(tester, provider, pixels);
      await pump(tester, withImage(provider));
      expect(map.overlayCallsOf('set_image'), hasLength(1));

      await pump(tester, withImage(provider, sdf: true));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(map.overlayCallsOf('set_image'), hasLength(2));
      expect(map.overlayCallsOf('set_image').last.sdf, isTrue);
      expect(map.overlayCallsOf('remove_image'), isEmpty);
    });

    testWidgets('an image that the style overlay no longer has is removed', (
      tester,
    ) async {
      final pixels = await image(tester);
      final provider = _TestImage(1);
      await pump(tester, withImage(provider));
      await complete(tester, provider, pixels);

      await pump(tester, app([MapigradeStyleOverlay()]));
      expect(map.overlayLog.last, 'remove_image 1 pin');
    });

    testWidgets('an image that fails to load is reported as a load '
        'exception that names its ID', (tester) async {
      final provider = _TestImage(1);
      await pump(tester, withImage(provider));
      await tester.runAsync(() async {
        provider.completer.completeError(StateError('no such asset'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();

      expect(errors, hasLength(1));
      expect(errors.single, isA<MapigradeLoadException>());
      expect(
        errors.single.message,
        allOf(contains('"pin"'), contains('no such asset')),
      );
      expect(map.overlayCallsOf('set_image'), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  group('failures of the map (D341)', () {
    testWidgets('each overlay failure is reported as a '
        'MapigradeOverlayException', (tester) async {
      await pump(tester, app([_route()]));
      for (var status = 0; status < 4; status++) {
        map.send(OverlayFailed(status, 'water', 'message $status'));
      }
      expect(errors, const [
        MapigradeOverlayException(
          MapigradeOverlayFailure.idConflict,
          'water',
          'message 0',
        ),
        MapigradeOverlayException(
          MapigradeOverlayFailure.sourceMissing,
          'water',
          'message 1',
        ),
        MapigradeOverlayException(
          MapigradeOverlayFailure.anchorMissing,
          'water',
          'message 2',
        ),
        MapigradeOverlayException(
          MapigradeOverlayFailure.rejected,
          'water',
          'message 3',
        ),
      ]);
    });

    testWidgets('a missing source that a style overlay of the map has is '
        'not reported', (tester) async {
      await pump(tester, app([_route()]));
      map.send(const OverlayFailed(1, 'route', 'missing'));
      expect(errors, isEmpty);
    });
  });
}

/// Calls [onResolve] with the configuration that it is resolved with, and
/// never loads.
class _ConfigurationImage extends ImageProvider<_ConfigurationImage> {
  _ConfigurationImage(this.onResolve);

  final void Function(ImageConfiguration configuration) onResolve;

  @override
  Future<_ConfigurationImage> obtainKey(ImageConfiguration configuration) {
    onResolve(configuration);
    return Future.value(this);
  }

  @override
  ImageStreamCompleter loadImage(
    _ConfigurationImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(Completer<ImageInfo>().future);
}
