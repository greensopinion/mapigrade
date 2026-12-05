import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:url_launcher/url_launcher.dart';

import '../common/panel.dart';
import '../common/styles.dart';
import '../screenshot/screenshot.dart';

/// The camera above downtown Vancouver, looking north across Burrard Inlet
/// to the North Shore mountains.
const _vancouver = MapigradeCamera(
  center: LatLng(49.2968, -123.1220),
  zoom: 13.45,
  bearing: 13.1,
  pitch: 75.9,
);

const _summits = [
  ('Cypress Mountain', LatLng(49.4153, -123.1953)),
  ('Grouse Mountain', LatLng(49.3801, -123.0812)),
  ('Mount Seymour', LatLng(49.3667, -122.9433)),
];

const _terrainSource = 'terrain';
const _hillshadeLayer = 'terrain-hillshade';
const _initialExaggeration = 1.3;

final _attributions = [
  ...attributionEntriesOf(colorfulStyle),
  ('© Mapterhorn', 'https://mapterhorn.com/attribution'),
];

/// Fetches the VersaTiles Colorful style and returns it as JSON with
/// Mapterhorn's terrain and a hillshade of the terrain below the style's
/// buildings.
Future<String> fetchTerrainStyle() async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(Uri.parse(colorfulStyle.url));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('HTTP ${response.statusCode}', uri: request.uri);
    }
    final style = jsonDecode(
      await response.transform(utf8.decoder).join(),
    ) as Map<String, dynamic>;
    (style['sources'] as Map<String, dynamic>)[_terrainSource] = {
      'type': 'raster-dem',
      'url': 'https://tiles.mapterhorn.com/tilejson.json',
    };
    final layers = style['layers'] as List<dynamic>;
    final building = layers.indexWhere(
      (layer) => ((layer as Map<String, dynamic>)['id'] as String).startsWith(
        'building',
      ),
    );
    layers.insert(building < 0 ? layers.length : building, {
      'id': _hillshadeLayer,
      'type': 'hillshade',
      'source': _terrainSource,
      'paint': {
        'hillshade-exaggeration': 0.3,
        'hillshade-shadow-color': '#473b24',
      },
    });
    style['terrain'] = {
      'source': _terrainSource,
      'exaggeration': _initialExaggeration,
    };
    return jsonEncode(style);
  } finally {
    client.close();
  }
}

/// The "Terrain" showcase: a `MapigradeMap` that draws terrain, with pins on
/// summits, the coordinate of a tap, and controls that change the terrain
/// exaggeration and the hillshade through `MapigradeController.style`.
class TerrainScreen extends StatefulWidget {
  const TerrainScreen({super.key, this.screenshot});

  /// The screenshot mode, or null (design D379 of readme-screenshots).
  final Screenshot? screenshot;

  @override
  State<TerrainScreen> createState() => _TerrainScreenState();
}

class _TerrainScreenState extends State<TerrainScreen> {
  String? _style;
  Object? _error;
  String? _tapped;
  final _controller = MapigradeController();
  double _exaggeration = _initialExaggeration;
  bool _hillshade = true;

  @override
  void initState() {
    super.initState();

    fetchTerrainStyle().then(
      (style) {
        if (mounted) setState(() => _style = style);
      },
      onError: (Object error) {
        if (mounted) setState(() => _error = error);
      },
    );
  }

  void _showError(MapigradeException exception) {
    if (widget.screenshot != null) Screenshot.fail(exception.message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(exception.message)));
    });
  }

  // Style changes belong to the loaded style, so the screen sets them again
  // after each style load.
  void _onStyleLoaded() {
    _setExaggeration();
    _setHillshade();
    widget.screenshot?.ready();
  }

  void _setExaggeration() => _styleCall(
    _controller.style.setRootProperty('terrain', {
      'source': _terrainSource,
      'exaggeration': _exaggeration,
    }),
  );

  void _setHillshade() => _styleCall(
    _controller.style.setLayerProperty(
      _hillshadeLayer,
      'visibility',
      _hillshade ? 'visible' : 'none',
    ),
  );

  // A call without a loaded style or map fails; onStyleLoaded sets the
  // properties once the style has loaded.
  void _styleCall(Future<void> call) {
    call.catchError((Object error) {
      if (error is MapigradeStyleException &&
          error.failure != MapigradeStyleFailure.styleNotLoaded) {
        _showError(error);
      }
    });
  }

  void _onTap(MapigradeTap tap) {
    final c = tap.coordinate;
    setState(
      () => _tapped = c == null
          ? 'above the horizon'
          : '${c.latitude.toStringAsFixed(5)}, '
                '${c.longitude.toStringAsFixed(5)}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final style = _style;
    return Scaffold(
      body: Stack(
        children: [
          if (style != null)
            MapigradeMap(
              style: StyleSource.json(style),
              initialCamera: _vancouver,
              controller: _controller,
              metrics: widget.screenshot?.metrics,
              onError: _showError,
              onStyleLoaded: _onStyleLoaded,
              onTap: _onTap,
              children: [
                MapigradeMarkers(
                  markers: [
                    for (final (name, point) in _summits)
                      MapigradeMarker(
                        coordinate: point,
                        alignment: Alignment.bottomCenter,
                        child: _Pin(label: name),
                      ),
                  ],
                ),
              ],
            )
          else
            Center(
              child: _error == null
                  ? const CircularProgressIndicator()
                  : Text('The style failed to load: $_error'),
            ),
          if (widget.screenshot == null)
            DemoPanel(
              title: 'Terrain',
              collapsible: true,
              children: [
                Text(
                  'Downtown Vancouver and the North Shore mountains, with '
                  'terrain from Mapterhorn. Tilt and turn with two fingers; the '
                  'pins stay on the summits.',
                  style: small,
                ),
                const Divider(),
                Text(
                  'Exaggeration: ${_exaggeration.toStringAsFixed(1)}',
                  style: small,
                ),
                Slider(
                  value: _exaggeration,
                  max: 3,
                  divisions: 30,
                  onChanged: (value) {
                    setState(() => _exaggeration = value);
                    _setExaggeration();
                  },
                ),
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hillshade'),
                  value: _hillshade,
                  onChanged: (value) {
                    setState(() => _hillshade = value);
                    _setHillshade();
                  },
                ),
                if (_tapped != null) ...[
                  const Divider(),
                  Text('Tap: $_tapped', style: small),
                ],
              ],
            ),
          const Positioned(
            left: 4,
            right: 4,
            bottom: 4,
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomRight,
                child: _Attribution(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A pin whose tip is its bottom center, with a label above it.
class _Pin extends StatelessWidget {
  const _Pin({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          child: Text(label, style: const TextStyle(fontSize: 11)),
        ),
      ),
      const Icon(Icons.location_pin, size: 36, color: Colors.red),
    ],
  );
}

class _Attribution extends StatelessWidget {
  const _Attribution();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.8),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Wrap(
      alignment: WrapAlignment.end,
      children: [
        for (final (text, url) in _attributions)
          TextButton(
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(fontSize: 11),
            ),
            onPressed: () => launchUrl(Uri.parse(url)),
            child: Text(text),
          ),
      ],
    ),
  );
}
