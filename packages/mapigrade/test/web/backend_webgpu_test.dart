// The scenarios "Chrome with WebGPU" and "Second map on the page" of the
// requirement "Backends on web" (design D453 of the add-web-map change). Each
// test file runs in its own page.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';

import 'web_test_support.dart';

void main() {
  setUpWebTests();

  testWidgets('Chrome with WebGPU, and a second map on the page', (
    tester,
  ) async {
    // Chrome on CI's Linux runners has no WebGPU adapter.
    if ((await tester.runAsync(chooseBackend)) != WebBackend.webgpu) {
      markTestSkipped('the browser gives no WebGPU adapter');
      return;
    }
    final first = await createMap(tester);
    first.loadStyleJson(backgroundStyle());
    await pumpChosenFrame(tester, first);
    final module = (await tester.runAsync(loadWebModule))!;
    expect(module.backend, WebBackend.webgpu);
    expect(moduleLoadsForTesting, 1);

    final second = await createMap(tester);
    second.loadStyleJson(backgroundStyle('#a02060'));
    await pumpChosenFrame(tester, second);
    expect((await tester.runAsync(loadWebModule))!.backend, WebBackend.webgpu);
    expect(moduleLoadsForTesting, 1);

    final resources = loadedResources();
    expect(resources.where((url) => url.contains('/modules/webgl/')), isEmpty);
    expect(
      resources.where(
        (url) => url.endsWith('/webgpu/maplibre_native_ffi_bg.wasm'),
      ),
      hasLength(1),
    );
    first.dispose();
    second.dispose();
  });
}
