// The net feature state of a map's feature-state calls, which the map sets
// again after each style load and after an overlay's source is added again. A
// port of `src/core/feature_state.h` for web (design D458 of the
// add-web-map-features change).
import 'dart:collection';
import 'dart:convert';

/// A feature that has state.
final class FeatureKey implements Comparable<FeatureKey> {
  /// The feature [featureId] of [sourceId] and, for a source with layers,
  /// [sourceLayerId]; empty for a source without layers.
  const FeatureKey(this.sourceId, this.sourceLayerId, this.featureId);

  /// The source.
  final String sourceId;

  /// The source layer, or empty.
  final String sourceLayerId;

  /// The feature's ID as text.
  final String featureId;

  @override
  int compareTo(FeatureKey other) {
    var order = sourceId.compareTo(other.sourceId);
    if (order != 0) return order;
    order = sourceLayerId.compareTo(other.sourceLayerId);
    return order != 0 ? order : featureId.compareTo(other.featureId);
  }

  @override
  bool operator ==(Object other) =>
      other is FeatureKey && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(sourceId, sourceLayerId, featureId);

  @override
  String toString() => '$sourceId/$sourceLayerId/$featureId';
}

/// The feature state that the application set, as the map keeps it.
final class FeatureStateStore {
  // Each feature's members, as JSON values, by key.
  final _features = SplayTreeMap<FeatureKey, SplayTreeMap<String, String>>();

  /// Merges the members of the JSON object [stateJson] into the state of
  /// [feature]. Returns false and changes nothing when [stateJson] isn't a
  /// JSON object.
  bool set(FeatureKey feature, String stateJson) {
    final Object? state;
    try {
      state = jsonDecode(stateJson);
    } on FormatException {
      return false;
    }
    if (state is! Map<String, Object?>) return false;
    final stored = _features.putIfAbsent(feature, SplayTreeMap.new);
    for (final MapEntry(:key, :value) in state.entries) {
      stored[key] = jsonEncode(value);
    }
    if (stored.isEmpty) _features.remove(feature);
    return true;
  }

  /// Removes the member [key] of the feature's state, or without [key], all
  /// of its state. Without [featureId], removes the state of every feature of
  /// the source layer, or without [sourceLayerId], of the source.
  void remove(
    String sourceId,
    String? sourceLayerId,
    String? featureId,
    String? key,
  ) {
    if (featureId == null) {
      _features.removeWhere(
        (feature, _) =>
            feature.sourceId == sourceId &&
            (sourceLayerId == null || feature.sourceLayerId == sourceLayerId),
      );
      return;
    }
    final feature = FeatureKey(sourceId, sourceLayerId ?? '', featureId);
    final members = _features[feature];
    if (members == null) return;
    if (key == null) {
      _features.remove(feature);
      return;
    }
    members.remove(key);
    if (members.isEmpty) _features.remove(feature);
  }

  /// Each feature that has state, with its state as a JSON object.
  List<(FeatureKey, String)> entries() => [
    for (final MapEntry(key: feature, value: members) in _features.entries)
      (
        feature,
        '{${[for (final MapEntry(:key, :value) in members.entries) '${jsonEncode(key)}:$value'].join(',')}}',
      ),
  ];
}
