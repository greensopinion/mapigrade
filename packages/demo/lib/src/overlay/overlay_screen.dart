import 'package:flutter/material.dart';
import 'package:mapigrade/mapigrade.dart';

import '../common/panel.dart';
import '../common/style_attribution.dart';
import '../common/style_picker.dart';
import '../common/styles.dart';
import 'places.dart';

const _camera = MapigradeCamera(center: LatLng(49.2900, -123.1420), zoom: 12.4);

const _areaFillLayer = 'demo-area-fill';
const _placesLayer = 'demo-places-icon';

/// The showcase of `MapigradeStyleOverlay`: a GeoJSON area below the style's
/// labels, and GeoJSON points drawn as icons on top.
class OverlayScreen extends StatefulWidget {
  const OverlayScreen({super.key});

  @override
  State<OverlayScreen> createState() => _OverlayScreenState();
}

class _OverlayScreenState extends State<OverlayScreen> {
  final _controller = MapigradeController();

  DemoStyle _style = demoStyles.first;
  bool _showArea = true;
  double _areaOpacity = 0.3;
  double _iconSize = 1;
  String? _tapped;

  /// Shows [exception] after the frame, because the map can report a
  /// failure while it builds.
  void _showError(MapigradeException exception) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(exception.message)));
    });
  }

  Future<void> _onTap(MapigradeTap tap) async {
    String? name;
    try {
      final features = await _controller.queryRenderedFeatures(
        tap.position,
        radius: 16,
        layerIds: const [_placesLayer],
      );
      name = features.firstOrNull?.properties['name'] as String?;
    } on MapigradeException catch (e) {
      name = e.message;
    } on StateError {
      return;
    }
    if (mounted) setState(() => _tapped = name ?? 'no place');
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      body: Stack(
        children: [
          MapigradeMap(
            style: StyleSource.url(_style.url),
            initialCamera: _camera,
            controller: _controller,
            onError: _showError,
            onTap: _onTap,
            children: [
              if (_showArea)
                MapigradeStyleOverlay(
                  sources: {'demo-area': OverlaySource.geoJsonMap(demoArea)},
                  layers: [
                    {
                      'id': _areaFillLayer,
                      'type': 'fill',
                      'source': 'demo-area',
                      'paint': {
                        'fill-color': '#2e7d32',
                        'fill-opacity': _areaOpacity,
                      },
                    },
                    const {
                      'id': 'demo-area-outline',
                      'type': 'line',
                      'source': 'demo-area',
                      'paint': {'line-color': '#1b5e20', 'line-width': 2},
                    },
                  ],
                ),
              MapigradeStyleOverlay(
                sources: {'demo-places': OverlaySource.geoJsonMap(demoPlaces)},
                images: const {
                  'demo-place': OverlayStyleImage(
                    AssetImage('assets/place.png'),
                  ),
                },
                layers: [
                  {
                    'id': _placesLayer,
                    'type': 'symbol',
                    'source': 'demo-places',
                    'layout': {
                      'icon-image': 'demo-place',
                      'icon-anchor': 'bottom',
                      'icon-size': _iconSize,
                      'icon-allow-overlap': true,
                    },
                  },
                ],
                placement: const OverlayPlacement.top(),
              ),
            ],
          ),
          DemoPanel(
            title: 'Style overlay',
            children: [
              StylePicker(
                value: _style,
                onChanged: (style) => setState(() => _style = style),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Show the park'),
                value: _showArea,
                onChanged: (value) => setState(() => _showArea = value),
              ),
              Text('Park opacity', style: small),
              Slider(
                value: _areaOpacity,
                max: 0.8,
                onChanged: _showArea
                    ? (value) => setState(() => _areaOpacity = value)
                    : null,
              ),
              Text('Icon size', style: small),
              Slider(
                value: _iconSize,
                min: 0.5,
                max: 2,
                onChanged: (value) => setState(() => _iconSize = value),
              ),
              const Divider(),
              Text(
                _tapped == null ? 'Tap an icon for its name.' : 'Tap: $_tapped',
                style: small,
              ),
              const Divider(),
              Text(
                'The park is a fill layer below the style\'s labels. The '
                'icons are a symbol layer on top. The park\'s outline is '
                'approximate.',
                style: small,
              ),
            ],
          ),
          Positioned(
            left: 4,
            right: 4,
            bottom: 4,
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomRight,
                child: StyleAttribution(_style),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
