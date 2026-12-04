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

/// A call of a `MapigradeStyle` that the map rejected. It completes only the
/// call's `Future`, and isn't passed to the map widget's `onError`.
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
