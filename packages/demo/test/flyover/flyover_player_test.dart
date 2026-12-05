// The player's warm-up pass, the recording mode's wait at the start (design
// D145 of the readme-demo-recording change), and one jump in flight at a time
// (design D388 of flyover-terrain-pitch).
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade_demo/src/flyover/flyover.dart';
import 'package:mapigrade_demo/src/flyover/flyover_player.dart';
import 'package:mapigrade_demo/src/flyover/stages.dart';

/// A map that records the cameras it is sent. A jump completes at once, or
/// with [hold], when [release] is called.
class _Map {
  final sent = <MapigradeCamera>[];
  bool hold = false;
  final _held = <Completer<void>>[];

  MapigradeCamera get camera => sent.last;

  Future<void> jumpTo(MapigradeCamera camera) {
    sent.add(camera);
    if (!hold) return Future.value();
    final completer = Completer<void>();
    _held.add(completer);
    return completer.future;
  }

  void release() {
    for (final completer in _held) {
      completer.complete();
    }
    _held.clear();
  }
}

void main() {
  final stages = parseStages(File(stagesAsset).readAsStringSync());
  final flyover = Flyover.build(stages, viewport: const Size(1200, 800));

  FlyoverPlayer playerOf(_Map map) {
    final player = FlyoverPlayer(vsync: const TestVSync(), jumpTo: map.jumpTo);
    addTearDown(player.dispose);
    return player;
  }

  void expectCamera(_Map map, FlyoverCamera expected) =>
      expect(map.camera, expected);

  testWidgets('a warm-up of 31 s waits at the start, then plays from 0', (
    tester,
  ) async {
    final controller = _Map();
    final player = playerOf(controller);

    player.play(
      flyover,
      warmUp: const Duration(seconds: 31),
      waitAfterWarmUp: true,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(player.phase, FlyoverPhase.warmingUp);
    expectCamera(controller, flyover.cameraAt(const Duration(seconds: 30)));

    await tester.pump(const Duration(seconds: 2));
    expect(player.phase, FlyoverPhase.waiting);
    expect(player.isActive, isTrue);
    expect(player.rider.value, isNull);
    expectCamera(controller, flyover.cameraAt(Duration.zero));

    // Waiting doesn't move the camera.
    await tester.pump(const Duration(seconds: 5));
    expect(player.phase, FlyoverPhase.waiting);
    expectCamera(controller, flyover.cameraAt(Duration.zero));

    player.start();
    await tester.pump();
    expect(player.phase, FlyoverPhase.playing);
    expectCamera(controller, flyover.cameraAt(Duration.zero));
    await tester.pump(const Duration(seconds: 10));
    expectCamera(controller, flyover.cameraAt(const Duration(seconds: 10)));
    expect(player.rider.value, flyover.riderAt(const Duration(seconds: 10)));
    player.stop();
  });

  testWidgets('a warm-up of the whole flyover plays again from 0', (
    tester,
  ) async {
    final controller = _Map();
    final player = playerOf(controller);

    player.play(flyover, warmUp: flyover.duration);
    await tester.pump();
    await tester.pump(flyover.duration);
    expect(player.phase, FlyoverPhase.playing);
    expectCamera(controller, flyover.cameraAt(Duration.zero));
    await tester.pump(const Duration(seconds: 4));
    expectCamera(controller, flyover.cameraAt(const Duration(seconds: 4)));
    player.stop();
  });

  testWidgets('without a warm-up the run starts at once', (tester) async {
    final controller = _Map();
    final player = playerOf(controller);

    player.play(flyover);
    expect(player.phase, FlyoverPhase.playing);
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    expectCamera(controller, flyover.cameraAt(const Duration(seconds: 4)));

    // start() does nothing outside the wait.
    player.start();
    expect(player.phase, FlyoverPhase.playing);
    player.stop();
  });

  testWidgets('a tick sends no camera while a jump is in flight', (
    tester,
  ) async {
    final map = _Map()..hold = true;
    final player = playerOf(map);

    player.play(flyover);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(map.sent, hasLength(1));
    // The rider and the stage follow the time, not the jumps.
    await tester.pump(const Duration(seconds: 9));
    expect(map.sent, hasLength(1));
    expect(player.rider.value, flyover.riderAt(const Duration(seconds: 10)));

    map.release();
    await tester.pump(const Duration(seconds: 1));
    expect(map.sent, hasLength(2));
    expectCamera(map, flyover.cameraAt(const Duration(seconds: 11)));
    player.stop();
  });

  testWidgets('the wait at the start sends its camera during a jump', (
    tester,
  ) async {
    final map = _Map()..hold = true;
    final player = playerOf(map);

    player.play(
      flyover,
      warmUp: const Duration(seconds: 2),
      waitAfterWarmUp: true,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(player.phase, FlyoverPhase.waiting);
    expectCamera(map, flyover.cameraAt(Duration.zero));

    // The jump of the warm-up pass completes after the wait began; the run
    // doesn't send a camera until the wait's jump completes.
    map.release();
    player.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expectCamera(map, flyover.cameraAt(const Duration(seconds: 1)));
    player.stop();
  });
}
