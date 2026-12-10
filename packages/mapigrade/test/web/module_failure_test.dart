// The scenario "Modules fail to load" of the requirement "Backends on web"
// (design D453 of the add-web-map change).
@TestOn('browser')
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';

import 'web_test_support.dart';

void main() {
  setUpWebTests();
  moduleDirectoryOverride = (backend) =>
      Uri.base.resolve('/web/no-modules/${backend.name}/').toString();

  testWidgets('a map reports one MapigradeCreateException', (tester) async {
    Object? error;
    await tester.runAsync(() async {
      try {
        await MapTextureController.create(pixelRatio: 1);
      } on Object catch (e) {
        error = e;
      }
    });
    expect(error, isA<MapTextureException>());
    expect(moduleLoadsForTesting, 1);

    final errors = <MapigradeException>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MapigradeMap(
          style: StyleSource.json(backgroundStyle()),
          initialCamera: const MapigradeCamera(zoom: 3),
          onError: errors.add,
          children: const [Text('child')],
        ),
      ),
    );
    await pumpUntil(tester, () => errors.isNotEmpty);
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(errors, [isA<MapigradeCreateException>()]);
    expect(find.text('child'), findsOneWidget);
    // A later map loads again, and fails again.
    expect(moduleLoadsForTesting, 2);
  });
}
