// Where `withTerrain` puts the hillshade in each style of the demo (design
// D386 of flyover-terrain-pitch). The fixtures are the IDs and types of the
// layers around that place in each style, read on 2026-12-05.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade_demo/src/common/terrain_style.dart';

Map<String, dynamic> _style(List<(String, String)> layers) => {
  'version': 8,
  'sources': <String, dynamic>{'tiles': <String, dynamic>{}},
  'layers': <dynamic>[
    for (final (id, type) in layers) <String, dynamic>{'id': id, 'type': type},
  ],
};

List<String> _ids(Map<String, dynamic> style) => [
  for (final layer in style['layers'] as List) (layer as Map)['id'] as String,
];

void main() {
  const fixtures = {
    'Liberty': (
      [
        ('background', 'background'),
        ('road_one_way_arrow', 'symbol'),
        ('bridge_transit_rail_hatching', 'line'),
        ('building', 'fill'),
        ('building-3d', 'fill-extrusion'),
        ('label_city', 'symbol'),
      ],
      'building',
    ),
    'Bright': (
      [
        ('background', 'background'),
        ('landcover-sand', 'fill'),
        ('building', 'fill'),
        ('building-top', 'fill'),
        ('road_oneway', 'symbol'),
      ],
      'building',
    ),
    'Positron': (
      [
        ('background', 'background'),
        ('waterway', 'line'),
        ('building', 'fill'),
        ('tunnel_motorway_casing', 'line'),
        ('waterway_line_label', 'symbol'),
      ],
      'building',
    ),
    'MapLibre demo tiles': (
      [
        ('background', 'background'),
        ('countries-fill', 'fill'),
        ('geolines', 'line'),
        ('geolines-label', 'symbol'),
        ('countries-label', 'symbol'),
      ],
      'geolines-label',
    ),
    'Colorful': (
      [
        ('background', 'background'),
        ('airport-runway', 'line'),
        ('building:outline', 'fill'),
        ('building', 'fill'),
        ('label-address-housenumber', 'symbol'),
      ],
      'building:outline',
    ),
  };

  for (final MapEntry(key: name, value: (layers, next)) in fixtures.entries) {
    test('in $name the hillshade is directly below $next', () {
      final style = _style(layers);
      withTerrain(style, exaggeration: 1);
      final ids = _ids(style);
      expect(ids, hasLength(layers.length + 1));
      expect(ids[ids.indexOf(hillshadeLayer) + 1], next);
    });
  }

  test('without buildings and symbols the hillshade is above every layer', () {
    final style = _style([('background', 'background'), ('land', 'fill')]);
    withTerrain(style, exaggeration: 1);
    expect(_ids(style), ['background', 'land', hillshadeLayer]);
  });

  test('the style gets the terrain source, layer and exaggeration', () {
    final style = _style([('background', 'background')]);
    withTerrain(style, exaggeration: 1.3);
    expect((style['sources'] as Map).keys, ['tiles', terrainSource]);
    expect((style['sources'] as Map)[terrainSource], {
      'type': 'raster-dem',
      'url': 'https://tiles.mapterhorn.com/tilejson.json',
    });
    final hillshade = (style['layers'] as List).last as Map;
    expect(hillshade['type'], 'hillshade');
    expect(hillshade['source'], terrainSource);
    expect(style['terrain'], {'source': terrainSource, 'exaggeration': 1.3});
  });
}
