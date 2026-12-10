// The license entries of the browser modules' notice files on web (design D456
// of the add-web-map change): the scenario "License page on web". The test
// serves the files of assets/web/licenses/ under the keys of a web build's
// asset bundle, because the test server has no asset manifest.
@TestOn('browser')
library;

import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/notices/third_party_notices.dart';
import 'package:mapigrade/src/notices/web_notices.dart';
import 'package:web/web.dart' as web;

/// Serves the keys under [webNoticeKeyPrefix] from test/web/modules/licenses/,
/// and records the keys it was asked for.
class WebNoticesBundle extends AssetBundle {
  final requestedKeys = <String>[];

  @override
  Future<ByteData> load(String key) async {
    requestedKeys.add(key);
    if (!key.startsWith(webNoticeKeyPrefix)) {
      throw FlutterError('not a notice key: $key');
    }
    return ByteData.sublistView((await fetch(key)).toDart.asUint8List());
  }

  @override
  Future<T> loadStructuredData<T>(
    String key,
    Future<T> Function(String value) parser,
  ) async => parser(await loadString(key));
}

Future<JSArrayBuffer> fetch(String key) async {
  final name = key.substring(webNoticeKeyPrefix.length);
  final response = await web.window
      .fetch(Uri.base.resolve('/web/modules/licenses/$name').toString().toJS)
      .toDart;
  if (!response.ok) throw FlutterError('${response.status} for $name');
  return response.arrayBuffer().toDart;
}

void main() {
  late List<String> files;
  setUpAll(() async {
    files = [
      for (final name
          in await spawnHybridCode(r'''
import 'dart:io';
import 'package:stream_channel/stream_channel.dart';
void hybridMain(StreamChannel channel) {
  channel.sink.add([
    for (final f in Directory('assets/web/licenses').listSync())
      if (f is File) f.uri.pathSegments.last,
  ]);
}
''').stream.first as List<Object?>)
        name! as String,
    ]..sort();
  });

  tearDown(LicenseRegistry.reset);

  test('the license page lists each notice file of the browser modules once, '
      'with its text, and reads none before the registry is read', () async {
    expect(files, isNotEmpty);
    final bundle = WebNoticesBundle();
    registerWebNotices(
      bundle,
      keys: (_) async => [for (final f in files) '$webNoticeKeyPrefix$f'],
    );
    await pumpEventQueue();
    expect(bundle.requestedKeys, isEmpty);

    final entries = await LicenseRegistry.licenses.toList();
    expect(entries, hasLength(files.length));
    final names = [for (final e in entries) e.packages.single];
    expect(names.toSet(), hasLength(files.length));
    for (final file in files) {
      final text = utf8.decode(
        (await fetch('$webNoticeKeyPrefix$file')).toDart.asUint8List(),
      );
      final entry =
          entries.singleWhere(
                (e) => e.packages.single == noticeName(file),
              )
              as LicenseEntryWithLineBreaks;
      expect(entry.text, text, reason: file);
    }
  });

  test('without browser modules, no FFI entry is listed', () async {
    registerWebNotices(WebNoticesBundle(), keys: (_) async => []);
    expect(await LicenseRegistry.licenses.toList(), isEmpty);
  });
}
