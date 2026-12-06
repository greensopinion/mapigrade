import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../json_equality.dart';

enum _Kind { json, geoJsonMap, geoJsonText, geoJsonBytes }

/// A source that a `MapigradeStyleOverlay` adds to the style of a map.
///
/// Two sources are equal when they were made with the same constructor, their
/// `options` or `source` are equal as JSON values, and, for the GeoJSON
/// constructors, their `data` is the identical object. A style overlay sends
/// the data of a GeoJSON source to the map only when the data isn't the
/// identical object that it last sent: pass a new object for new data. Data
/// that is changed in place isn't sent again.
@immutable
final class OverlaySource {
  /// A source of any type that the MapLibre style specification defines,
  /// such as `raster`, `vector` or `raster-dem`, as it would appear in the
  /// `sources` of a style document. A GeoJSON source whose data is at a URL
  /// is such a source: `{'type': 'geojson', 'data': 'https://…'}`. The map
  /// replaces the source when [source] changes.
  const OverlaySource.json(Map<String, Object?> source)
    : this._(_Kind.json, source, null);

  /// A `geojson` source whose data is the GeoJSON object [data], such as a
  /// `FeatureCollection`. [options] are the members of the source other than
  /// `type` and `data`, such as `cluster`, `lineMetrics` or `promoteId`.
  ///
  /// The style overlay encodes [data] when it is built with it, on the
  /// calling isolate. For data that takes long to encode, encode it on
  /// another isolate and use [OverlaySource.geoJsonBytes].
  const OverlaySource.geoJsonMap(
    Map<String, Object?> data, {
    Map<String, Object?> options = const {},
  }) : this._(_Kind.geoJsonMap, options, data);

  /// A `geojson` source whose data is the GeoJSON text [data]. [data] is
  /// never read as a URL; for data at a URL, use [OverlaySource.json].
  /// [options] are as for [OverlaySource.geoJsonMap].
  const OverlaySource.geoJsonText(
    String data, {
    Map<String, Object?> options = const {},
  }) : this._(_Kind.geoJsonText, options, data);

  /// A `geojson` source whose data is the UTF-8 encoded GeoJSON text [data].
  /// [options] are as for [OverlaySource.geoJsonMap].
  const OverlaySource.geoJsonBytes(
    Uint8List data, {
    Map<String, Object?> options = const {},
  }) : this._(_Kind.geoJsonBytes, options, data);

  const OverlaySource._(this._kind, this._json, this._data);

  final _Kind _kind;
  // The source of `json`, the options of the GeoJSON constructors.
  final Map<String, Object?> _json;
  final Object? _data;

  @override
  bool operator ==(Object other) =>
      other is OverlaySource &&
      other._kind == _kind &&
      identical(other._data, _data) &&
      jsonEquals(other._json, _json);

  @override
  int get hashCode => Object.hash(_kind, identityHashCode(_data), _json.length);

  @override
  String toString() => switch (_kind) {
    _Kind.json => 'OverlaySource.json($_json)',
    _ => 'OverlaySource.${_kind.name}(options: $_json)',
  };
}

const _emptyGeoJson = {'type': 'FeatureCollection', 'features': <Object?>[]};

/// What an `OverlayHost` sends to the map for an [OverlaySource].
extension OverlaySourceNative on OverlaySource {
  /// Whether the source is a GeoJSON source whose data is sent apart from
  /// its JSON.
  bool get isGeoJson => _kind != _Kind.json;

  /// The source as the map adds it: the source of [OverlaySource.json], or a
  /// `geojson` source with the options and empty data. Throws a
  /// [JsonUnsupportedObjectError] for a value that can't be encoded.
  String get sourceJson => jsonEncode(
    isGeoJson ? {..._json, 'type': 'geojson', 'data': _emptyGeoJson} : _json,
  );

  /// The data object of a GeoJSON source, or null.
  Object? get data => _data;

  /// The UTF-8 GeoJSON of a GeoJSON source. Throws a
  /// [JsonUnsupportedObjectError] for a value that can't be encoded.
  Uint8List encodeData() => switch (_data) {
    final Uint8List bytes => bytes,
    final String text => utf8.encode(text),
    final data => utf8.encode(jsonEncode(data)),
  };
}
