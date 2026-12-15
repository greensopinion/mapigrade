import 'dart:async';
import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'texture/map_texture_controller.dart';
import 'camera_projection.dart';
import 'controller_claim.dart';
import 'mapigrade_attribution.dart';
import 'mapigrade_exception.dart';
import 'overlay_host.dart';
import 'queried_feature.dart';

/// Controls everything about a map except its camera: in this version, it
/// queries the features that the map renders, sets their feature state,
/// changes the properties of the loaded style through [style], and reports
/// the attribution of the loaded style through [attribution]. Create one, give
/// it to a map widget, such as `MapigradeMap` through its `controller`, and
/// call it while that widget is in the tree.
///
/// A controller is attached to the widget it was given to while that widget
/// is in the tree, and to at most one widget at a time. Calls on a controller
/// that is not attached, or whose widget has no map because the map isn't
/// created yet or couldn't be created, fail with a [StateError].
final class MapigradeController {
  /// A controller to give to one map widget.
  MapigradeController();

  /// Sets and reads the properties of the style that the attached map has
  /// loaded.
  late final MapigradeStyle style = MapigradeStyle._(this);

  /// The attribution that the sources of the attached map's loaded style
  /// require, for the application to show on or next to the map, as the
  /// OpenStreetMap licence and most tile providers require.
  ///
  /// The entries come from the `attribution` of each source of the style,
  /// including a source's TileJSON, in the order in which the map lists its
  /// sources. An entry equal to an earlier one is left out. Each source's
  /// attribution HTML is split into one entry per link: see
  /// [MapigradeAttribution].
  ///
  /// The value changes after a style load, and when a source's attribution
  /// arrives after the style loaded, as when a source's TileJSON loads. While
  /// a new style loads, the value stays that of the previous style. It is
  /// empty while the controller is detached, and while its map hasn't loaded
  /// a style. Listeners are notified only when the value changes.
  ValueListenable<List<MapigradeAttribution>> get attribution => _attribution;
  final _attribution = _AttributionNotifier();

  final _claims = ControllerClaim(
    'a MapigradeController can be given to one map widget at a time',
  );
  Object? get _owner => _claims.owner;
  MapTextureController? _map;
  // The overlays of the map widget that has the controller.
  OverlayHost? _overlays;
  // The normalized Web Mercator point at a logical position on the displayed
  // map frame, or null where the frame draws no ground.
  Offset? Function(Offset position)? _worldOf;

  /// The features that the displayed map frame draws within [radius] logical
  /// pixels of [point]: those whose rendered shape intersects the square of
  /// side `2 * radius` centered on [point], aligned with the screen axes.
  ///
  /// [point] is a logical position relative to the top-left corner of the
  /// map widget. The query matches features where the map frame on screen
  /// draws them, also while the camera moves. Labels and icons are an
  /// exception: MapLibre matches them where it placed them last, which can be
  /// in an earlier frame than the displayed one while the camera moves.
  ///
  /// With [layerIds], only features drawn by those style layers are returned;
  /// IDs that the style doesn't contain are ignored. [filter] is a MapLibre
  /// style-spec filter expression as a JSON value, for example
  /// `['==', ['get', 'class'], 'primary']`. The results don't say which style
  /// layer drew each feature; to tell layers apart, query once per group of
  /// layer IDs.
  ///
  /// Completes with the features, those of the topmost style layer first, also
  /// when [layerIds] lists the layers in another order, or with a
  /// [MapigradeQueryException] when MapLibre rejects the query. Features of
  /// `fill-extrusion` layers are an exception: among themselves they come
  /// nearest the camera first, and each comes after the features of the
  /// layers above its own layer. Queries complete in the order they were
  /// called. With a negative [radius], or a [filter] that isn't a JSON value,
  /// the `Future` completes with an [ArgumentError].
  Future<List<QueriedFeature>> queryRenderedFeatures(
    Offset point, {
    double radius = 8,
    List<String>? layerIds,
    Object? filter,
  }) async {
    if (!(radius >= 0) || !radius.isFinite) {
      throw ArgumentError.value(radius, 'radius', 'must be finite and >= 0');
    }
    return _query(
      Rect.fromCenter(center: point, width: 2 * radius, height: 2 * radius),
      layerIds,
      _encodeFilter(filter),
    );
  }

  /// The features that the displayed map frame draws in [rect], given in the
  /// coordinates of [queryRenderedFeatures]. A rectangle that extends past the
  /// viewport is clipped to it; a query of one entirely outside it completes
  /// with no features. See [queryRenderedFeatures] for [layerIds], [filter],
  /// the result and the errors.
  Future<List<QueriedFeature>> queryRenderedFeaturesInRect(
    Rect rect, {
    List<String>? layerIds,
    Object? filter,
  }) async => _query(rect, layerIds, _encodeFilter(filter));

