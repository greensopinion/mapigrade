import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:url_launcher/url_launcher.dart';

import 'style_attribution.dart';

/// A style that needs no API key, with the attribution it requires.
class DemoStyle {
  const DemoStyle(this.name, this.url, this.attributions);

  final String name;
  final String url;

  /// The style's own entries, as text and link. The OpenStreetMap entry,
  /// which the routes also need, follows them for every style.
  final List<(String, String)> attributions;
}

const _openFreeMap = [
  ('OpenFreeMap', 'https://openfreemap.org'),
  ('© OpenMapTiles', 'https://www.openmaptiles.org'),
];

const demoStyles = [
  DemoStyle(
    'Liberty',
    'https://tiles.openfreemap.org/styles/liberty',
    _openFreeMap,
  ),
  DemoStyle(
    'Bright',
    'https://tiles.openfreemap.org/styles/bright',
    _openFreeMap,
  ),
  DemoStyle(
    'Positron',
    'https://tiles.openfreemap.org/styles/positron',
    _openFreeMap,
  ),
  DemoStyle(
    'MapLibre demo tiles',
    'https://demotiles.maplibre.org/style.json',
    [('MapLibre', 'https://maplibre.org')],
  ),
];

/// VersaTiles Colorful, for the screens that don't depend on the layers of an
/// OpenMapTiles style. It isn't one of [demoStyles], because the Inspect
/// features showcase patches layers that Colorful doesn't have.
const colorfulStyle = DemoStyle(
  'Colorful',
  'https://tiles.versatiles.org/assets/styles/colorful/style.json',
  [
    ('VersaTiles', 'https://versatiles.org'),
    ('ESA WorldCover 2021', 'https://esa-worldcover.org/en/data-access'),
  ],
);

/// The attribution entries of [style] and of the routes (design D120), as
/// text and link.
List<(String, String)> attributionEntriesOf(DemoStyle style) => [
  ...style.attributions,
  ('© OpenStreetMap contributors', 'https://www.openstreetmap.org/copyright'),
];

/// The attribution of [style] and of the routes in a `flutter_map` map. With
/// [expanded], the entries are always shown, as the screenshot mode needs;
/// otherwise a control shows them.
Widget attributionOf(DemoStyle style, {bool expanded = false}) => expanded
    ? Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: StyleAttribution(style),
        ),
      )
    : RichAttributionWidget(
        popupInitialDisplayDuration: const Duration(seconds: 5),
        attributions: [
          for (final (text, url) in attributionEntriesOf(style))
            TextSourceAttribution(text, onTap: () => launchUrl(Uri.parse(url))),
        ],
      );
