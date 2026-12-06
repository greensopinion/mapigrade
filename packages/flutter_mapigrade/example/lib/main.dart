import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_mapigrade/flutter_mapigrade.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const ExampleApp());

const _vancouver = LatLng(49.2827, -123.1207);

/// An approximate line along the seawall of Coal Harbour, as GeoJSON. A
/// GeoJSON source sends its data when the data isn't the identical object
/// that it sent last, so the example keeps one object.
final _seawall = <String, Object?>{
  'type': 'Feature',
  'properties': <String, Object?>{},
  'geometry': {
    'type': 'LineString',
    'coordinates': [
      [-123.1112, 49.2889],
      [-123.1175, 49.2899],
      [-123.1232, 49.2917],
      [-123.1290, 49.2937],
      [-123.1335, 49.2958],
    ],
  },
};

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  final _controller = MapigradeController();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'flutter_mapigrade example',
    scaffoldMessengerKey: _messenger,
    home: Scaffold(
      body: FlutterMap(
        options: const MapOptions(initialCenter: _vancouver, initialZoom: 12),
        children: [
          // The base layer: first among the children. Its own children are
          // drawn above the map and stay on it while the camera moves.
          MapigradeLayer(
            style: StyleSource.url(
              'https://tiles.openfreemap.org/styles/liberty',
            ),
            controller: _controller,
            onError: _showError,
            children: [
              // Sources and layers that the map adds to the style and draws
              // below the style's labels.
              MapigradeStyleOverlay(
                sources: {'seawall': OverlaySource.geoJsonMap(_seawall)},
                layers: const [
                  {
                    'id': 'seawall-line',
                    'type': 'line',
                    'source': 'seawall',
                    'layout': {'line-cap': 'round', 'line-join': 'round'},
                    'paint': {'line-color': '#1565c0', 'line-width': 4},
                  },
                ],
              ),
              const MarkerLayer(
                markers: [
                  Marker(
                    point: _vancouver,
                    width: 40,
                    height: 40,
                    alignment: Alignment.topCenter,
                    child: Icon(
                      Icons.location_pin,
                      size: 40,
                      color: Colors.red,
                    ),
                  ),
                ],
              ),
            ],
          ),
          // The attribution that the style's sources require.
          ValueListenableBuilder(
            valueListenable: _controller.attribution,
            builder: (context, entries, _) => RichAttributionWidget(
              attributions: [
                for (final entry in entries)
                  TextSourceAttribution(
                    entry.text,
                    // The text has its own copyright sign.
                    prependCopyright: false,
                    onTap: switch (entry.link) {
                      final link? => () => launchUrl(link),
                      null => null,
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

final _messenger = GlobalKey<ScaffoldMessengerState>();

void _showError(MapigradeException exception) {
  _messenger.currentState?.showSnackBar(
    SnackBar(content: Text(exception.message)),
  );
}
