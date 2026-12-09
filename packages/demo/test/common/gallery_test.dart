import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade_demo/main.dart';
import 'package:mapigrade_demo/src/gallery.dart';

void main() {
  testWidgets('the gallery lists the showcases in order', (tester) async {
    // Tall enough that the list builds every entry.
    tester.view
      ..physicalSize = const Size(800, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: Gallery(showcases: demoShowcases)),
    );
    final titles = [
      for (final tile in tester.widgetList<ListTile>(find.byType(ListTile)))
        (tile.title! as Text).data,
    ];
    expect(titles, [
      'Flyover',
      'Inspect features',
      'Polylines',
      'Style overlay',
      'Pitch and markers',
      'Terrain',
      'Globe',
    ]);
  });
}
