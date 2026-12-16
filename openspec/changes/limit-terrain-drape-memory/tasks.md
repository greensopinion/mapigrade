## 1. Branch

- [ ] 1.1 Work on the branch `limit-terrain-drape-memory`, created from `adopt-ffi-0-202612-5` (PR #118); verify that `git log adopt-ffi-0-202612-5..HEAD` contains only this change's commits before the first push, and open its PR with the base `adopt-ffi-0-202612-5`

## 2. Native core

- [ ] 2.1 Add `int64_t terrain_drape_memory_limit` to `map_texture_create` and document it in `map_texture_api.h`; set `MLN_MAP_CREATE_OPTION_TERRAIN_DRAPE_MEMORY_LIMIT` and `terrain_drape_memory_limit` in `mln_map_create_options` for a value of 0 or more, and leave the bit unset for a negative value (D570); verify with native tests in which the wrapper of `mln_runtime_create_map` records the options, for 268,435,456, for 0 and for -1, and that the coverage meets `coverage_thresholds.txt`

## 3. Dart API

- [ ] 3.1 Add `ExperimentalMapOptions` as a `final class` with a `const` constructor, `terrainDrapeMemoryLimitBytes` (`int?`, 256 MiB by default), `==`, `hashCode` and `toString` (D569); document that `null` removes the limit, that the limit applies to each map, what happens past it, and the experimental contract (D568); verify with unit tests of the default, of `null` and of equality
- [ ] 3.2 Add `lib/experimental.dart` to `mapigrade`, exporting exactly `ExperimentalMapOptions` with a library doc that states the experimental contract (D568); extend `api_test.dart` with the export namespace of the experimental library, the closed type, the naming rule and the allowed files outside `lib/src/`; verify that the API test passes and that it fails when the main library exports `ExperimentalMapOptions`
- [ ] 3.3 Add `experimental` to `MapigradeMap` and pass the limit to `createMapTextureController` and `map_texture_create` (D567, D570); throw an `ArgumentError` naming `terrainDrapeMemoryLimitBytes` for a negative value when the widget is inserted or rebuilt; document that the widget reads the value when it creates its map and that a new key changes it; verify with widget tests in the form of the `map-layer` scenarios "Default limit", "No limit", "Options changed on a layer in the tree", "New key" and "Negative limit" applied to `MapigradeMap`
- [ ] 3.4 Set `terrainDrapeMemoryLimit` in the web controller's `createMap` options with `intToBigInt`, and leave it out for no limit (D570); verify with Chrome unit tests that read the options that the controller passes, for the default, a given limit and `null`

## 4. flutter_mapigrade

- [ ] 4.1 Add `experimental` to `MapigradeLayer`, passed through the internal layer widget like `defaultUserAgent`, with the same check and documentation as in 3.3; verify with widget tests in the form of the `map-layer` scenarios "Default limit", "Limit given", "Two maps", "Options changed on a layer in the tree" and "Negative limit"
- [ ] 4.2 Add `lib/experimental.dart` to `flutter_mapigrade`, re-exporting exactly `ExperimentalMapOptions` from `package:mapigrade/experimental.dart`; extend its API test with the export namespace, the identity of the declaration, the allowed files outside `lib/src/` and the allowed imports of `mapigrade`; verify that the API test passes

## 5. Documentation

- [ ] 5.1 Add a CHANGELOG entry under "Unreleased" in each package, not marked **BREAKING**: terrain far from the view's center can look blurrier because maps limit the memory of the terrain's drapes to 256 MiB by default, and `ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)` from `experimental.dart` removes the limit; describe the experimental library and its contract; verify by reading each entry against `~/.claude/rules/changelog-entries.md`
- [ ] 5.2 Add one short section on experimental options to each package's README, with the import and the example of the design's "Migration Plan"; verify that `dart doc` reports no warnings for the new members and libraries

## 6. Integration

- [ ] 6.1 Run `flutter analyze` and the unit tests of both packages, the native tests and the web unit tests in Chrome; verify that all pass
- [ ] 6.2 Run the demo's flyover terrain showcase on the iPhone 13 and on macOS, once with the default and once with no limit, and take a screenshot of each; verify that the map renders terrain in both and compare the distant terrain; close the app on the iPhone after each run
