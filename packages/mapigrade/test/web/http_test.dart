// Header rules, the default User-Agent and asset:// URLs on web (design D455
// of the add-web-map change).
@TestOn('browser')
library;

import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';

import 'web_test_support.dart';

void main() {
  setUpWebTests();

  // The server's base URL, and the GET requests it received.
  late String server;
  final requests = <Map<Object?, Object?>>[];
  setUpAll(() async {
    final base = Completer<String>();
    spawnHybridUri('header_server.dart').stream.listen((message) {
      if (message is String) {
        base.complete(message);
      } else {
        requests.add(message! as Map<Object?, Object?>);
      }
    });
    server = await base.future;
  });

  testWidgets('header rule and default User-Agent on web', (tester) async {
    requests.clear();
    final map = (await tester.runAsync(
      () => MapTextureController.create(
        pixelRatio: 1,
        defaultUserAgent: 'ExampleApp/1.2',
        httpHeaders: [
          (url: 'http://127.0.0.1:*/**', headers: {'X-Access-Key': 'k1'}),
        ],
      ),
    ))!;
    map.resize(const Size(300, 200), 1);
    final events = recordEvents(map);
    map.setCamera(const MapCamera(latitude: 0, longitude: 0, zoom: 2));
    map.loadStyleUrl('$server/style.json');
    await pumpUntil(
      tester,
      () =>
          requests.where((r) => '${r['path']}'.startsWith('/tiles/')).length >=
          4,
      reason: 'tile requests',
    );
    await pumpUntil(
      tester,
      () => events.any((e) => e is MapIdle),
      reason: 'idle',
    );
    await pumpChosenFrame(tester, map);
    expect(requests.first['path'], '/style.json');
    for (final request in requests) {
      expect(request['key'], 'k1', reason: '${request['path']}');
      expect(request['userAgent'], isNot(contains('ExampleApp')));
    }
    expect(
      events.where((e) => e is LoadingFailed || e is RenderError),
      isEmpty,
    );
    map.dispose();
  });

  testWidgets('the first matching rule applies', (tester) async {
    requests.clear();
    final map = await createMap(
      tester,
      httpHeaders: [
        (url: 'http://127.0.0.1:*/tiles/**', headers: {'X-Access-Key': 'k1'}),
        (url: 'http://127.0.0.1:*/*.png', headers: {'X-Access-Key': 'k2'}),
        (url: '**/tiles/**', headers: {'X-Access-Key': 'k3'}),
      ],
    );
    map.loadStyleUrl('$server/style.json');
    await pumpUntil(
      tester,
      () => requests.any((r) => '${r['path']}'.startsWith('/tiles/')),
      reason: 'a tile request',
    );
    for (final request in requests) {
      expect(
        request['key'],
        request['path'] == '/style.json' ? isNull : 'k1',
        reason: '${request['path']}',
      );
    }
    map.dispose();
  });

  group('asset URLs', () {
    setUp(() {
      assetBaseOverride = Uri.base.resolve('/web/fixtures/').toString();
    });

    test('resolve against the web build\'s assets', () {
      final base = assetBase;
      expect(resolveAssetUrl('asset://style.json'), '${base}style.json');
      expect(
        resolveAssetUrl('pmtiles://asset://assets/t.pmtiles'),
        'pmtiles://${base}assets/t.pmtiles',
      );
      expect(
        resolveAssetUrl('asset://fonts/{fontstack}/{range}.pbf'),
        '${base}fonts/{fontstack}/{range}.pbf',
      );
      expect(resolveAssetUrl('https://example.com/a'), 'https://example.com/a');
      expect(
        resolveStyleAssets({
          'sprite': 'asset://sprites/s',
          'sources': {
            'a': {
              'tiles': ['asset://tiles/{z}.png'],
            },
          },
        }),
        {
          'sprite': '${base}sprites/s',
          'sources': {
            'a': {
              'tiles': ['${base}tiles/{z}.png'],
            },
          },
        },
      );
    });

    testWidgets('asset style on web', (tester) async {
      final map = await createMap(tester);
      final events = recordEvents(map);
      map.loadStyleUrl('asset://style.json');
      await pumpUntil(tester, () => events.any((e) => e is StyleLoaded));
      await pumpChosenFrame(tester, map);
      map.loadStyleUrl('asset://missing.json');
      await pumpUntil(tester, () => events.any((e) => e is LoadingFailed));
      expect(
        events.whereType<LoadingFailed>().single.message,
        contains('asset://missing.json'),
      );
      map.dispose();
    });
  });
}
