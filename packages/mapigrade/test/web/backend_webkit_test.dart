// The scenario "Safari" of the requirement "Backends on web" (design D453 of
// the add-web-map change), with Safari's user agent in Chrome.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';

import 'web_test_support.dart';

const _safari =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/26.1 Safari/605.1.15';

void main() {
  setUpWebTests();

  test('WebKit is told apart by its user agent', () {
    expect(isWebKit(_safari), isTrue);
    // Chrome on iOS runs on WebKit.
    expect(
      isWebKit(
        'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) '
        'AppleWebKit/605.1.15 (KHTML, like Gecko) CriOS/131.0.0.0 '
        'Mobile/15E148 Safari/604.1',
      ),
      isTrue,
    );
    expect(
      isWebKit(
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      ),
      isFalse,
    );
    expect(
      isWebKit(
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:133.0) '
        'Gecko/20100101 Firefox/133.0',
      ),
      isFalse,
    );
    expect(
      isWebKit(
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0',
      ),
      isFalse,
    );
  });

  testWidgets('Safari renders with WebGL2, though it offers WebGPU', (
    tester,
  ) async {
    userAgentOverride = _safari;
    final map = await createMap(tester);
    map.loadStyleJson(backgroundStyle());
    await pumpChosenFrame(tester, map);
    expect((await tester.runAsync(loadWebModule))!.backend, WebBackend.webgl);
    expect(
      loadedResources().where((url) => url.contains('/modules/webgpu/')),
      isEmpty,
    );
    map.dispose();
  });
}
