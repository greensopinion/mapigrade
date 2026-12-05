import 'dart:convert';
import 'dart:io';

import 'styles.dart';

/// The IDs of the source and the layer that [withTerrain] adds.
const terrainSource = 'terrain';
const hillshadeLayer = 'terrain-hillshade';

/// The attribution entry of Mapterhorn's terrain, as text and link.
const mapterhornAttribution = (
  '© Mapterhorn',
  'https://mapterhorn.com/attribution',
);

/// Fetches [style] and returns it as JSON with Mapterhorn's terrain and a
/// hillshade of it (design D386 of flyover-terrain-pitch).
Future<String> fetchTerrainStyle(
  DemoStyle style, {
  required double exaggeration,
}) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(style.url));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: request.uri);
    }
    final json = jsonDecode(
      await response.transform(utf8.decoder).join(),
    ) as Map<String, dynamic>;
    withTerrain(json, exaggeration: exaggeration);
    return jsonEncode(json);
  } finally {
    client.close();
  }
}

/// Adds to the style JSON [style] Mapterhorn's terrain with [exaggeration],
/// and a hillshade of it: below the style's buildings, or in a style without
/// buildings below its first symbol layer, or else above every layer.
void withTerrain(Map<String, dynamic> style, {required double exaggeration}) {
  (style['sources'] as Map<String, dynamic>)[terrainSource] = {
    'type': 'raster-dem',
    'url': 'https://tiles.mapterhorn.com/tilejson.json',
  };
  final layers = style['layers'] as List<dynamic>;
  int first(bool Function(Map<String, dynamic> layer) test) =>
      layers.indexWhere((layer) => test(layer as Map<String, dynamic>));
  var index = first((layer) => (layer['id'] as String).startsWith('building'));
  if (index < 0) index = first((layer) => layer['type'] == 'symbol');
  layers.insert(index < 0 ? layers.length : index, {
    'id': hillshadeLayer,
    'type': 'hillshade',
    'source': terrainSource,
    'paint': {
      'hillshade-exaggeration': 0.3,
      'hillshade-shadow-color': '#473b24',
    },
  });
  style['terrain'] = {'source': terrainSource, 'exaggeration': exaggeration};
}
