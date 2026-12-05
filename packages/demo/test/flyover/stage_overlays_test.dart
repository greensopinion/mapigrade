// The overlays of the flyover (design D387 of flyover-terrain-pitch) and the
// scenarios "Stage 7 overlays" and "Loop stage" of the demo-app spec,
// requirement "Stage overlays".
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade_demo/src/flyover/stage_overlays.dart';
import 'package:mapigrade_demo/src/flyover/stage_widgets.dart';
import 'package:mapigrade_demo/src/flyover/stages.dart';

void main() {
  final stages = parseStages(File(stagesAsset).readAsStringSync());
  final stage9 = stages[0], stage7 = stages[1];

  MapigradeMarker marker(String key) =>
      stagePins(stages).markers
          .singleWhere((marker) => marker.key == ValueKey(key));

  Future<void> pump(WidgetTester tester, Widget child) =>
      tester.pumpWidget(MaterialApp(home: Center(child: child)));

  test('each stage has a polyline along its route', () {
    final polylines = stageRoutes(stages).polylines;
    expect(
      [for (final p in polylines) p.points],
      [for (final stage in stages) stage.route],
    );
  });

  test('the pins are upright with their tips on their coordinates', () {
    final markers = stagePins(stages).markers;
    // Stage 9 is a loop: one pin for its start and finish.
    expect(
      [for (final m in markers) m.key],
      const [
        ValueKey('start 9'),
        ValueKey('finish 7'),
        ValueKey('start 7'),
        ValueKey('finish 4'),
        ValueKey('start 4'),
      ],
    );
    for (final m in markers) {
      expect(m.alignment, Alignment.bottomCenter);
      expect(m.pitchAlignment, MarkerAlignment.viewport);
      expect(m.rotationAlignment, MarkerAlignment.viewport);
      expect(m.scaleWithPerspective, isFalse);
    }
    expect(marker('start 7').coordinate, stage7.startPoint);
    expect(marker('finish 7').coordinate, stage7.finishPoint);
    expect(marker('start 9').coordinate, stage9.startPoint);
  });

  testWidgets('the start pin of stage 7 has the bubble with its facts', (
    tester,
  ) async {
    await pump(tester, marker('start 7').child);
    for (final text in [
      'Tour de France Femmes avec Zwift 2026',
      'Stage 7',
      'La Voulte-sur-Rhône – Mont Ventoux',
      '146.8 km · Mountain',
      'Winner: Katarzyna Niewiadoma-Phinney',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    // The pin is below the bubble, so that its tip is the bottom center.
    expect(
      tester.getTopLeft(find.byType(StagePin)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.byType(StageBubble)).dy),
    );
    expect(tester.widget<StagePin>(find.byType(StagePin)).colors, const [
      startColor,
    ]);
  });

  testWidgets('the pin of the loop stage states that it starts and finishes', (
    tester,
  ) async {
    await pump(tester, marker('start 9').child);
    expect(find.text('Starts and finishes in Nice'), findsOneWidget);
    expect(tester.widget<StagePin>(find.byType(StagePin)).colors, const [
      startColor,
      finishColor,
    ]);
  });

  testWidgets('the rider has a marker only at a point', (tester) async {
    expect(riderMarkers(null), isEmpty);
    final rider = riderMarkers(stage7.route[10]).single;
    expect(rider.coordinate, stage7.route[10]);
    expect(rider.alignment, Alignment.center);
    await pump(tester, rider.child);
    expect(find.bySemanticsLabel('Rider'), findsOneWidget);
  });
}
