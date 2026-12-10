// Covers `test/native/core/feature_state_test.cpp`.
//
// The store encodes each member value again with jsonEncode, so the expected
// state has no spaces.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/overlay/feature_state_store.dart';

List<(String, String)> stateEntries(FeatureStateStore store) => [
  for (final (feature, state) in store.entries())
    (
      '${feature.sourceId}/${feature.sourceLayerId}/${feature.featureId}',
      state,
    ),
];

void main() {
  test('feature state merges keys', () {
    final store = FeatureStateStore();
    expect(
      store.set(const FeatureKey('s', '', '1'), '{"selected": true, "n": 1}'),
      isTrue,
    );
    expect(
      store.set(const FeatureKey('s', '', '1'), '{"n": {"a": [1, 2]}}'),
      isTrue,
    );
    expect(
      store.set(const FeatureKey('s', 'roads', '1'), '{"x": "y"}'),
      isTrue,
    );
    expect(stateEntries(store), [
      ('s//1', '{"n":{"a":[1,2]},"selected":true}'),
      ('s/roads/1', '{"x":"y"}'),
    ]);
    // Not an object: nothing changes.
    expect(store.set(const FeatureKey('s', '', '1'), '[1]'), isFalse);
    expect(store.set(const FeatureKey('s', '', '1'), '{"a": }'), isFalse);
    expect(stateEntries(store), hasLength(2));
    // An empty object adds no feature.
    expect(store.set(const FeatureKey('t', '', '2'), '{}'), isTrue);
    expect(stateEntries(store), hasLength(2));
  });

  test('feature state removals', () {
    final store = FeatureStateStore()
      ..set(const FeatureKey('s', '', '1'), '{"a": 1, "b": 2}')
      ..set(const FeatureKey('s', '', '2'), '{"a": 1}')
      ..set(const FeatureKey('s', 'l1', '3'), '{"a": 1}')
      ..set(const FeatureKey('s', 'l2', '4'), '{"a": 1}')
      ..set(const FeatureKey('t', '', '5'), '{"a": 1}');
    // One key, and the last key removes the feature.
    store
      ..remove('s', null, '1', 'a')
      ..remove('s', null, '2', 'a');
    expect(stateEntries(store), [
      ('s//1', '{"b":2}'),
      ('s/l1/3', '{"a":1}'),
      ('s/l2/4', '{"a":1}'),
      ('t//5', '{"a":1}'),
    ]);
    // A source layer, then a whole source.
    store.remove('s', 'l1', null, null);
    expect(stateEntries(store), hasLength(3));
    store.remove('s', null, null, null);
    expect(stateEntries(store), [('t//5', '{"a":1}')]);
    // A whole feature.
    store.remove('t', null, '5', null);
    expect(stateEntries(store), isEmpty);
  });

  test('feature state rejects text that is not an object', () {
    final store = FeatureStateStore();
    for (final text in [
      '',
      '  ',
      '{',
      '{} x',
      '{a: 1}',
      '{"a"',
      '{"a" 1}',
      '{"a": "b',
      '{"a": 1',
      '{"a": 1 x}',
      '{"a": 1} x',
    ]) {
      expect(
        store.set(const FeatureKey('s', '', '1'), text),
        isFalse,
        reason: text,
      );
    }
    expect(store.entries(), isEmpty);
    expect(
      store.set(const FeatureKey('s', '', '1'), ' { "a" : 1 , "b" : [2] } '),
      isTrue,
    );
    expect(stateEntries(store), hasLength(1));
  });

  test('feature state removal of a feature without state changes nothing', () {
    final store = FeatureStateStore()
      ..set(const FeatureKey('s', '', '1'), '{"a": 1}')
      ..remove('s', null, '2', 'a')
      ..remove('s', 'l', '1', null);
    expect(stateEntries(store), [('s//1', '{"a":1}')]);
  });
}
