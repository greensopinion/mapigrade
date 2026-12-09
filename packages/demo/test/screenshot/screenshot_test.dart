import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade_demo/src/screenshot/screenshot.dart';

void main() {
  test('each scene is found by its name', () {
    expect(Scene.values.map((scene) => scene.name), [
      'pitch-and-markers',
      'terrain',
      'polylines',
      'flyover',
      'layer-polylines',
      'inspect',
      'globe',
    ]);
    for (final scene in Scene.values) {
      expect(Scene.named(scene.name), scene);
    }
  });

  test('a name that isn\'t a scene finds none', () {
    expect(Scene.named('moon'), isNull);
    expect(Scene.named(''), isNull);
    expect(Scene.named('Terrain'), isNull);
  });

  testWidgets('a boundary of the scene size gives a PNG of 780 x 1688 pixels', (
    tester,
  ) async {
    // A window smaller than the scene, as on a Mac whose display is lower
    // than 844 points.
    tester.view.physicalSize = const Size(800, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: sceneSize.width,
        maxWidth: sceneSize.width,
        minHeight: sceneSize.height,
        maxHeight: sceneSize.height,
        child: RepaintBoundary(
          key: key,
          child: const ColoredBox(color: Colors.red),
        ),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final size = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(await pngOf(boundary));
      final frame = await codec.getNextFrame();
      return (frame.image.width, frame.image.height);
    });
    expect(size, (780, 1688));
  });
}