  /// Sets the keys of [state] in the feature state of one feature, merging
  /// them with the keys it has. Style expressions that read
  /// `["feature-state", key]` then draw the feature accordingly, for example
  /// to highlight it:
  ///
  /// ```json
  /// "line-color": ["case", ["boolean", ["feature-state", "selected"], false],
  ///                "#e00", "#888"]
  /// ```
  ///
  /// The feature is selected by [sourceId], [sourceLayerId] for a source with
  /// layers, and [id], as a [QueriedFeature] gives them. [id] is an `int`, a
  /// `double` with an integral value, or a `String`. A feature without an ID
  /// can't have feature state; the source's `promoteId` in the style gives
  /// features IDs from one of their properties.
  ///
  /// Feature state belongs to the map, not to its style: when the map is
  /// given a different style, the state is kept and applies to the
  /// features of the new style with the same source ID, source-layer ID and
  /// ID, for example when switching between a light and a dark style.
  ///
  /// Returns without waiting for the map. A later displayed map frame shows
  /// the change, and a later query returns it. Calls to this method and to
  /// [removeFeatureState] take effect in the order they were made, also when
  /// several reach the map before the same frame. Throws an [ArgumentError]
  /// for an empty [sourceId], an [id] that is null or not as above, or a
  /// [state] that isn't encodable as JSON.
  void setFeatureState({
    required String sourceId,
    String? sourceLayerId,
    required Object? id,
    required Map<String, Object?> state,
  }) {
    _checkSourceId(sourceId);
    final featureId = _featureIdOf(id);
    final String stateJson;
    try {
      stateJson = jsonEncode(state);
    } on JsonUnsupportedObjectError catch (e) {
      throw ArgumentError.value(state, 'state', 'is not encodable as JSON: $e');
    }
    _call(
      (map) => map.setFeatureState(
        sourceId: sourceId,
        sourceLayerId: sourceLayerId,
        featureId: featureId,
        stateJson: stateJson,
      ),
    );
  }

  /// Removes feature state: the key [key] of the feature [id], all state of
  /// the feature [id] without [key], or the state of every feature of the
  /// source [sourceId], or of its source layer [sourceLayerId], without [id].
  /// See [setFeatureState] for how features are selected. Throws an
  /// [ArgumentError] for an empty [sourceId], an [id] that
  /// [setFeatureState] rejects, or a [key] without an [id].
  void removeFeatureState({
    required String sourceId,
    String? sourceLayerId,
    Object? id,
    String? key,
  }) {
    _checkSourceId(sourceId);
    if (key != null && id == null) {
      throw ArgumentError.value(key, 'key', 'needs an id');
    }
    final featureId = id == null ? null : _featureIdOf(id);
    _call(
      (map) => map.removeFeatureState(
        sourceId: sourceId,
        sourceLayerId: sourceLayerId,
        featureId: featureId,
        key: key,
      ),
    );
  }

  Future<List<QueriedFeature>> _query(
    Rect rect,
    List<String>? layerIds,
    String? filterJson,
  ) async {
    final map = _attachedMap();
    final worldOf = _worldOf!;
    final corners = <Offset>[];
    for (final corner in [
      rect.topLeft,
      rect.topRight,
      rect.bottomRight,
      rect.bottomLeft,
    ]) {
      // Above the horizon of a pitched frame there is no ground to query.
      final world = worldOf(corner);
      if (world == null) return const [];
      corners.add(world);
    }
    try {
      final entries = await map.queryRenderedFeatures(
        corners,
        layerIds: layerIds,
        filterJson: filterJson,
      );
      return [for (final entry in entries) queriedFeatureOf(entry)];
    } on MapTextureException catch (e) {
      throw MapigradeQueryException(e.message);
    } on MapTextureDisposedException {
      throw _detached();
    }
  }

  Future<Object?> _styleCall(
    Future<Object?> Function(MapTextureController map) call,
  ) async {
    final map = _attachedMap();
    try {
      return await call(map);
    } on MapTextureStyleException catch (e) {
      throw styleErrorOf(e.status, e.message);
    } on MapTextureDisposedException {
      throw _detached();
    } on MapTextureException catch (e) {
      throw StateError(e.message);
    }
  }

  void _call(void Function(MapTextureController map) call) {
    final map = _attachedMap();
    try {
      call(map);
    } on MapTextureDisposedException {
      throw _detached();
    }
  }

