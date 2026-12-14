// A lost WebGL2 context (design D486 of the adopt-ffi-0-202612-3 change).
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/map_texture_controller_web.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';

import 'web_test_support.dart';

void main() {
  setUpWebTests();
  setUpAll(() => backendOverride = WebBackend.webgl);
  tearDownAll(() => backendOverride = null);

  // The map is idle in the first case, and renders in the second.
  for (final moving in [false, true]) {
    testWidgets('a map renders again after its context was lost'
        '${moving ? ' while the camera moves' : ''}', (tester) async {
      final map = await createMap(tester);
      final events = recordEvents(map);
      map.loadStyleJson(backgroundStyle());
      await pumpUntil(tester, () => events.any((e) => e is MapIdle));
      await pumpChosenFrame(tester, map);
      final context = (map as WebMapTextureController).canvas.getContext(
        'webgl2',
      )!;
      final extension = context.callMethod<JSObject>(
        'getExtension'.toJS,
        'WEBGL_lose_context'.toJS,
      );
      bool lost() => context.callMethod<JSBoolean>('isContextLost'.toJS).toDart;
      var zoom = 1.0;
      int moveCamera() => map.setCamera(
        MapCamera(latitude: 5, longitude: 6, zoom: zoom += 0.01),
      );

      if (moving) moveCamera();
      extension.callMethod<JSAny?>('loseContext'.toJS);
      if (moving) moveCamera();
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(lost(), isTrue);
      final rendered = map.stats().renderedFrames;
      final seq = moveCamera();
      await pumpFor(tester, const Duration(milliseconds: 500));
      expect(map.stats().renderedFrames, rendered);

      extension.callMethod<JSAny?>('restoreContext'.toJS);
      final frame = await pumpChosenFrame(
        tester,
        map,
        where: (f) => f.seq == seq,
      );
      expect(lost(), isFalse);
      expect(frame.camera.zoom, closeTo(zoom, 1e-6));
      expect(map.stats().sessionAttachments, 2);
      expect(events.whereType<StyleLoaded>(), hasLength(1));
      expect(events.whereType<RenderError>(), isEmpty);
      map.dispose();
    });
  }
}
