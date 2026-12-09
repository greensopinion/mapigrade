import 'package:flutter/material.dart';

import '../globe/globe_screen.dart';
import '../inspect/inspect_screen.dart';
import '../pitch/pitch_screen.dart';
import '../polylines/polyline_screen.dart';
import '../terrain/terrain_screen.dart';
import 'flyover_scene.dart';
import 'pitched_polylines_scene.dart';
import 'screenshot.dart';

/// Shows the scene of [screenshot] alone, laid out at [sceneSize] whatever
/// the size of the window, inside the boundary that the capture reads
/// (design D376).
class ScreenshotHost extends StatelessWidget {
  const ScreenshotHost(this.screenshot, {super.key});

  final Screenshot screenshot;

  @override
  Widget build(BuildContext context) => OverflowBox(
    alignment: Alignment.topLeft,
    minWidth: sceneSize.width,
    maxWidth: sceneSize.width,
    minHeight: sceneSize.height,
    maxHeight: sceneSize.height,
    child: RepaintBoundary(
      key: screenshot.boundaryKey,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          size: sceneSize,
          padding: EdgeInsets.zero,
          // The map renders at the pixel ratio of its MediaQuery.
          devicePixelRatio: scenePixelRatio,
        ),
        child: switch (screenshot.scene) {
          Scene.pitchAndMarkers => PitchScreen(screenshot: screenshot),
          Scene.terrain => TerrainScreen(screenshot: screenshot),
          Scene.polylines => PitchedPolylinesScene(screenshot),
          Scene.flyover => FlyoverScene(screenshot),
          Scene.layerPolylines => PolylineScreen(screenshot: screenshot),
          Scene.inspect => InspectScreen(screenshot: screenshot),
          Scene.globe => GlobeScreen(screenshot: screenshot),
        },
      ),
    ),
  );
}
