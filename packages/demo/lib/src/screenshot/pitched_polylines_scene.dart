import 'package:flutter/material.dart';
import 'package:mapigrade/mapigrade.dart';

import '../common/style_attribution.dart';
import '../common/styles.dart';
import '../polylines/routes.dart';
import 'screenshot.dart';

/// The Financial District from the south-west, so that Broadway and West
/// Street run between the 3D buildings.
const _camera = MapigradeCamera(
  center: LatLng(40.7088, -74.0128),
  zoom: 15,
  bearing: 28,
  pitch: 50,
);

/// The `polylines` scene of the screenshot mode: the routes of the Polylines
/// showcase in a `MapigradeMap` at a pitch, below the 3D buildings and the
/// labels. The showcase itself uses `flutter_map`, which has no pitch
/// (design D379).
class PitchedPolylinesScene extends StatelessWidget {
  const PitchedPolylinesScene(this.screenshot, {super.key});

  final Screenshot screenshot;

  @override
  Widget build(BuildContext context) {
    final style = demoStyles.first;
    return Scaffold(
      body: Stack(
        children: [
          MapigradeMap(
            style: StyleSource.url(style.url),
            initialCamera: _camera,
            metrics: screenshot.metrics,
            onStyleLoaded: screenshot.ready,
            onError: (exception) => Screenshot.fail(exception.message),
            children: [MapigradePolylineLayer(polylines: demoRoutePolylines)],
          ),
          Positioned(right: 4, bottom: 4, child: StyleAttribution(style)),
        ],
      ),
    );
  }
}