  MapTextureController _attachedMap() {
    final map = _map;
    if (_owner == null || map == null || map.isDisposed) throw _detached();
    return map;
  }

  void _updateAttribution() => _setAttribution(deferNotification: false);

  void _setAttribution({required bool deferNotification}) {
    final map = _map;
    final entries = <MapigradeAttribution>[];
    if (map != null) {
      final seen = <MapigradeAttribution>{};
      for (final html in map.attribution.value) {
        for (final entry in attributionEntriesOf(html)) {
          if (seen.add(entry)) entries.add(entry);
        }
      }
    }
    if (listEquals(entries, _attribution.value)) return;
    _attribution.set(List.unmodifiable(entries), defer: deferNotification);
  }

  // Called from the map widget's lifecycle, during a build or an unmount,
  // where a listener's setState would fail an assertion.
  void _setMap(MapTextureController? map) {
    _map?.attribution.removeListener(_updateAttribution);
    _map = map;
    map?.attribution.addListener(_updateAttribution);
    _setAttribution(deferNotification: true);
  }

  StateError _detached() => StateError(
    _owner == null
        ? 'the MapigradeController is not attached to a map widget in the tree'
        : 'the map widget of the MapigradeController has no map',
  );
}

final class _AttributionNotifier extends ChangeNotifier
    implements ValueListenable<List<MapigradeAttribution>> {
  @override
  List<MapigradeAttribution> value = const [];
  // The value of the last notification, so that a deferred notification after
  // which the value is back to it notifies nothing.
  List<MapigradeAttribution> _notified = const [];

  /// Sets [value], and notifies the listeners now or, with [defer], in a
  /// microtask.
  void set(List<MapigradeAttribution> entries, {required bool defer}) {
    value = entries;
    if (defer) {
      scheduleMicrotask(_notify);
    } else {
      _notify();
    }
  }

  void _notify() {
    if (listEquals(value, _notified)) return;
    _notified = value;
    notifyListeners();
  }
}

/// Sets and reads the properties of the style that a [MapigradeController]'s
/// attached map has loaded, without reloading the style: root properties,
/// such as `terrain`; properties of style layers, such as `visibility`,
/// `fill-color` or `filter`; and global-state properties, which the style's
/// `["global-state", name]` expressions read. [MapigradeController.style]
/// returns it.
///
/// A property set here belongs to the style that was loaded when the call
/// ran. Each style load discards it: the new style has only the properties
/// that its style document sets. Mapigrade doesn't store these properties or
/// set them again, because a value can name sources and layers that a new
/// style doesn't have. Set them again from the map widget's `onStyleLoaded`,
/// which is called after each style load:
///
/// ```dart
/// MapigradeMap(
///   controller: controller,
///   style: StyleSource.url(styleUrl),
///   onStyleLoaded: () => controller.style
///       .setLayerProperty('hillshade', 'visibility',
///           showHillshade ? 'visible' : 'none')
///       .catchError((Object _) {},
///           test: (e) => e is MapigradeStyleException &&
///               e.failure == MapigradeStyleFailure.styleNotLoaded),
/// )
/// ```
///
/// Feature state, which [MapigradeController.setFeatureState] sets, and
/// overlays, such as a `MapigradePolylineLayer`, are different: the map
/// keeps them across style loads.
///
/// Values are JSON values: null, a `bool`, a `num`, a `String`, a `List` of
/// JSON values, or a `Map` with `String` keys and JSON values. A getter
/// completes with the value as MapLibre encodes it, which can differ in form
/// from the value that was set: a color set as `"#ff0000"` reads back as
/// `"rgba(255,0,0,1)"`. To use the value that you set, keep it in your
/// application.
///
/// Every call returns a `Future`. Calls of one map take effect in the order
/// in which they were made. A setter's `Future` completes when the map has
/// applied the change; a later displayed map frame shows it. When the map
/// rejects a call, its `Future` completes with a [MapigradeStyleException],
/// and the map widget's `onError` isn't called. A call fails with
/// [MapigradeStyleFailure.styleNotLoaded] while the map has no loaded style:
/// before `onStyleLoaded` is first called, and while a new style loads. On a
/// controller that isn't attached, or whose widget has no map, and when the
/// map is disposed before the result arrives, the `Future` completes with a
/// [StateError].
///
/// With an empty name or layer ID, or a value that isn't a JSON value, the
/// call's `Future` completes with an [ArgumentError], and the map isn't
/// called.
final class MapigradeStyle {
  MapigradeStyle._(this._controller);

