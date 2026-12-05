import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_mapigrade/flutter_mapigrade.dart';
import 'package:latlong2/latlong.dart';

import '../common/styles.dart';
import '../flyover/stage_widgets.dart';
import '../flyover/stages.dart';
import 'screenshot.dart';

/// Stage 9 with its bubble, in the portrait size of the screenshot mode.
const _center = LatLng(43.7350, 7.2880);
const _zoom = 11.85;

/// The `flyover` scene of the screenshot mode: the stage overlays of the
/// flyover above a `MapigradeLayer` in a `FlutterMap`, from straight above.
/// The showcase itself is a `MapigradeMap`, and the scene is a screenshot of
/// `flutter_mapigrade`'s README (design D390 of flyover-terrain-pitch).
class FlyoverScene extends StatefulWidget {
  const FlyoverScene(this.screenshot, {super.key});

  final Screenshot screenshot;

  @override
  State<FlyoverScene> createState() => _FlyoverSceneState();
}

class _FlyoverSceneState extends State<FlyoverScene> {
  List<Stage>? _stages;
  bool _styleLoaded = false;

  @override
  void initState() {
    super.initState();
    loadStages(rootBundle).then((stages) {
      if (!mounted) return;
      setState(() => _stages = stages);
      _capture();
    });
  }

  void _capture() {
    if (_styleLoaded && _stages != null) widget.screenshot.ready();
  }

  @override
  Widget build(BuildContext context) {
    final style = demoStyles.first;
    final stages = _stages;
    return Scaffold(
      body: FlutterMap(
        options: const MapOptions(initialCenter: _center, initialZoom: _zoom),
        children: [
          MapigradeLayer(
            style: StyleSource.url(style.url),
            onStyleLoaded: () {
              _styleLoaded = true;
              _capture();
            },
            onError: (exception) => Screenshot.fail(exception.message),
            metrics: widget.screenshot.metrics,
            children: [if (stages != null) ..._stageLayers(stages)],
          ),
          attributionOf(style, expanded: true),
        ],
      ),
    );
  }
}

/// The routes, and the start and finish pins with the stage bubbles, of
/// [stages], as `flutter_map` layers.
List<Widget> _stageLayers(List<Stage> stages) => [
  PolylineLayer(
    polylines: [
      for (final stage in stages)
        Polyline(
          points: stage.route,
          color: routeColor,
          strokeWidth: 4,
          borderColor: Colors.white,
          borderStrokeWidth: 2,
        ),
    ],
  ),
  MarkerLayer(
    markers: [
      for (final stage in stages) ...[
        if (!stage.isLoop)
          Marker(
            point: stage.finishPoint,
            width: pinSize,
            height: pinSize,
            alignment: Alignment.topCenter,
            rotate: true,
            child: const StagePin(colors: [finishColor]),
          ),
        Marker(
          point: stage.startPoint,
          width: bubbleWidth,
          height: bubbleHeight + pinSize,
          alignment: Alignment.topCenter,
          rotate: true,
          // The pin at the bottom, so that its tip is on the coordinate.
          child: StageStart(stage),
        ),
      ],
    ],
  ),
];
