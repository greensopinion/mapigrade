/// A failure of a map widget's map, passed to its `onError`, or for a
/// [MapigradeQueryException] or a [MapigradeStyleException], to the `Future`
/// of the failed call. Later versions may add subclasses.
abstract final class MapigradeException implements Exception {
  /// A failure with [message].
  const MapigradeException(this.message);

  /// The cause of the failure.
  final String message;

  @override
  bool operator ==(Object other) =>
      other.runtimeType == runtimeType &&
      other is MapigradeException &&
      other.message == message;

  @override
  int get hashCode => Object.hash(runtimeType, message);

  @override
  String toString() => '$_typeName: $message';

  String get _typeName;
}

/// Loading the style, or a resource that the style needs, failed.
final class MapigradeLoadException extends MapigradeException {
  /// A load failure with [message].
  const MapigradeLoadException(super.message);

  @override
  String get _typeName => 'MapigradeLoadException';
}

/// Rendering the map failed.
final class MapigradeRenderException extends MapigradeException {
  /// A render failure with [message].
  const MapigradeRenderException(super.message);

  @override
  String get _typeName => 'MapigradeRenderException';
}

/// The map widget couldn't create its map.
final class MapigradeCreateException extends MapigradeException {
  /// A creation failure with [message].
  const MapigradeCreateException(super.message);

  @override
  String get _typeName => 'MapigradeCreateException';
}

/// A query of a `MapigradeController` failed, for example because MapLibre
/// rejected its filter.
final class MapigradeQueryException extends MapigradeException {
  /// A query failure with [message].
  const MapigradeQueryException(super.message);

  @override
  String get _typeName => 'MapigradeQueryException';
}

/// Why the map rejected a call of a `MapigradeStyle`.
enum MapigradeStyleFailure {
  /// The map had no loaded style when the call ran: the first style hadn't
  /// loaded yet, or a new style was loading. Set the property again from
  /// `onStyleLoaded`.
  styleNotLoaded,

  /// The name isn't a property that the call takes, or MapLibre rejected the
  /// value for it.
  invalidValue,

  /// MapLibre can't change the property while the style is loaded, such as
  /// the root property `sprite`. Load a style that sets it instead.
  unsupported,

  /// The loaded style has no layer with the given ID.
  notFound,
}

/// The failure of a call of a `MapigradeStyle` that the map rejected. Only the
/// call's `Future` completes with it; it isn't passed to the map widget's
/// `onError`.
final class MapigradeStyleException extends MapigradeException {
  /// A rejection of kind [failure] with [message].
  const MapigradeStyleException(this.failure, super.message);

  /// Why the map rejected the call.
  final MapigradeStyleFailure failure;

  @override
  bool operator ==(Object other) =>
      other is MapigradeStyleException &&
      other.failure == failure &&
      other.message == message;

  @override
  int get hashCode => Object.hash(runtimeType, failure, message);

  @override
  String toString() => 'MapigradeStyleException(${failure.name}): $message';

  @override
  String get _typeName => 'MapigradeStyleException';
}

/// Why the map couldn't add an overlay to its style as the application gave
/// it.
enum MapigradeOverlayFailure {
  /// The loaded style has a source, a layer or a sprite image with an ID of
  /// the overlay. The map adds nothing of the overlay until a style without
  /// that ID loads.
  idConflict,

  /// A layer of the overlay names a source that neither the loaded style nor
  /// an overlay of the map has. The map adds none of the overlay's layers
  /// until the source exists.
  sourceMissing,

  /// The loaded style has no layer with the ID of the overlay's
  /// `OverlayPlacement.belowLayer`. The map draws the overlay above all
  /// style layers.
  anchorMissing,

  /// MapLibre rejected a source, a layer or an image of the overlay. The map
  /// draws none of the overlay's layers until the overlay changes or a style
  /// loads.
  rejected,
}

/// The map couldn't add an overlay to the loaded style as the application gave
/// it, or MapLibre rejected the overlay. An overlay is the sources, style
/// layers and style images that a `MapigradeStyleOverlay` or a
/// `MapigradePolylineLayer` adds to the style of a map. The map reports this
/// exception once for each style load.
final class MapigradeOverlayException extends MapigradeException {
  /// A failure of kind [failure] that concerns [id], with [message].
  const MapigradeOverlayException(this.failure, this.id, super.message);

  /// Why the map couldn't add the overlay.
  final MapigradeOverlayFailure failure;

  /// The ID of the source, layer, image or placement layer concerned.
  final String id;

  @override
  bool operator ==(Object other) =>
      other is MapigradeOverlayException &&
      other.failure == failure &&
      other.id == id &&
      other.message == message;

  @override
  int get hashCode => Object.hash(runtimeType, failure, id, message);

  @override
  String toString() => 'MapigradeOverlayException(${failure.name}): $message';

  @override
  String get _typeName => 'MapigradeOverlayException';
}
