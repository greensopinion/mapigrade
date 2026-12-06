/// Places in Vancouver, as a GeoJSON feature collection of points with a
/// `name`.
final Map<String, Object?> demoPlaces = {
  'type': 'FeatureCollection',
  'features': [
    for (final (index, (name, longitude, latitude)) in _places.indexed)
      {
        'type': 'Feature',
        'id': index + 1,
        'properties': {'name': name},
        'geometry': {
          'type': 'Point',
          'coordinates': [longitude, latitude],
        },
      },
  ],
};

const _places = [
  ('Canada Place', -123.1111, 49.2888),
  ('Science World', -123.1038, 49.2734),
  ('Granville Island', -123.1340, 49.2712),
  ('Vancouver Art Gallery', -123.1205, 49.2830),
  ('English Bay Beach', -123.1432, 49.2863),
  ('Brockton Point', -123.1170, 49.3009),
  ('Prospect Point', -123.1413, 49.3139),
];

/// An approximate outline of Stanley Park, as a GeoJSON polygon.
final Map<String, Object?> demoArea = {
  'type': 'Feature',
  'properties': <String, Object?>{},
  'geometry': {
    'type': 'Polygon',
    'coordinates': [
      [
        for (final (longitude, latitude) in _stanleyPark) [longitude, latitude],
        [_stanleyPark.first.$1, _stanleyPark.first.$2],
      ],
    ],
  },
};

const _stanleyPark = [
  (-123.1365, 49.2940),
  (-123.1480, 49.2950),
  (-123.1560, 49.3010),
  (-123.1570, 49.3080),
  (-123.1500, 49.3130),
  (-123.1413, 49.3142),
  (-123.1320, 49.3120),
  (-123.1230, 49.3050),
  (-123.1170, 49.3012),
  (-123.1180, 49.2975),
  (-123.1250, 49.2985),
  (-123.1300, 49.2950),
];