  final MapigradeController _controller;

  /// Sets the [root property](https://maplibre.org/maplibre-style-spec/root/)
  /// [name] to [value]. The properties that can be set are `light`, `sky`,
  /// `terrain`, `projection`, `transition` and `state`, and extension members
  /// named `<namespace>:<name>`. Setting `state` sets every global-state
  /// property to its new default. A null [value] resets the property to its
  /// default, as if the style didn't set it: a null `terrain` turns terrain
  /// off.
  ///
  /// Fails with [MapigradeStyleFailure.unsupported] for a root property that
  /// only a style load sets, such as `center`, `zoom`, `sprite`, `glyphs` or
  /// `metadata`, and with [MapigradeStyleFailure.invalidValue] for `sources`,
  /// `layers`, a name that isn't a root property, or a value that MapLibre
  /// rejects.
  Future<void> setRootProperty(String name, Object? value) async {
    _checkName(name, 'name');
    final valueJson = _encodeValue(value);
    await _controller._styleCall(
      (map) => map.setStyleProperty(
        StyleTarget.root,
        name: name,
        valueJson: valueJson,
      ),
    );
  }

  /// The value of the root property [name], or null when neither the style
  /// nor MapLibre sets it. MapLibre gives some properties a value of its own,
  /// such as a default `transition`.
  Future<Object?> rootProperty(String name) async {
    _checkName(name, 'name');
    return _controller._styleCall(
      (map) => map.styleProperty(StyleTarget.root, name: name),
    );
  }

  /// Sets the property [name] of the style layer [layerId] to [value]. [name]
  /// is one of the layer's layout or paint properties, `filter`, `minzoom`,
  /// `maxzoom`, `source` or `source-layer`, or an extension member named
  /// `<namespace>:<name>`. A null [value] resets the property to the default of
  /// the style specification, not to the value that the style document sets:
  /// with a null `fill-color`, the map draws the fill black. `source` and
  /// `source-layer` can't be reset.
  ///
  /// Fails with [MapigradeStyleFailure.notFound] when the loaded style has no
  /// layer [layerId], and with [MapigradeStyleFailure.invalidValue] for a
  /// name that isn't a property of the layer or a value that MapLibre
  /// rejects. The layers that overlays add, those of a
  /// `MapigradeStyleOverlay` and of a `MapigradePolylineLayer`, can't be
  /// changed here, because the map sets them again when the overlay changes
  /// and after each style load: with the ID of such a layer, the `Future`
  /// completes with an [ArgumentError]. Rebuild the widget to change them.
  Future<void> setLayerProperty(
    String layerId,
    String name,
    Object? value,
  ) async {
    _checkName(layerId, 'layerId');
    if (layerId.startsWith(_overlayLayerPrefix) ||
        (_controller._overlays?.hasLayer(layerId) ?? false)) {
      throw ArgumentError.value(
        layerId,
        'layerId',
        'the layer belongs to an overlay, which the map sets again when '
            'the overlay changes and after each style load; change the layer '
            'by rebuilding the widget that adds it',
      );
    }
    _checkName(name, 'name');
    final valueJson = _encodeValue(value);
    await _controller._styleCall(
      (map) => map.setStyleProperty(
        StyleTarget.layer,
        layerId: layerId,
        name: name,
        valueJson: valueJson,
      ),
    );
  }

  /// The value of the property [name] of the style layer [layerId], or null
  /// when the layer doesn't set it. Fails as [setLayerProperty] does.
  Future<Object?> layerProperty(String layerId, String name) async {
    _checkName(layerId, 'layerId');
    _checkName(name, 'name');
    return _controller._styleCall(
      (map) =>
          map.styleProperty(StyleTarget.layer, layerId: layerId, name: name),
    );
  }

  /// Sets the global-state property [name], which the style's
  /// `["global-state", name]` expressions read, to [value]. A null [value]
  /// sets the property to null; it doesn't restore the default that the
  /// style's root `state` gives it. To restore every default, set the root
  /// property `state` with [setRootProperty].
  Future<void> setGlobalStateProperty(String name, Object? value) async {
    _checkName(name, 'name');
    final valueJson = _encodeValue(value);
    await _controller._styleCall(
      (map) => map.setStyleProperty(
        StyleTarget.globalState,
        name: name,
        valueJson: valueJson,
      ),
    );
  }

  /// Every global-state property of the loaded style, by name.
  Future<Map<String, Object?>> globalState() async {
    final state = await _controller._styleCall(
      (map) => map.styleProperty(StyleTarget.globalState),
    );
    return state == null ? {} : (state as Map).cast<String, Object?>();
  }

