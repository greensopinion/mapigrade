import 'package:flutter/foundation.dart';

import 'texture/map_texture_controller.dart';

/// The style that a map widget displays: a style URL or a style document.
@immutable
final class StyleSource {
  /// The style at [url].
  ///
  /// In this URL and in every URL in the style, `asset://<asset key>` refers
  /// to the Flutter asset with that key. An asset of a package `foo` has the
  /// key `packages/foo/<path>`, for example
  /// `asset://packages/foo/assets/style.json`. A PMTiles file bundled as an
  /// asset has the source URL `pmtiles://asset://assets/tiles.pmtiles`.
  /// On web, the server of the app must support HTTP range requests for it.
  /// MBTiles files can't be loaded from assets, because MapLibre opens them
  /// only from an absolute file path.
  ///
  /// On iOS and macOS, the map reads assets from the main bundle's
  /// `App.framework`. In an add-to-app host that loads Flutter from another
  /// framework, `asset://` URLs fail with a `MapigradeLoadException`.
  const StyleSource.url(String url) : this._(url, true);

  /// The style document [json], in MapLibre style JSON. URLs in it can refer
  /// to Flutter assets, as described for [StyleSource.url].
  const StyleSource.json(String json) : this._(json, false);

  const StyleSource._(this._value, this._isUrl);

  final String _value;
  final bool _isUrl;

  @override
  bool operator ==(Object other) =>
      other is StyleSource && other._isUrl == _isUrl && other._value == _value;

  @override
  int get hashCode => Object.hash(_isUrl, _value);

  @override
  String toString() => _isUrl
      ? "StyleSource.url('$_value')"
      : 'StyleSource.json(${_value.length} characters)';
}

/// Loads [style] into [map].
void loadStyleSource(MapTextureController map, StyleSource style) {
  if (style._isUrl) {
    map.loadStyleUrl(style._value);
  } else {
    map.loadStyleJson(style._value);
  }
}
