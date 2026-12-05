// The flyover's camera (design D118, and D383 and D384 of
// flyover-terrain-pitch) and the scenarios "Deterministic camera", "Stage
// order", "Pitch during the turns" and "Altitude on a climb" of the demo-app
// spec, requirement "Flyover".
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_map/flutter_map.dart' show Epsg3857;
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mapigrade_demo/src/flyover/flyover.dart';
import 'package:mapigrade_demo/src/flyover/stages.dart';

const _viewport = Size(1200, 800);

/// How far the rider may drift from the camera's center, in pixels at
/// [followZoom].
const _maxDrift = 800 * maxDrift;

/// [p] in pixels at [followZoom].
Offset _px(LatLng p) => const Epsg3857().latLngToOffset(p, followZoom);

/// The direction up the screen of [camera], in the pixels of [_px].
Offset _up(FlyoverCamera camera) {
  final radians = camera.bearing! * math.pi / 180;
  return Offset(math.sin(radians), -math.cos(radians));
}

/// The distance in metres from [p] to the polyline [route].
double _distanceToRoute(LatLng p, List<LatLng> route) {
  final cosLat = math.cos(p.latitudeInRad);
  Offset xy(LatLng q) => Offset(
    (q.longitude - p.longitude) * cosLat * 111320,
    (q.latitude - p.latitude) * 111320,
  );
  var best = double.infinity;
  for (var i = 1; i < route.length; i++) {
    final a = xy(route[i - 1]), b = xy(route[i]);
    final ab = b - a;
    final l2 = ab.distanceSquared;
    final t = l2 == 0
        ? 0.0
        : ((-a.dx * ab.dx - a.dy * ab.dy) / l2).clamp(0.0, 1.0);
    best = math.min(best, (a + ab * t).distance);
  }
  return best;
}

double _turn(double a, double b) {
  final d = (b - a + 180) % 360 - 180;
  return d.abs();
}

