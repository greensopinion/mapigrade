// Overlays, feature state, queries, style properties and attribution of the
// web controller (add-web-map-features change).
@TestOn('browser')
library;

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/map_texture_controller_web.dart';

import 'web_test_support.dart';

const _center = LatLng(10, 20);
const _zoom = 10.0;

const _camera = NativeCamera(
  fields: 1 | 2,
  latitude: 10,
  longitude: 20,
  zoom: _zoom,
);

Map<String, Object?> _point(LatLng at, {Object? id, String name = 'poi'}) => {
  'type': 'Feature',
  'id': ?id,
  'properties': {'name': name},
  'geometry': {
    'type': 'Point',
    'coordinates': [at.longitude, at.latitude],
  },
};

String _collection(List<Map<String, Object?>> features) =>
    jsonEncode({'type': 'FeatureCollection', 'features': features});

/// A style with a GeoJSON source `base` of one point at [_center] with the ID
/// 7, a circle layer, a symbol layer, and a second source, each source with
/// its attribution.
String _style({String background = '#204060'}) => jsonEncode({
  'version': 8,
  'sources': {
    'base': {
      'type': 'geojson',
      'attribution': '© Base',
      'data': jsonDecode(_collection([_point(_center, id: 7)])),
    },
    'other': {
      'type': 'geojson',
      'attribution': '© Other',
      'data': jsonDecode(_collection([])),
    },
  },
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': background},
    },
    {
      'id': 'base-circles',
      'type': 'circle',
      'source': 'base',
      'paint': {
        'circle-radius': 8,
        'circle-color': [
          'case',
          [
            'boolean',
            ['feature-state', 'hi'],
            false,
          ],
          '#ff0000',
          '#00ff00',
        ],
      },
    },
    {
      'id': 'labels',
      'type': 'symbol',
      'source': 'other',
      'layout': {'icon-image': 'none'},
    },
  ],
});

