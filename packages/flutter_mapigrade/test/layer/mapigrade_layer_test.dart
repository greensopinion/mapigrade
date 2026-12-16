// Widget tests for the public layer (design D66 of the public-api change, D86
// of unsupported-architectures, D111 of layer-metrics, D127 of
// layer-children-alignment).
// ignore_for_file: implementation_imports
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:mapigrade/experimental.dart';
import 'package:mapigrade/src/http_header_rule.dart';
import 'package:mapigrade/src/style_source.dart';
import 'package:flutter_mapigrade/src/layer/layer_alignment.dart';
import 'package:mapigrade/src/mapigrade_exception.dart';
import 'package:mapigrade/src/mapigrade_metrics.dart';
import 'package:flutter_mapigrade/src/layer/mapigrade_layer.dart';
import 'package:flutter_mapigrade/src/layer/map_texture_layer.dart';
import 'package:mapigrade/src/texture/native_library.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

const _markerKey = Key('marker');

void main() {
  tearDown(() => nativeLibraryAvailableOverride = null);

  testWidgets('builds a copy-free MapTextureLayer with the same values', (
    tester,
  ) async {
    void onStyleLoaded() {}
    void onError(MapigradeException exception) {}
    final httpHeaders = [
      HttpHeaderRule(url: 'https://a.example.com/**', headers: {'X-Key': 'k'}),
    ];
    // With an empty size the layer doesn't create its map, which needs the
    // native library (see the comment in MapTextureLayer.didChangeDependencies).
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size.zero),
        child: MapigradeLayer(
          style: StyleSource.url('https://example.com/style.json'),
          alignment: LayerAlignment.none,
          httpHeaders: httpHeaders,
          defaultUserAgent: 'ExampleApp/1.2',
          onStyleLoaded: onStyleLoaded,
          onError: onError,
        ),
      ),
    );

    final layer = tester.widget<MapTextureLayer>(find.byType(MapTextureLayer));
    expect(
      layer.style,
      const StyleSource.url('https://example.com/style.json'),
    );
    expect(layer.alignment, LayerAlignment.none);
    expect(layer.httpHeaders, same(httpHeaders));
    expect(layer.defaultUserAgent, 'ExampleApp/1.2');
    expect(layer.onStyleLoaded, same(onStyleLoaded));
    expect(layer.onError, same(onError));
    expect(layer.copyFree, isTrue);
    expect(layer.onController, isNull);
    expect(layer.createController, isNull);
  });

  testWidgets('throws an ArgumentError for a lead that isn\'t greater than '
      '0', (tester) async {
    for (final lead in [0.0, -1.0, double.nan]) {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size.zero),
          child: MapigradeLayer(
            style: StyleSource.url('https://example.com/style.json'),
            alignment: LayerAlignment.prediction(lead: lead),
          ),
        ),
      );
      expect(
        tester.takeException(),
        isA<ArgumentError>().having((e) => e.name, 'name', 'lead'),
        reason: '$lead',
      );
    }
  });

  testWidgets('throws an ArgumentError for an invalid defaultUserAgent when '
      'it is inserted and when it is rebuilt', (tester) async {
    Widget layer(String? userAgent) => MediaQuery(
      data: const MediaQueryData(size: Size.zero),
      child: MapigradeLayer(
        style: const StyleSource.url('https://example.com/style.json'),
        defaultUserAgent: userAgent,
      ),
    );
    final throwsForDefaultUserAgent = isA<ArgumentError>().having(
      (e) => e.name,
      'name',
      'defaultUserAgent',
    );
    for (final value in ['', ' \t', 'Caf\u00e9/1.0', 'ExampleApp\n']) {
      await tester.pumpWidget(layer(value));
      expect(
        tester.takeException(),
        throwsForDefaultUserAgent,
        reason: Uri.encodeComponent(value),
      );
      expect(find.byType(MapTextureLayer), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }

    await tester.pumpWidget(layer('ExampleApp/1.2'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(layer(''));
    expect(tester.takeException(), throwsForDefaultUserAgent);
  });

  testWidgets('passes the experimental options, and throws an ArgumentError '
      'for a negative terrain drape memory limit when it is inserted and when '
      'it is rebuilt', (tester) async {
    Widget layer(ExperimentalMapOptions experimental) => MediaQuery(
      data: const MediaQueryData(size: Size.zero),
      child: MapigradeLayer(
        style: const StyleSource.url('https://example.com/style.json'),
        experimental: experimental,
      ),
    );
    final throwsForLimit = isA<ArgumentError>().having(
      (e) => e.name,
      'name',
      'terrainDrapeMemoryLimitBytes',
    );
    const negative = ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: -1);

    await tester.pumpWidget(layer(negative));
    expect(tester.takeException(), throwsForLimit);
    expect(find.byType(MapTextureLayer), findsNothing);
    await tester.pumpWidget(const SizedBox());

    const none = ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null);
    await tester.pumpWidget(layer(none));
    expect(tester.takeException(), isNull);
    expect(
      tester.widget<MapTextureLayer>(find.byType(MapTextureLayer)).experimental,
      none,
    );
    await tester.pumpWidget(layer(negative));
    expect(tester.takeException(), throwsForLimit);
  });

  testWidgets('passes a style document, the default alignment and no rules', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(size: Size.zero),
        child: MapigradeLayer(style: StyleSource.json('{}')),
      ),
    );

    final layer = tester.widget<MapTextureLayer>(find.byType(MapTextureLayer));
    expect(layer.style, const StyleSource.json('{}'));
    expect(layer.alignment, const LayerAlignment.prediction());
    expect(layer.httpHeaders, isEmpty);
    expect(layer.defaultUserAgent, isNull);
    expect(layer.metrics, isNull);
  });

  testWidgets('passes children', (tester) async {
    final children = [const SizedBox(key: _markerKey)];
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size.zero),
        child: MapigradeLayer(
          style: StyleSource.json('{}'),
          children: children,
        ),
      ),
    );

    final layer = tester.widget<MapTextureLayer>(find.byType(MapTextureLayer));
    expect(layer.children, same(children));
    expect(layer.onChildCamera, isNull);
  });

  testWidgets('passes no children by default', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(size: Size.zero),
        child: MapigradeLayer(style: StyleSource.json('{}')),
      ),
    );

    final layer = tester.widget<MapTextureLayer>(find.byType(MapTextureLayer));
    expect(layer.children, isEmpty);
  });

  testWidgets('passes metrics', (tester) async {
    final metrics = MapigradeMetrics();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size.zero),
        child: MapigradeLayer(style: StyleSource.json('{}'), metrics: metrics),
      ),
    );

    final layer = tester.widget<MapTextureLayer>(find.byType(MapTextureLayer));
    expect(layer.metrics, same(metrics));
  });

  test('maximumCacheSizeBytes is 50 MiB until set', () {
    expect(MapigradeLayer.maximumCacheSizeBytes, 52428800);
  });

  test('a negative maximumCacheSizeBytes throws and is not stored', () {
    expect(
      () => MapigradeLayer.maximumCacheSizeBytes = -1,
      throwsArgumentError,
    );
    expect(MapigradeLayer.maximumCacheSizeBytes, 52428800);
  });

  test('isSupported reports whether the native library is available', () {
    nativeLibraryAvailableOverride = true;
    expect(MapigradeLayer.isSupported, isTrue);
    nativeLibraryAvailableOverride = false;
    expect(MapigradeLayer.isSupported, isFalse);
  });

  testWidgets('reports a creation failure without the native library', (
    tester,
  ) async {
    nativeLibraryAvailableOverride = false;
    final failures = <MapigradeException>[];
    final metrics = MapigradeMetrics();
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: FlutterMap(
            options: const MapOptions(
              initialCenter: LatLng(49.25, -123.1),
              initialZoom: 10,
            ),
            children: [
              MapigradeLayer(
                style: StyleSource.url('https://example.com/style.json'),
                onError: failures.add,
                metrics: metrics,
              ),
              const MarkerLayer(
                markers: [
                  Marker(
                    point: LatLng(49.25, -123.1),
                    child: SizedBox(key: _markerKey),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(failures, hasLength(1));
    expect(failures.single, isA<MapigradeCreateException>());
    expect(
      failures.single.message,
      contains('native library of mapigrade is not available'),
    );
    expect(find.byKey(_markerKey), findsOneWidget);
    expect(metrics.snapshot().renderedFrames, 0);
  });

  test('maximumCacheSizeBytes is stored without the native library', () {
    nativeLibraryAvailableOverride = false;
    addTearDown(() => MapigradeLayer.maximumCacheSizeBytes = 52428800);
    MapigradeLayer.maximumCacheSizeBytes = 1024;
    expect(MapigradeLayer.maximumCacheSizeBytes, 1024);
  });
}