  static void _checkName(String name, String argument) {
    if (name.isEmpty) {
      throw ArgumentError.value(name, argument, 'must not be empty');
    }
  }

  static String _encodeValue(Object? value) {
    try {
      return jsonEncode(value);
    } on JsonUnsupportedObjectError catch (e) {
      throw ArgumentError.value(value, 'value', 'is not a JSON value: $e');
    }
  }
}

const _overlayLayerPrefix = 'mapigrade-polyline-';

// mln_status values of the FFI's style calls.
const _mlnStatusInvalidArgument = -1;
const _mlnStatusInvalidState = -2;
const _mlnStatusUnsupported = -4;
const _mlnStatusNotFound = -10;

/// The error of a style call that the map rejected with the `mln_status`
/// [status]: a [MapigradeStyleException], or a [StateError] for a status that
/// the FFI doesn't document for these calls.
Object styleErrorOf(int status, String message) {
  final failure = switch (status) {
    _mlnStatusInvalidState => MapigradeStyleFailure.styleNotLoaded,
    _mlnStatusInvalidArgument => MapigradeStyleFailure.invalidValue,
    _mlnStatusUnsupported => MapigradeStyleFailure.unsupported,
    _mlnStatusNotFound => MapigradeStyleFailure.notFound,
    _ => null,
  };
  if (failure == null) {
    return StateError('the style call failed with status $status: $message');
  }
  return MapigradeStyleException(failure, message);
}

void _checkSourceId(String sourceId) {
  if (sourceId.isEmpty) {
    throw ArgumentError.value(sourceId, 'sourceId', 'must not be empty');
  }
}

String? _encodeFilter(Object? filter) {
  if (filter == null) return null;
  try {
    return jsonEncode(filter);
  } on JsonUnsupportedObjectError catch (e) {
    throw ArgumentError.value(filter, 'filter', 'is not a JSON value: $e');
  }
}

/// The FFI's feature ID: the decimal text of a numeric ID.
String _featureIdOf(Object? id) => switch (id) {
  null => throw ArgumentError.value(
    id,
    'id',
    'is null: the feature has no ID. The source\'s promoteId in the style '
        'can give its features IDs',
  ),
  int() => id.toString(),
  double() when id.isFinite && id == id.truncateToDouble() => BigInt.from(
    id,
  ).toString(),
  String() => id,
  _ => throw ArgumentError.value(
    id,
    'id',
    'must be an int, a double with an integral value, or a String',
  ),
};

/// Attaches [controller] to the state [owner] of a map widget, which gives
/// queries the camera of its displayed map frame with [displayedCamera].
/// Calls [onConflict] after the frame if the state of another widget still
/// has it then (design D350 of api-conventions).
void bindController(
  MapigradeController controller,
  Object owner,
  ViewCamera Function() displayedCamera, {
  required OverlayHost overlays,
  required void Function(StateError error) onConflict,
}) {
  _claim(controller, owner, onConflict);
  controller._overlays = overlays;
  controller._worldOf = (position) =>
      worldPosition(displayedCamera(), position);
}

/// Attaches [controller] to the state [owner] of a map widget whose displayed
/// frame converts a logical position to a normalized Web Mercator point with
/// [worldOf], which returns null where the frame draws no ground. Calls
/// [onConflict] as [bindController] does.
void bindControllerWithWorld(
  MapigradeController controller,
  Object owner,
  Offset? Function(Offset position) worldOf, {
  required OverlayHost overlays,
  required void Function(StateError error) onConflict,
}) {
  _claim(controller, owner, onConflict);
  controller._overlays = overlays;
  controller._worldOf = worldOf;
}

void _claim(
  MapigradeController controller,
  Object owner,
  void Function(StateError error) onConflict,
) {
  if (controller._claims.claim(owner, onConflict) != null) {
    controller._setMap(null);
  }
}

/// Tells [controller] that the state [owner] is deactivated, so that another
/// widget may take it until [owner] binds it again.
void deactivateController(MapigradeController controller, Object owner) =>
    controller._claims.deactivate(owner);

/// Gives [controller] the map of its widget state [owner], once it has one.
void setControllerMap(
  MapigradeController controller,
  Object owner,
  MapTextureController map,
) {
  if (identical(controller._owner, owner)) controller._setMap(map);
}

/// Detaches [controller] from [owner], if [owner] has it.
void releaseController(MapigradeController controller, Object owner) {
  if (!controller._claims.release(owner)) return;
  controller._setMap(null);
  controller._overlays = null;
  controller._worldOf = null;
}