/// The normalized Web Mercator point of [at].
Offset _world(LatLng at) {
  final lat = at.latitude * math.pi / 180;
  return Offset(
    (at.longitude + 180) / 360,
    (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2,
  );
}

/// The corners of a square of [pixels] logical pixels around [at] at
/// [_zoom].
List<Offset> _box(LatLng at, {double pixels = 20}) {
  final c = _world(at);
  final half = pixels / 2 / (512 * math.pow(2, _zoom));
  return [
    c + Offset(-half, -half),
    c + Offset(half, -half),
    c + Offset(half, half),
    c + Offset(-half, half),
  ];
}

Future<T> _await<T>(WidgetTester tester, Future<T> future) async {
  T? value;
  Object? error;
  var done = false;
  future.then(
    (v) {
      value = v;
      done = true;
    },
    onError: (Object e) {
      error = e;
      done = true;
    },
  );
  await pumpUntil(tester, () => done, reason: 'the call completed');
  if (error != null) throw error!;
  return value as T;
}

Future<(WebMapTextureController, List<MapEvent>)> _loadedMap(
  WidgetTester tester,
) async {
  final map = await createMap(
    tester,
    initialCamera: _camera,
    pixelRatio: 1,
  ) as WebMapTextureController;
  final events = recordEvents(map);
  map.loadStyleJson(_style());
  await pumpUntil(tester, () => events.any((e) => e is StyleLoaded));
  await pumpChosenFrame(tester, map);
  return (map, events);
}

Future<void> _reloadStyle(
  WidgetTester tester,
  MapTextureController map,
  List<MapEvent> events, {
  String background = '#406020',
}) async {
  final loads = events.whereType<StyleLoaded>().length;
  map.loadStyleJson(_style(background: background));
  await pumpUntil(
    tester,
    () => events.whereType<StyleLoaded>().length > loads,
    reason: 'style loaded again',
  );
}

Future<List<Map<String, Object?>>> _query(
  WidgetTester tester,
  MapTextureController map,
  LatLng at, {
  List<String>? layerIds,
}) => _await(tester, map.queryRenderedFeatures(_box(at), layerIds: layerIds));

/// Pumps until a query at [at] of [layerIds] satisfies [condition].
Future<List<Map<String, Object?>>> _queryUntil(
  WidgetTester tester,
  MapTextureController map,
  LatLng at,
  bool Function(List<Map<String, Object?>> features) condition, {
  List<String>? layerIds,
  String reason = 'query result',
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (true) {
    final features = await _query(tester, map, at, layerIds: layerIds);
    if (condition(features)) return features;
    if (DateTime.now().isAfter(deadline)) {
      fail('$reason not met: $features');
    }
    await pumpFor(tester, const Duration(milliseconds: 100));
  }
}

void _setPoints(
  MapTextureController map,
  List<LatLng> points, {
  int overlay = 1,
  String source = 'pts',
}) => map.setOverlaySource(
  overlay,
  source,
  sourceJson: jsonEncode({
    'type': 'geojson',
    'data': {'type': 'FeatureCollection', 'features': <Object>[]},
  }),
  geoJson: true,
  data: Uint8List.fromList(
    utf8.encode(_collection([for (final p in points) _point(p)])),
  ),
);

void _setCircles(
  MapTextureController map, {
  int overlay = 1,
  String source = 'pts',
  String layerId = 'pts-circles',
  int placementKind = 2,
}) => map.setOverlayLayers(
  overlay,
  layersJson: jsonEncode([
    {
      'id': layerId,
      'type': 'circle',
      'source': source,
      'paint': {'circle-radius': 10, 'circle-color': '#ffffff'},
    },
  ]),
  placementKind: placementKind,
  orderChild: 0,
  orderSeq: overlay,
);

void main() {
  setUpWebTests();

  const a = LatLng(10.05, 20.05);
  const b = LatLng(9.95, 19.95);

  testWidgets('calls are applied in the order of the calls (task 2.1)', (
    tester,
  ) async {
    final (map, _) = await _loadedMap(tester);
    final set1 = map.setStyleProperty(
      StyleTarget.layer,
      layerId: 'base-circles',
      name: 'circle-radius',
      valueJson: '5',
    );
    final set2 = map.setStyleProperty(
      StyleTarget.layer,
      layerId: 'base-circles',
      name: 'circle-radius',
      valueJson: '11',
    );
    final read = map.styleProperty(
      StyleTarget.layer,
      layerId: 'base-circles',
      name: 'circle-radius',
    );
    await _await(tester, Future.wait([set1, set2]));
    expect(await _await(tester, read), 11);
    map.dispose();
  });

  testWidgets('GeoJSON overlay on web', (tester) async {
    final (map, events) = await _loadedMap(tester);
    _setPoints(map, [a]);
    _setCircles(map);
    await _queryUntil(
      tester,
      map,
      a,
      (f) => f.any((e) => e['source'] == 'pts'),
      layerIds: ['pts-circles'],
      reason: 'the circle of the first data',
    );
    _setPoints(map, [b]);
    await _queryUntil(
      tester,
      map,
      b,
      (f) => f.any((e) => e['source'] == 'pts'),
      layerIds: ['pts-circles'],
      reason: 'the circle of the new data',
    );
    expect(await _query(tester, map, a, layerIds: ['pts-circles']), isEmpty);
    expect(map.overlaySourceAddsForTesting, 1);
    expect(events.whereType<OverlayFailed>(), isEmpty);
    expect(events.whereType<RenderError>(), isEmpty);
    map.dispose();
  });

  testWidgets('overlay failure on web', (tester) async {
    final (map, events) = await _loadedMap(tester);
    _setCircles(map, source: 'nothing');
    await pumpUntil(tester, () => events.any((e) => e is OverlayFailed));
    await pumpFor(tester, const Duration(milliseconds: 300));
    final failure = events.whereType<OverlayFailed>().single;
    expect(failure.failure, 1);
    expect(failure.id, 'nothing');
    map.dispose();
  });

  testWidgets('a layer that MapLibre rejects is reported once', (tester) async {
    final (map, events) = await _loadedMap(tester);
    map.setOverlayLayers(
      1,
      layersJson: jsonEncode([
        {'id': 'bad', 'type': 'no-such-type'},
      ]),
      placementKind: 2,
      orderChild: 0,
      orderSeq: 1,
    );
    await pumpUntil(tester, () => events.any((e) => e is OverlayFailed));
    await pumpFor(tester, const Duration(milliseconds: 300));
    final failure = events.whereType<OverlayFailed>().single;
    expect(failure.failure, 3);
    expect(failure.id, 'bad');
    map.dispose();
  });

  testWidgets('route below the labels on web', (tester) async {
    final (map, _) = await _loadedMap(tester);
    _setPoints(map, [a]);
    _setCircles(map, placementKind: 0);
    await pumpUntil(tester, () => map.overlaySourceAddsForTesting == 1);
    List<String>? layers;
    await pumpUntil(tester, () {
      map.styleLayerIdsForTesting().then((ids) => layers = ids);
      return layers?.contains('pts-circles') ?? false;
    });
    expect(layers, ['background', 'base-circles', 'pts-circles', 'labels']);
    map.dispose();
  });

  testWidgets('polyline kept across a style load on web', (tester) async {
    final (map, events) = await _loadedMap(tester);
    _setPoints(map, [a]);
    _setCircles(map);
    await _queryUntil(
      tester,
      map,
      a,
      (f) => f.isNotEmpty,
      layerIds: ['pts-circles'],
    );
    await _reloadStyle(tester, map, events);
    await _queryUntil(
      tester,
      map,
      a,
      (f) => f.any((e) => e['source'] == 'pts'),
      layerIds: ['pts-circles'],
      reason: 'the overlay in the new style',
    );
    expect(map.overlaySourceAddsForTesting, 2);
    expect(events.whereType<OverlayFailed>(), isEmpty);
    map.dispose();
  });

  testWidgets('tap query on web', (tester) async {
    final (map, _) = await _loadedMap(tester);
    final features = await _queryUntil(
      tester,
      map,
      _center,
      (f) => f.isNotEmpty,
      layerIds: ['base-circles'],
    );
    final feature = features.single;
    expect(feature['source'], 'base');
    expect(feature['sourceLayer'], isNull);
    expect(((feature['feature']! as Map)['properties']! as Map)['name'], 'poi');
    expect(feature['state'], <String, Object?>{});
    map.dispose();
  });

  testWidgets('a query before the first frame is empty', (tester) async {
    final map = await createMap(tester, initialCamera: _camera);
    final features = await _await(
      tester,
      map.queryRenderedFeatures(_box(_center)),
    );
    expect(features, isEmpty);
    map.dispose();
  });

  testWidgets('feature state kept across a style load on web', (tester) async {
    final (map, events) = await _loadedMap(tester);
    map.setFeatureState(
      sourceId: 'base',
      featureId: '7',
      stateJson: '{"hi":true}',
    );
    await _queryUntil(
      tester,
      map,
      _center,
      (f) => f.isNotEmpty,
      layerIds: ['base-circles'],
    );
    var features = await _query(
      tester,
      map,
      _center,
      layerIds: ['base-circles'],
    );
    expect(features.single['state'], {'hi': true});
    await _reloadStyle(tester, map, events);
    features = await _queryUntil(
      tester,
      map,
      _center,
      (f) => f.isNotEmpty,
      layerIds: ['base-circles'],
    );
    expect(features.single['state'], {'hi': true});
    map.removeFeatureState(sourceId: 'base', featureId: '7', key: 'hi');
    features = await _query(tester, map, _center, layerIds: ['base-circles']);
    expect(features.single['state'], <String, Object?>{});
    expect(events.whereType<RenderError>(), isEmpty);
    map.dispose();
  });

  testWidgets('layer property on web', (tester) async {
    final (map, _) = await _loadedMap(tester);
    await _queryUntil(
      tester,
      map,
      _center,
      (f) => f.isNotEmpty,
      layerIds: ['base-circles'],
    );
    await _await(
      tester,
      map.setStyleProperty(
        StyleTarget.layer,
        layerId: 'base-circles',
        name: 'visibility',
        valueJson: '"none"',
      ),
    );
    expect(
      await _await(
        tester,
        map.styleProperty(
          StyleTarget.layer,
          layerId: 'base-circles',
          name: 'visibility',
        ),
      ),
      'none',
    );
    await _queryUntil(
      tester,
      map,
      _center,
      (f) => f.isEmpty,
      layerIds: ['base-circles'],
      reason: 'the layer is no longer drawn',
    );
    map.dispose();
  });

  testWidgets('rejected property on web', (tester) async {
    final (map, _) = await _loadedMap(tester);
    await expectLater(
      _await(
        tester,
        map.setStyleProperty(
          StyleTarget.layer,
          layerId: 'base-circles',
          name: 'line-width',
          valueJson: '3',
        ),
      ),
      throwsA(isA<MapTextureStyleException>()),
    );
    await expectLater(
      _await(
        tester,
        map.setStyleProperty(
          StyleTarget.layer,
          layerId: 'no-such-layer',
          name: 'visibility',
          valueJson: '"none"',
        ),
      ),
      throwsA(
        isA<MapTextureStyleException>().having((e) => e.status, 'status', -10),
      ),
    );
    map.dispose();
  });

  testWidgets('root and global-state properties on web', (tester) async {
    final (map, _) = await _loadedMap(tester);
    await _await(
      tester,
      map.setStyleProperty(
        StyleTarget.globalState,
        name: 'mode',
        valueJson: '"night"',
      ),
    );
    expect(await _await(tester, map.styleProperty(StyleTarget.globalState)), {
      'mode': 'night',
    });
    await _await(
      tester,
      map.setStyleProperty(
        StyleTarget.root,
        name: 'transition',
        valueJson: '{"duration":0,"delay":0}',
      ),
    );
    expect(
      await _await(
        tester,
        map.styleProperty(StyleTarget.root, name: 'transition'),
      ),
      containsPair('duration', 0),
    );
    map.dispose();
  });

  testWidgets('attribution of the style on web', (tester) async {
    final (map, _) = await _loadedMap(tester);
    await pumpUntil(tester, () => map.attribution.value.length == 2);
    expect(map.attribution.value, unorderedEquals(['© Base', '© Other']));
    map.dispose();
  });

  testWidgets('no controller method throws UnsupportedError', (tester) async {
    final (map, events) = await _loadedMap(tester);
    await _await(tester, map.queryRenderedFeatures(_box(_center)));
    map
      ..setFeatureState(sourceId: 'base', featureId: '7', stateJson: '{}')
      ..removeFeatureState(sourceId: 'base');
    await _await(
      tester,
      map.setStyleProperty(
        StyleTarget.root,
        name: 'transition',
        valueJson: '{"duration":0}',
      ),
    );
    await _await(
      tester,
      map.styleProperty(StyleTarget.root, name: 'transition'),
    );
    _setPoints(map, [a]);
    _setCircles(map);
    map
      ..setOverlayLayerProperties(
        1,
        'pts-circles',
        layerJson: jsonEncode({
          'id': 'pts-circles',
          'type': 'circle',
          'source': 'pts',
          'paint': {'circle-radius': 4},
        }),
        propertiesJson: '{"circle-radius":4}',
      )
      ..setOverlayImage(
        1,
        'dot',
        pixels: Uint8List(4),
        width: 1,
        height: 1,
        pixelRatio: 1,
        sdf: false,
      )
      ..removeOverlayImage(1, 'dot')
      ..removeOverlaySource(1, 'pts')
      ..removeOverlay(1);
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(events.whereType<RenderError>(), isEmpty);
    expect(events.whereType<OverlayFailed>(), isEmpty);
    map.dispose();
  });
}
