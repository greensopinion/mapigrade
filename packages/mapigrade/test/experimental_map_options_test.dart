import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/experimental.dart';
import 'package:mapigrade/src/experimental_map_options.dart'
    show checkExperimentalMapOptions;

void main() {
  test('the default limit is 256 MiB', () {
    expect(
      const ExperimentalMapOptions().terrainDrapeMemoryLimitBytes,
      268435456,
    );
  });

  test('an explicit null removes the limit', () {
    expect(
      const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)
          .terrainDrapeMemoryLimitBytes,
      isNull,
    );
  });

  test('options with the same limit are equal', () {
    const a = ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: 1024);
    final b = ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: 1024);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(const ExperimentalMapOptions()));
    expect(
      const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null),
      isNot(const ExperimentalMapOptions()),
    );
  });

  test('a negative limit is an argument error naming the field', () {
    expect(
      () => checkExperimentalMapOptions(
        const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: -1),
      ),
      throwsA(
        isA<ArgumentError>().having(
          (e) => e.name,
          'name',
          'terrainDrapeMemoryLimitBytes',
        ),
      ),
    );
    checkExperimentalMapOptions(
      const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: 0),
    );
    checkExperimentalMapOptions(
      const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null),
    );
  });
}
