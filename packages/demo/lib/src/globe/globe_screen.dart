import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mapigrade/mapigrade.dart';

import '../common/panel.dart';
import '../common/style_attribution.dart';
import '../common/style_picker.dart';
import '../common/styles.dart';
import '../screenshot/screenshot.dart';

/// Europe and the Middle East, with Australia on the far side.
const _initial = MapigradeCamera(center: LatLng(35, 30), zoom: 1.5);

/// Emporia, Europe and Abu Dhabi, with Adelaide on the far side, in the
/// square size of the screenshot mode (design D439 of globe-markers).
const _screenshotCamera = MapigradeCamera(center: LatLng(40, -24), zoom: 1.15);

/// Places of top women's cycling races, at their city centers (design D438
/// of globe-markers).
const _races = [
  ('Santos Tour Down Under', 'Adelaide', LatLng(-34.9285, 138.6007)),
  ('UAE Tour Women', 'Abu Dhabi', LatLng(24.4539, 54.3773)),
  ('Paris-Roubaix Femmes', 'Roubaix', LatLng(50.6942, 3.1746)),
  ('Strade Bianche Donne', 'Siena', LatLng(43.3188, 11.3308)),
  ('La Vuelta Femenina', 'Madrid', LatLng(40.4168, -3.7038)),
  ('Unbound Gravel', 'Emporia', LatLng(38.4039, -96.1817)),
];

enum _Projection {
  globe('globe', 'Globe, Mercator from zoom 12'),
  verticalPerspective('vertical-perspective', 'Globe at every zoom');

  const _Projection(this.type, this.label);

  final String type;
  final String label;
}

/// The showcase of a `MapigradeMap` drawn as a globe, with pins at the
/// places of races that the globe hides on its far side.
class GlobeScreen extends StatefulWidget {
  const GlobeScreen({super.key, this.screenshot});

  /// The screenshot mode, or null.
  final Screenshot? screenshot;

  @override
  State<GlobeScreen> createState() => _GlobeScreenState();
}

class _GlobeScreenState extends State<GlobeScreen> {
  final _controller = MapigradeController();
  final _camera = MapigradeCameraController();
  StreamSubscription<CameraChange>? _changes;

  DemoStyle _style = demoStyles.first;
  _Projection _projection = _Projection.globe;
  double? _zoom = _initial.zoom;
  String? _tapped;

  @override
  void initState() {
    super.initState();
    _changes = _camera.cameraChanges.listen(
      (change) => setState(() => _zoom = change.camera.zoom),
    );
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  Future<void> _setProjection() => _controller.style
      .setRootProperty('projection', {'type': _projection.type})
      .catchError((Object e) => _showError(e.toString()));

  void _onStyleLoaded() {
    final screenshot = widget.screenshot;
    if (screenshot == null) {
      _setProjection();
    } else {
      screenshot.ready(prepare: _setProjection);
    }
  }

  /// Shows [message] after the frame, because the map can report a failure
  /// while it builds.
  void _showError(String message) {
    if (widget.screenshot != null) Screenshot.fail(message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      // Around the globe, where the map draws nothing (design D538 of
      // square-screenshots).
      backgroundColor: widget.screenshot == null ? null : Colors.black,
      body: Stack(
        children: [
          MapigradeMap(
            style: StyleSource.url(_style.url),
            initialCamera: widget.screenshot == null
                ? _initial
                : _screenshotCamera,
            controller: _controller,
            cameraController: _camera,
            metrics: widget.screenshot?.metrics,
            onStyleLoaded: _onStyleLoaded,
            onError: (e) => _showError(e.message),
            children: [
              MapigradeMarkers(
                markers: [
                  for (final (race, place, point) in _races)
                    MapigradeMarker(
                      coordinate: point,
                      alignment: Alignment.bottomCenter,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _tapped = race),
                        child: _Pin(label: place),
                      ),
                    ),
                ],
              ),
              if (widget.screenshot == null) const _GlobeReadout(),
            ],
          ),
          if (widget.screenshot == null)
            DemoPanel(
              title: 'Globe',
              children: [
                StylePicker(
                  value: _style,
                  onChanged: (style) => setState(() => _style = style),
                ),
                SegmentedButton<_Projection>(
                  segments: [
                    for (final projection in _Projection.values)
                      ButtonSegment(
                        value: projection,
                        label: Text(projection.label),
                      ),
                  ],
                  selected: {_projection},
                  onSelectionChanged: (selection) {
                    setState(() => _projection = selection.single);
                    _setProjection();
                  },
                ),
                const Divider(),
                Text('Zoom ${_zoom?.toStringAsFixed(2)}', style: small),
                if (_tapped != null) ...[
                  const Divider(),
                  Text(_tapped!, style: small),
                ],
                const Divider(),
                Text(
                  'Turn the globe to see pins appear and disappear at its edge. '
                  'Tap a pin for its race.',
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

/// States whether the displayed frame draws a globe, from
/// `MapigradeFrame.globe`, so it changes with the frame and not with the
/// projection setting.
class _GlobeReadout extends StatelessWidget {
  const _GlobeReadout();

  @override
  Widget build(BuildContext context) {
    final globe = MapigradeFrame.maybeOf(context)?.globe;
    return SafeArea(
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Text(switch (globe) {
                null => '',
                true => 'Frame: globe',
                false => 'Frame: Mercator',
              }),
            ),
          ),
        ),
      ),
    );
  }
}

/// A pin whose tip is its bottom center, with its label above it.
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
