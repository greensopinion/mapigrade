// The map's platform view on web (task 3.1 of the add-web-map change): the
// scenario "Flutter overlay above the map on web".
@TestOn('browser')
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';

import 'web_test_support.dart';

void main() {
  setUpWebTests();

  testWidgets('an overlay receives taps, and a drag outside pans the map', (
    tester,
  ) async {
    final camera = MapigradeCameraController();
    var styleLoaded = false;
    var overlayTaps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 300,
            child: MapigradeMap(
              style: StyleSource.json(backgroundStyle()),
              initialCamera: const MapigradeCamera(
                center: LatLng(37.77, -122.42),
                zoom: 10,
              ),
              cameraController: camera,
              onStyleLoaded: () => styleLoaded = true,
              children: [
                Align(
                  alignment: Alignment.topLeft,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => overlayTaps++,
                    child: const SizedBox(
                      key: Key('overlay'),
                      width: 60,
                      height: 60,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await pumpUntil(tester, () => styleLoaded, reason: 'style loaded');
    await pumpFor(tester, const Duration(milliseconds: 300));
    expect(find.byType(HtmlElementView), findsOneWidget);

    await tester.tap(find.byKey(const Key('overlay')));
    await pumpFor(tester, const Duration(milliseconds: 400));
    expect(overlayTaps, 1);
    final before = camera.camera.center!;

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MapigradeMap)),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 10; ++i) {
      await gesture.moveBy(const Offset(10, 0));
      await pumpFor(tester, const Duration(milliseconds: 20));
    }
    await pumpFor(tester, const Duration(milliseconds: 200));
    await gesture.up();
    await pumpFor(tester, const Duration(milliseconds: 500));
    expect(overlayTaps, 1);
    expect(camera.camera.center!.longitude, lessThan(before.longitude - 0.01));
  });
}
