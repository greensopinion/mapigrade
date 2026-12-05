import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mapigrade/mapigrade.dart';

import 'stage_widgets.dart';
import 'stages.dart';

/// The routes of [stages], which the map draws on its terrain (design D387
/// of flyover-terrain-pitch).
MapigradePolylineLayer stageRoutes(List<Stage> stages) =>
    MapigradePolylineLayer(
      polylines: [
        for (final stage in stages)
          MapigradePolyline(
            points: stage.route,
            color: routeColor,
            strokeWidth: 4,
            borderColor: Colors.white,
            borderStrokeWidth: 2,
          ),
      ],
    );

/// The start and finish pins of [stages] with the stage bubbles (design
/// D117): upright, with the pin's tip on the ground at its coordinate.
MapigradeMarkers stagePins(List<Stage> stages) => MapigradeMarkers(
  markers: [
    for (final stage in stages) ...[
      if (!stage.isLoop)
        MapigradeMarker(
          key: ValueKey('finish ${stage.number}'),
          coordinate: stage.finishPoint,
          alignment: Alignment.bottomCenter,
          child: const StagePin(colors: [finishColor]),
        ),
      // The bubble is part of the start pin's marker, so that the two move
      // together.
      MapigradeMarker(
        key: ValueKey('start ${stage.number}'),
        coordinate: stage.startPoint,
        alignment: Alignment.bottomCenter,
        child: StageStart(stage),
      ),
    ],
  ],
);

/// The rider on the route while the flyover follows it; nothing otherwise.
/// Only this widget rebuilds when the rider moves.
class RiderMarker extends StatelessWidget {
  const RiderMarker(this.rider, {super.key});

  final ValueListenable<LatLng?> rider;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: rider,
    builder: (context, point, _) =>
        MapigradeMarkers(markers: riderMarkers(point)),
  );
}

/// The rider's marker at [point], or none for null.
List<MapigradeMarker> riderMarkers(LatLng? point) => [
  if (point != null)
    MapigradeMarker(
      key: const ValueKey('rider'),
      coordinate: point,
      child: const RiderDot(),
    ),
];
