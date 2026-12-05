// The style of the result-order and symbol-state tests in
// integration_test/feature_query_test.dart (design D353 of the
// feature-query-defect-tests change). Every source is inline GeoJSON, and the
// glyphs are the harness's assets, so the map renders without network access.
// The features lie in the viewport of the tests' camera: center 0, 0 at zoom
// 12.
import 'dart:convert';

import 'package:latlong2/latlong.dart';

/// The point that the ten squares of the source `stack` cover.
const stackPoint = LatLng(0.02, -0.04);

/// The IDs of the ten fill layers of `stack`, in style order, bottom first.
/// Layer `i` draws the square whose property `n` is `i`. Neither the
/// alphabetical order of the IDs nor its reverse is the style order.
const stackLayerIds = [
  'kiwi',
  'apple',
  'mango',
  'fig',
  'zucchini',
  'banana',
  'lemon',
  'cherry',
  'grape',
  'date',
];

/// The point that the two extrusions of the source `towers` cover.
const towerPoint = LatLng(0.02, 0.04);

/// The tower with ID 40, 200 m tall, drawn by [tallTowerLayerId], the lower
/// of the two extrusion layers.
const tallTowerId = 40;
const tallTowerLayerId = 'tower-tall';

/// The tower with ID 41, 20 m tall, drawn by [lowTowerLayerId], the upper
/// of the two extrusion layers.
const lowTowerId = 41;
const lowTowerLayerId = 'tower-low';

/// The point of the label with ID 30 in the source `labels`, drawn by
/// [labelLayerId].
const labelPoint = LatLng(-0.025, 0.005);
const labelId = 30;
const labelLayerId = 'label';

const _half = 0.003;

Map<String, Object?> _square(
  int id,
  LatLng center,
  Map<String, Object?> properties,
) => {
  'type': 'Feature',
  'id': id,
  'properties': properties,
  'geometry': {
    'type': 'Polygon',
    'coordinates': [
      [
        [center.longitude - _half, center.latitude - _half],
        [center.longitude + _half, center.latitude - _half],
        [center.longitude + _half, center.latitude + _half],
        [center.longitude - _half, center.latitude + _half],
        [center.longitude - _half, center.latitude - _half],
      ],
    ],
  },
};

Map<String, Object?> _tower(String id, int featureId, int height) => {
  'id': id,
  'type': 'fill-extrusion',
  'source': 'towers',
  'filter': [
    '==',
    ['id'],
    featureId,
  ],
  'paint': {'fill-extrusion-color': '#808080', 'fill-extrusion-height': height},
};

String queryOrderStyle() => jsonEncode({
  'version': 8,
  'glyphs': 'asset://assets/fonts/{fontstack}/{range}.pbf',
  'sources': {
    'stack': {
      'type': 'geojson',
      'data': {
        'type': 'FeatureCollection',
        'features': [
          for (var n = 0; n < stackLayerIds.length; n++)
            _square(n, stackPoint, {'n': n}),
        ],
      },
    },
    'towers': {
      'type': 'geojson',
      'data': {
        'type': 'FeatureCollection',
        'features': [
          _square(tallTowerId, towerPoint, {'height': 200}),
          _square(lowTowerId, towerPoint, {'height': 20}),
        ],
      },
    },
    'labels': {
      'type': 'geojson',
      'data': {
        'type': 'Feature',
        'id': labelId,
        'properties': {'name': 'Label'},
        'geometry': {
          'type': 'Point',
          'coordinates': [labelPoint.longitude, labelPoint.latitude],
        },
      },
    },
  },
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': '#ffffff'},
    },
    for (final (n, id) in stackLayerIds.indexed)
      {
        'id': id,
        'type': 'fill',
        'source': 'stack',
        'filter': [
          '==',
          ['get', 'n'],
          n,
        ],
        'paint': {'fill-color': '#404040'},
      },
    _tower(tallTowerLayerId, tallTowerId, 200),
    _tower(lowTowerLayerId, lowTowerId, 20),
    {
      'id': labelLayerId,
      'type': 'symbol',
      'source': 'labels',
      'layout': {
        'text-field': ['get', 'name'],
        'text-font': ['Test'],
        'text-size': 16,
        'text-allow-overlap': true,
        'text-ignore-placement': true,
      },
      'paint': {'text-color': '#000000'},
    },
  ],
});
