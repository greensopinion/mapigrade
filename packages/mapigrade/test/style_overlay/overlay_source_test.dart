// Unit tests of OverlaySource and OverlayStyleImage: their equality and what
// the map is sent for a source.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/style_overlay/overlay_source.dart';
import 'package:mapigrade/src/style_overlay/overlay_style_image.dart';

Map<String, Object?> _collection() => {
  'type': 'FeatureCollection',
  'features': [
    {
      'type': 'Feature',
      'geometry': {
        'type': 'Point',
        'coordinates': [16.37, 48.2],
      },
      'properties': {'name': 'Wien'},
    },
  ],
};

void main() {
  group('equality', () {
    test('JSON sources are equal when their JSON is, in any member order', () {
      final a = OverlaySource.json({
        'type': 'raster',
        'tiles': ['https://example.com/{z}/{x}/{y}.png'],
        'tileSize': 256,
      });
      final b = OverlaySource.json({
        'tileSize': 256,
        'tiles': ['https://example.com/{z}/{x}/{y}.png'],
        'type': 'raster',
      });
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(
        a,
        isNot(
          OverlaySource.json({
            'type': 'raster',
            'tiles': ['https://example.com/{z}/{x}/{y}.png'],
            'tileSize': 512,
          }),
        ),
      );
    });

    test('GeoJSON sources are equal with identical data and equal options', () {
      final data = _collection();
      final a = OverlaySource.geoJsonMap(data, options: {'cluster': true});
      final b = OverlaySource.geoJsonMap(data, options: {'cluster': true});
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(OverlaySource.geoJsonMap(data)));
      expect(
        a,
        isNot(
          OverlaySource.geoJsonMap(_collection(), options: {'cluster': true}),
        ),
      );
    });

    test('text and bytes compare their data by identity', () {
      final text = jsonEncode(_collection());
      expect(OverlaySource.geoJsonText(text), OverlaySource.geoJsonText(text));
      final bytes = utf8.encode(text);
      expect(
        OverlaySource.geoJsonBytes(bytes),
        OverlaySource.geoJsonBytes(bytes),
      );
      expect(
        OverlaySource.geoJsonBytes(bytes),
        isNot(OverlaySource.geoJsonBytes(Uint8List.fromList(bytes))),
      );
    });

    test('sources of different constructors are not equal', () {
      const data = <String, Object?>{};
      expect(
        const OverlaySource.geoJsonMap(data),
        isNot(const OverlaySource.json(data)),
      );
    });

    test('images are equal with equal providers and sdf', () {
      final bytes = Uint8List(4);
      expect(
        OverlayStyleImage(MemoryImage(bytes), sdf: true),
        OverlayStyleImage(MemoryImage(bytes), sdf: true),
      );
      expect(
        OverlayStyleImage(MemoryImage(bytes)),
        isNot(OverlayStyleImage(MemoryImage(bytes), sdf: true)),
      );
      expect(
        OverlayStyleImage(MemoryImage(bytes)),
        isNot(OverlayStyleImage(MemoryImage(Uint8List(4)))),
      );
    });
  });

  group('what the map is sent', () {
    test('a JSON source is its JSON, without data', () {
      const source = OverlaySource.json({'type': 'vector', 'url': 'x://y'});
      expect(source.isGeoJson, isFalse);
      expect(jsonDecode(source.sourceJson), {'type': 'vector', 'url': 'x://y'});
      expect(source.data, isNull);
    });

    test('a GeoJSON source is a geojson source with its options and empty '
        'data', () {
      final source = OverlaySource.geoJsonMap(
        _collection(),
        options: {'cluster': true, 'clusterRadius': 40},
      );
      expect(source.isGeoJson, isTrue);
      expect(jsonDecode(source.sourceJson), {
        'type': 'geojson',
        'cluster': true,
        'clusterRadius': 40,
        'data': {'type': 'FeatureCollection', 'features': <Object?>[]},
      });
    });

    test('each GeoJSON constructor encodes its data as UTF-8 GeoJSON', () {
      final data = _collection();
      (data['features']! as List).first['properties']['name'] = 'Zürich';
      final text = jsonEncode(data);
      final bytes = utf8.encode(text);
      expect(
        jsonDecode(utf8.decode(OverlaySource.geoJsonMap(data).encodeData())),
        data,
      );
      expect(OverlaySource.geoJsonText(text).encodeData(), bytes);
      expect(OverlaySource.geoJsonBytes(bytes).encodeData(), same(bytes));
    });

    test('a value that is not JSON throws a JsonUnsupportedObjectError', () {
      expect(
        () => OverlaySource.json({'type': DateTime(2026)}).sourceJson,
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect(
        () => OverlaySource.geoJsonMap({'when': DateTime(2026)}).encodeData(),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
    });
  });
}
