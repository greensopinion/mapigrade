## Why

On terrain, mln-rs draws the layers that lie on the ground into a texture for each terrain tile, a drape: 1024×1024 RGBA with mipmaps, about 5.3 MiB each. mln-rs limits the memory of the drapes only when the map sets `terrain_drape_memory_limit` at creation, and `mapigrade` doesn't set it. In an app on an iPhone 13, a pitched terrain view at zoom 15 reached 987 MiB of graphics memory, against 216 MiB without terrain. The app's footprint reached 1,306 MiB of a jetsam limit of about 2,100 MiB. With a limit of 256 MiB, graphics memory peaked at 445 MiB at the same frame rate.

We want to give every map a limit by default, and let an app change it, without committing to an option that later FFI releases may change or replace.

## What Changes

- Every map is created with a terrain drape memory limit of 256 MiB, on every platform. Past the limit, mln-rs lowers the resolution of the drapes of the tiles farthest from the view's center, so distant terrain looks blurrier. It never drops a tile. This is a behaviour change, not a breaking change.
- New experimental library in each package: `package:mapigrade/experimental.dart` exports `ExperimentalMapOptions`, and `package:flutter_mapigrade/experimental.dart` re-exports it. Its fields may change or be removed in any release, and the CHANGELOG marks such changes as experimental, not **BREAKING**.
- `ExperimentalMapOptions` has one field, `terrainDrapeMemoryLimitBytes`: 256 MiB by default, `null` for no limit. A negative value is an argument error.
- `MapigradeMap` and `MapigradeLayer` take an `experimental` parameter of type `ExperimentalMapOptions`, `const ExperimentalMapOptions()` by default. The widget reads it when it creates its map; to change it, the app gives the widget a new key.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-layer`: new requirement "Terrain drape memory limit": the default limit, the `experimental` parameter, the argument error and reading the value at creation.
- `map-widget`: "Map widget" takes the `experimental` parameter and refers to the `map-layer` requirement.
- `package-api`: "Exported names" allows the experimental library in each package; new requirement "Experimental libraries" states what they export and their stability; "Integration library for flutter_mapigrade" lets `flutter_mapigrade` import `mapigrade`'s experimental library.

## Impact

- Dart: `ExperimentalMapOptions`, the two experimental libraries, the `experimental` parameter of `MapigradeMap` and `MapigradeLayer`, and the path to the native and web controllers.
- Native core: `map_texture_create` takes the limit, and `mln_map_create_options` sets `MLN_MAP_CREATE_OPTION_TERRAIN_DRAPE_MEMORY_LIMIT`.
- Web: `createMap` sets `terrainDrapeMemoryLimit`.
- API tests of both packages, the native tests, the web controller tests, the READMEs and the CHANGELOGs.
- No new dependency.
