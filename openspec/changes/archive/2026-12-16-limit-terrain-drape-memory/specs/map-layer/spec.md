## ADDED Requirements

### Requirement: Terrain drape memory limit
The layer SHALL create its map with a limit on the GPU memory of the terrain's drapes, the textures of the layers drawn over the terrain. The limit SHALL be `terrainDrapeMemoryLimitBytes` of the layer's experimental options, 256 MiB (268,435,456 bytes) by default; with `null`, the map SHALL have no limit. The limit SHALL apply on every platform, web included, and to each map on its own.

#### Scenario: Default limit
- **WHEN** an application places the layer without `experimental`
- **THEN** the map is created with a terrain drape memory limit of 268,435,456 bytes

#### Scenario: Limit given
- **WHEN** an application places the layer with `experimental: ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: 128 * 1024 * 1024)`
- **THEN** the map is created with a terrain drape memory limit of 134,217,728 bytes

#### Scenario: No limit
- **WHEN** an application places the layer with `experimental: ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)`
- **THEN** the map is created without a terrain drape memory limit

#### Scenario: Limit on web
- **WHEN** on web an application places the layer without `experimental`
- **THEN** the map is created with a terrain drape memory limit of 268,435,456 bytes

#### Scenario: Two maps
- **WHEN** an application places two layers without `experimental`
- **THEN** each map is created with a terrain drape memory limit of 268,435,456 bytes

### Requirement: Experimental map options
The layer SHALL take an `ExperimentalMapOptions` as the parameter `experimental`, `const ExperimentalMapOptions()` by default, and SHALL read it when it creates its map. When the application rebuilds a layer in the tree with different options, the map SHALL keep the options it was created with. The layer SHALL throw an `ArgumentError` that names `terrainDrapeMemoryLimitBytes`, in every build, when it is inserted into the tree or rebuilt with a negative limit.

#### Scenario: Options changed on a layer in the tree
- **WHEN** the application rebuilds a layer in the tree with `terrainDrapeMemoryLimitBytes: null`, and the layer was created with the default
- **THEN** the map keeps the limit of 268,435,456 bytes, and the layer creates no other map

#### Scenario: New key
- **WHEN** the application rebuilds the layer with a new key and `terrainDrapeMemoryLimitBytes: null`
- **THEN** the new layer's map is created without a terrain drape memory limit

#### Scenario: Negative limit
- **WHEN** a release build places the layer with `experimental: const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: -1)`
- **THEN** the layer throws an `ArgumentError` that names `terrainDrapeMemoryLimitBytes` when it is inserted into the tree, and creates no map

#### Scenario: Zero limit
- **WHEN** an application places the layer with `experimental: const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: 0)`
- **THEN** the map is created with a terrain drape memory limit of 0 bytes, and nothing throws
