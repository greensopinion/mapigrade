// Mapigrade.isSupported and the tile cache's maximum size on web (task 2.3 of
// the add-web-map change).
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
  tearDown(() {
    webCapabilitiesOverride = null;
    browserModulesBundledOverride = null;
  });

  test('supported browser', () {
    expect(Mapigrade.isSupported, isTrue);
    expect(webCapabilities.gpu || webCapabilities.webgl2, isTrue);
  });

  testWidgets('unsupported platform', (tester) async {
    webCapabilitiesOverride = (gpu: false, webgl2: false);
    expect(Mapigrade.isSupported, isFalse);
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
    await pumpFor(tester, const Duration(milliseconds: 200));
    expect(errors, [isA<MapigradeCreateException>()]);
    expect(find.text('child'), findsOneWidget);
  });

  test('a package without browser modules is unsupported', () {
    browserModulesBundledOverride = false;
    expect(Mapigrade.isSupported, isFalse);
    browserModulesBundledOverride = null;
    webCapabilitiesOverride = (gpu: false, webgl2: true);
    expect(Mapigrade.isSupported, isTrue);
    webCapabilitiesOverride = (gpu: true, webgl2: false);
    expect(Mapigrade.isSupported, isTrue);
  });

  testWidgets('limit on web', (tester) async {
    Mapigrade.maximumCacheSizeBytes = 10 * 1024 * 1024;
    expect(Mapigrade.maximumCacheSizeBytes, 10 * 1024 * 1024);
    expect(() => Mapigrade.maximumCacheSizeBytes = -1, throwsArgumentError);
    expect(Mapigrade.maximumCacheSizeBytes, 10 * 1024 * 1024);
    final map = await createMap(tester);
    final events = recordEvents(map);
    map.loadStyleJson(backgroundStyle());
    await pumpUntil(tester, () => events.any((e) => e is StyleLoaded));
    await pumpChosenFrame(tester, map);
    expect(
      events.where((e) => e is RenderError || e is LoadingFailed),
      isEmpty,
    );
    map.dispose();
  });
}
