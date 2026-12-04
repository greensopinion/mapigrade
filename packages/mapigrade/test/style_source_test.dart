import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/style_source.dart';

import 'map/fake_map_controller.dart';

class _RecordingMap extends FakeMapController {
  final loads = <String>[];

  @override
  void loadStyleUrl(String url) => loads.add('url $url');

  @override
  void loadStyleJson(String json) => loads.add('json $json');
}

void main() {
  test('a URL and a document with the same text differ', () {
    expect(const StyleSource.url('a'), const StyleSource.url('a'));
    expect(
      const StyleSource.url('a').hashCode,
      const StyleSource.url('a').hashCode,
    );
    expect(const StyleSource.url('a'), isNot(const StyleSource.json('a')));
    expect(const StyleSource.url('a'), isNot(const StyleSource.url('b')));
  });

  test('loads a URL and a document with their own calls', () {
    final map = _RecordingMap();
    loadStyleSource(map, const StyleSource.url('https://example.com/s.json'));
    loadStyleSource(map, const StyleSource.json('{}'));
    expect(map.loads, ['url https://example.com/s.json', 'json {}']);
  });
}
