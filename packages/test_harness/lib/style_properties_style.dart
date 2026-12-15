// The style of the style property tests (task 3.1 of the add-style-properties
// change). The GeoJSON sources are inline and the DEM tile is an asset, so
// the map renders without network access. All features are near the equator
// and the prime meridian.
import 'dart:convert';

import 'package:latlong2/latlong.dart';

/// A point in the fill layer `water`.
const waterPoint = LatLng(0, -0.03);

/// A point on the primary road of the line layer `roads`, and one on its
/// minor road.
const primaryRoadPoint = LatLng(0, 0.005);
const minorRoadPoint = LatLng(0, 0.015);

/// A point in the fill layer `themed`, whose color is
/// `["global-state", "theme"]` dependent.
const themedPoint = LatLng(0, 0.035);

/// A point where only the background is drawn.
const backgroundPoint = LatLng(0.04, -0.03);

const waterColor = [0, 0, 255];
const roadColor = [255, 0, 0];
const backgroundColor = [128, 128, 128];
const lightThemeColor = [255, 255, 255];
const darkThemeColor = [0, 0, 0];

String _hex(List<int> c) =>
    '#${c.map((v) => v.toRadixString(16).padLeft(2, '0')).join()}';

Map<String, Object?> _box(double west, double east) => {
  'type': 'Polygon',
  'coordinates': [
    [
      [west, -0.02],
      [east, -0.02],
      [east, 0.02],
      [west, 0.02],
      [west, -0.02],
    ],
  ],
};

Map<String, Object?> _road(double longitude, String roadClass) => {
  'type': 'Feature',
  'properties': {'class': roadClass},
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      [longitude, -0.02],
      [longitude, 0.02],
    ],
  },
};

/// The tile URL template of a DEM source in terrarium encoding, flat at
/// 0 m, whose only zoom level is 0. tool/make_dem_tiles.py writes the tile.
const flatDemTiles = 'asset://assets/flat_dem.png';

/// The style, with the `raster-dem` source `dem` at [demTiles] and terrain
/// from it. [background] changes the background color, so that two styles
/// differ.
String stylePropertiesStyle(
  String demTiles, {
  List<int> background = backgroundColor,
}) => jsonEncode({
  'version': 8,
  'transition': {'duration': 0, 'delay': 0},
  'state': {
    'theme': {'default': 'light'},
  },
  'sources': {
    'dem': {
      'type': 'raster-dem',
      'encoding': 'terrarium',
      'tileSize': 256,
      'maxzoom': 0,
      'tiles': [demTiles],
    },
    'water': {'type': 'geojson', 'data': _box(-0.05, -0.01)},
    'roads': {
      'type': 'geojson',
      'data': {
        'type': 'FeatureCollection',
        'features': [
          _road(primaryRoadPoint.longitude, 'primary'),
          _road(minorRoadPoint.longitude, 'minor'),
        ],
      },
    },
    'themed': {'type': 'geojson', 'data': _box(0.025, 0.045)},
  },
  'terrain': {'source': 'dem', 'exaggeration': 1},
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': _hex(background)},
    },
    {
      'id': 'water',
      'type': 'fill',
      'source': 'water',
      'paint': {'fill-color': _hex(waterColor), 'fill-antialias': false},
    },
    {
      'id': 'roads',
      'type': 'line',
      'source': 'roads',
      'paint': {'line-width': 6, 'line-color': _hex(roadColor)},
    },
    {
      'id': 'themed',
      'type': 'fill',
      'source': 'themed',
      'paint': {
        'fill-antialias': false,
        'fill-color': [
          'case',
          [
            '==',
            ['global-state', 'theme'],
            'dark',
          ],
          _hex(darkThemeColor),
          _hex(lightThemeColor),
        ],
      },
    },
  ],
});
