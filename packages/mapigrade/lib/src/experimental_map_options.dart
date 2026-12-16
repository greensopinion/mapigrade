/// Options of a map widget that are experimental: their names and fields can
/// change or be removed in any release, and the CHANGELOG marks such a change
/// as experimental, not breaking.
///
/// A map widget reads its options when it creates its map. To change them,
/// give the widget a new `key`.
final class ExperimentalMapOptions {
  /// Options with [terrainDrapeMemoryLimitBytes] of 256 MiB unless given.
  const ExperimentalMapOptions({
    this.terrainDrapeMemoryLimitBytes = defaultTerrainDrapeMemoryLimitBytes,
  });

  /// The default of [terrainDrapeMemoryLimitBytes]: 256 MiB.
  static const defaultTerrainDrapeMemoryLimitBytes = 256 * 1024 * 1024;

  /// The most GPU memory, in bytes, for the layers that the map draws over
  /// its terrain. Past it, the map draws the terrain farthest from the center
  /// of the view at a lower resolution, so it looks blurrier; it never leaves
  /// out a tile. The limit applies to each map on its own.
  ///
  /// `null` removes the limit, also when given explicitly:
  /// `ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)`. A map
  /// widget throws an [ArgumentError] for a negative value.
  final int? terrainDrapeMemoryLimitBytes;

  @override
  bool operator ==(Object other) =>
      other is ExperimentalMapOptions &&
      other.terrainDrapeMemoryLimitBytes == terrainDrapeMemoryLimitBytes;

  @override
  int get hashCode => terrainDrapeMemoryLimitBytes.hashCode;

  @override
  String toString() =>
      'ExperimentalMapOptions('
      'terrainDrapeMemoryLimitBytes: $terrainDrapeMemoryLimitBytes)';
}

/// Throws an [ArgumentError] naming `terrainDrapeMemoryLimitBytes` for a
/// negative limit.
void checkExperimentalMapOptions(ExperimentalMapOptions options) {
  final limit = options.terrainDrapeMemoryLimitBytes;
  if (limit != null && limit < 0) {
    throw ArgumentError.value(
      limit,
      'terrainDrapeMemoryLimitBytes',
      'must not be negative',
    );
  }
}