void main() {
  final stages = parseStages(File(stagesAsset).readAsStringSync());
  final flyover = Flyover.build(stages, viewport: _viewport);
  const distance = Distance();

  Iterable<(int, Segment)> indexed() => flyover.segments.indexed;
  Duration mid(int i) => flyover.startOf(i) + flyover.segments[i].duration ~/ 2;
  Duration end(int i) => flyover.startOf(i) + flyover.segments[i].duration;
  List<int> follows() => [
    for (final (i, s) in indexed())
      if (s.kind == SegmentKind.followRoute) i,
  ];

  test('the same time and viewport give the same camera', () {
    final again = Flyover.build(stages, viewport: _viewport);
    for (var ms = 0; ms <= flyover.duration.inMilliseconds; ms += 250) {
      final t = Duration(milliseconds: ms);
      expect(again.cameraAt(t), flyover.cameraAt(t), reason: '$t');
    }
  });

  test('the stages come in the order of the data and end at Dijon', () {
    final order = <int>[];
    for (final s in flyover.segments) {
      if (order.isEmpty || order.last != s.stage) order.add(s.stage);
    }
    expect(order, [9, 7, 4]);

    final first = flyover.cameraAt(Duration.zero);
    expect(
      distance.distance(first.center!, stages.first.startPoint),
      lessThan(1),
    );
    expect(first.zoom, streetZoom - 1);
    expect(first.bearing, 0);
    expect(first.pitch, 0);
    expect(first.padding, EdgeInsets.zero);

    final last = flyover.cameraAt(flyover.duration);
    expect(flyover.segments.last.kind, SegmentKind.holdAtFinish);
    expect(flyover.segments.last.stage, 4);
    expect(
      distance.distance(last.center!, stages.last.finishPoint),
      lessThan(1),
    );
    expect(last.zoom, streetZoom - 1);
    expect(last.bearing, 0);
    expect(last.pitch, 0);
    expect(
      flyover.cameraAt(flyover.duration + const Duration(seconds: 5)),
      last,
    );
  });

  test(
    'each stage shows its start, its route and, unless a loop, its finish',
    () {
      List<SegmentKind> kinds(int stage) => [
        for (final s in flyover.segments)
          if (s.stage == stage && s.kind != SegmentKind.toNextStart) s.kind,
      ];
      const route = [
        SegmentKind.holdAtStart,
        SegmentKind.turnToRoute,
        SegmentKind.followRoute,
        SegmentKind.turnToNorth,
      ];
      // Stage 9 is Nice to Nice: its finish is skipped.
      expect(kinds(9), route);
      expect(kinds(7), [...route, SegmentKind.holdAtFinish]);
      expect(kinds(4), [...route, SegmentKind.holdAtFinish]);
    },
  );

  test('the camera follows each route at z16, pitched, over the rider', () {
    expect(followZoom, 16);
    expect(followPitch, 65);
    expect(follows(), hasLength(stages.length));
    for (final (n, i) in follows().indexed) {
      final stage = stages[n];
      final s = flyover.segments[i];
      expect(s.stage, stage.number);
      LatLng rider(Duration t) => flyover.riderAt(t)!;

      expect(
        distance.distance(rider(flyover.startOf(i)), stage.route.first),
        lessThan(5),
      );
      expect(
        distance.distance(
          rider(end(i) - const Duration(milliseconds: 1)),
          stage.route.last,
        ),
        lessThan(5),
      );
      for (var ms = 0; ms < s.duration.inMilliseconds; ms += 200) {
        final t = flyover.startOf(i) + Duration(milliseconds: ms);
        final camera = flyover.cameraAt(t);
        // A camera's zoom is of 512-pixel tiles.
        expect(camera.zoom, followZoom - 1);
        expect(camera.pitch, followPitch);
        // The padding puts the center, and the rider with it, 0.2 of the
        // height below the middle.
        expect(
          camera.padding,
          const EdgeInsets.only(top: 2 * riderBelowCenter * 800),
        );
        // The rider moves on chords between samples 16 px (about 28 m)
        // apart, which cut a hairpin's corner by a few metres.
        expect(
          _distanceToRoute(rider(t), stage.route),
          lessThan(10),
          reason: 'stage ${stage.number} at $ms ms',
        );
        // At the center, where the drone's smoothing lets it drift.
        expect(
          (_px(rider(t)) - _px(camera.center!)).distance,
          lessThanOrEqualTo(_maxDrift + 0.5),
          reason: 'stage ${stage.number} at $ms ms',
        );
      }
    }
  });

  test('the rider is shown only while the flyover follows a route', () {
    for (final (i, s) in indexed()) {
      for (final t in [flyover.startOf(i), mid(i)]) {
        final rider = flyover.riderAt(t);
        if (s.kind != SegmentKind.followRoute) {
          expect(rider, isNull, reason: '${s.stage} ${s.kind}');
        } else {
          expect(rider, isNotNull, reason: '${s.stage} ${s.kind}');
        }
      }
    }
  });

  test('the rider travels up the screen', () {
    for (final (n, i) in follows().indexed) {
      final s = flyover.segments[i];
      var up = 0, samples = 0;
      for (var ms = 0; ms + 500 < s.duration.inMilliseconds; ms += 200) {
        final t = flyover.startOf(i) + Duration(milliseconds: ms);
        final later = flyover.riderAt(t + const Duration(milliseconds: 500))!;
        // Where the rider will be in 0.5 s, on the ground.
        final move = _px(later) - _px(flyover.riderAt(t)!);
        if (move.distance < 1) continue;
        samples++;
        // Within 60° of the camera's bearing: the drone rounds tight bends
        // rather than turning with the road, so the rider briefly moves
        // diagonally.
        final ahead = _up(flyover.cameraAt(t));
        final along = move.dx * ahead.dx + move.dy * ahead.dy;
        if (along > move.distance * math.cos(math.pi / 3)) up++;
      }
      expect(samples, greaterThan(0));
      expect(
        up / samples,
        greaterThan(0.9),
        reason: 'stage ${stages[n].number}: $up of $samples',
      );
    }
  });

  test('the pitch changes gradually in the turns', () {
    for (final (i, s) in indexed()) {
      if (s.kind != SegmentKind.turnToRoute &&
          s.kind != SegmentKind.turnToNorth) {
        continue;
      }
      final toRoute = s.kind == SegmentKind.turnToRoute;
      expect(flyover.cameraAt(flyover.startOf(i)).pitch, toRoute ? 0 : 65);
      expect(flyover.cameraAt(end(i)).pitch, toRoute ? 65 : 0);
      const dt = Duration(milliseconds: 100);
      for (var t = flyover.startOf(i); t + dt <= end(i); t += dt) {
        final a = flyover.cameraAt(t).pitch!,
            b = flyover.cameraAt(t + dt).pitch!;
        // Monotonic, and at most 7° in 100 ms: the easing's fastest rate is
        // 3 times the mean rate of 65° in 3 s.
        expect(toRoute ? b - a : a - b, inInclusiveRange(0, 7), reason: '$t');
      }
    }
  });

  test('the altitude follows the route\'s elevation without a jump', () {
    for (final (n, i) in follows().indexed) {
      final stage = stages[n];
      const dt = Duration(milliseconds: 100);
      for (var t = flyover.startOf(i); t + dt <= end(i); t += dt) {
        final a = flyover.cameraAt(t).centerAltitude!;
        final b = flyover.cameraAt(t + dt).centerAltitude!;
        // The rider covers at most 85 m in 100 ms.
        expect((b - a).abs(), lessThan(15), reason: 'stage ${stage.number} $t');
      }
    }
    // On stage 7 the camera ends near the elevation of Mont Ventoux's finish.
    final ventoux = follows()[1];
    expect(
      flyover.cameraAt(end(ventoux)).centerAltitude,
      closeTo(stages[1].elevations.last, 60),
    );
    expect(
      flyover.cameraAt(flyover.startOf(ventoux)).centerAltitude,
      closeTo(stages[1].elevations.first, 60),
    );
  });

  test('the map turns no faster than the maximum turn rate', () {
    for (final i in follows()) {
      final s = flyover.segments[i];
      const dt = Duration(milliseconds: 100);
      for (var t = flyover.startOf(i); t + dt <= end(i); t += dt) {
        final turn = _turn(
          flyover.cameraAt(t).bearing!,
          flyover.cameraAt(t + dt).bearing!,
        );
        expect(
          turn,
          lessThanOrEqualTo(maxTurnRate * 0.1 + 0.5),
          reason: 'stage ${s.stage} at $t',
        );
      }
    }
  });

  test('the drone turns and moves smoothly', () {
    for (final i in follows()) {
      final s = flyover.segments[i];
      // Measured over 100 ms steps, from rate changes between steps.
      const dt = Duration(milliseconds: 100);
      double? lastTurn;
      Offset? lastMove;
      var maxTurnChange = 0.0, maxMoveChange = 0.0;
      for (var t = flyover.startOf(i); t + dt <= end(i); t += dt) {
        final a = flyover.cameraAt(t), b = flyover.cameraAt(t + dt);
        // Degrees per second, signed.
        final turn = ((b.bearing! - a.bearing! + 180) % 360 - 180) * 10;
        // Pixels per second at the follow zoom.
        final moveRate = (_px(b.center!) - _px(a.center!)) * 10;
        if (lastTurn != null) {
          maxTurnChange = math.max(maxTurnChange, (turn - lastTurn).abs() * 10);
          maxMoveChange = math.max(
            maxMoveChange,
            (moveRate - lastMove!).distance * 10,
          );
        }
        lastTurn = turn;
        lastMove = moveRate;
      }
      // The turn rate and the speed change gradually: no jerk on tight
      // corners. (A camera locked to the road reaches thousands of px/s².)
      expect(maxTurnChange, lessThan(15), reason: 'stage ${s.stage} deg/s²');
      expect(maxMoveChange, lessThan(200), reason: 'stage ${s.stage} px/s²');
    }
  });

  test('the map is north up before it moves on', () {
    for (final (i, s) in indexed()) {
      if (s.kind == SegmentKind.turnToNorth) {
        expect(flyover.cameraAt(end(i)).bearing, closeTo(0, 1e-9));
      }
      if (s.kind == SegmentKind.toNextStart ||
          s.kind == SegmentKind.holdAtFinish) {
        for (final t in [flyover.startOf(i), mid(i), end(i)]) {
          expect(flyover.cameraAt(t).bearing, closeTo(0, 1e-9), reason: '$t');
          expect(flyover.cameraAt(t).pitch, 0, reason: '$t');
        }
      }
    }
  });

  test('a move between stages dips the zoom so both ends fit mid-way', () {
    final moves = [
      for (final (i, s) in indexed())
        if (s.kind == SegmentKind.toNextStart) i,
    ];
    expect(moves, hasLength(2));
    for (final i in moves) {
      final s = flyover.segments[i];
      final camera = flyover.cameraAt(mid(i));
      expect(s.zoomDip, greaterThan(0));
      expect(camera.zoom, lessThan(s.from.zoom! - 1));
      expect(camera.zoom, lessThan(s.to.zoom! - 1));

      // At mid-way both the place it leaves and the next start are on
      // screen: the camera is north up from straight above, and its zoom is
      // of 512-pixel tiles.
      const crs = Epsg3857();
      final center = crs.latLngToOffset(camera.center!, camera.zoom! + 1);
      for (final point in [s.from.center!, s.to.center!]) {
        final offset = crs.latLngToOffset(point, camera.zoom! + 1) - center;
        expect(offset.dx.abs(), lessThanOrEqualTo(_viewport.width / 2));
        expect(offset.dy.abs(), lessThanOrEqualTo(_viewport.height / 2));
      }
    }
  });

  test('the camera is continuous between segments', () {
    for (final (i, s) in indexed().skip(1)) {
      final previous = flyover.segments[i - 1];
      expect(s.from, previous.to, reason: '$i');
      final t = flyover.startOf(i);
      final before = flyover.cameraAt(t - const Duration(milliseconds: 1));
      final after = flyover.cameraAt(t);
      expect(
        distance.distance(before.center!, after.center!),
        lessThan(50),
        reason: '$i ${s.kind}',
      );
      expect(_turn(before.bearing!, after.bearing!), lessThan(1), reason: '$i');
      expect((before.pitch! - after.pitch!).abs(), lessThan(1), reason: '$i');
    }
  });
}
