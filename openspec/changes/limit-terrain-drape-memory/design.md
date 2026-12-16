## Context

See proposal.md for the motivation.

- FFI release v0.202612.5, which the change `adopt-ffi-0-202612-5` pins, has the drape memory limit only in `mln_map_create_options` (`terrain_drape_memory_limit`, bit `MLN_MAP_CREATE_OPTION_TERRAIN_DRAPE_MEMORY_LIMIT`). `mln_map_options` has no such field, so a map can't change its limit after it is created. The web package has the same option as `terrainDrapeMemoryLimit?: bigint` in the options of `createMap`.
- mln-rs counts the drapes' textures and the depth and stencil they draw with against the limit. Past the limit it halves the side of the drapes of the tiles farthest from the view's center, a step at a time, down to one texel. It never drops a tile. Without the option there's no limit.
- Dart calls `map_texture_create` (`src/core/map_texture_api.h`) through FFI; the platform targets don't create maps. `MapTextureCore` builds `mln_map_create_options` in `map_texture.cpp`. The web controller builds the `createMap` options in `map_texture_controller_web.dart`.
- The native tests already wrap `mln_runtime_create_map` (`test/native/ffi_redirect.h`, `ffi_wrappers.mm`) and record the call.
- `package-api` allows one public library per package and requires every exported type to be closed, value types to implement `==`, and `const` constructors to stay `const` with the widget checking their values.
- This change is stacked on `adopt-ffi-0-202612-5` (PR #118).

## Goals / Non-Goals

**Goals:**

- Limit the memory of the terrain's drapes by default, the same on every platform.
- Give apps a way to change the limit per map that we can change or remove without a breaking change.

**Non-Goals:**

- Other memory settings, such as the in-memory tile cache, prefetching or the level-of-detail settings.
- A limit shared by all maps of a process: the FFI has none.
- Changing the limit of a map after it is created.
- A limit chosen from the device's memory.

## Decisions

### D566: A default limit of 256 MiB on every platform

In an app on an iPhone 13, a pitched terrain view at zoom 15 peaked at 987 MiB of graphics memory without a limit, and at 445 MiB with 256 MiB, at the same frame rate. The cost is lower resolution of the terrain far from the view's center. We take the same default on desktop and web, so that a map looks the same on every platform; an app that wants the sharper terrain removes the limit.

The CHANGELOG describes the default as a behaviour change, not marked **BREAKING**: no app's code needs to change.

Alternatives: no default, which leaves every app with terrain exposed to the memory growth until it finds the option; a default that depends on the platform or the device's memory, which makes the same map look different across devices and needs measurements we don't have.

### D567: Options per map, read when the map is created

`MapigradeMap` and `MapigradeLayer` take `experimental`, an `ExperimentalMapOptions`, and read it when they create their map, as they read `defaultUserAgent` and `httpHeaders`. To change it, the app gives the widget a new key.

The limit is an option of each map in the FFI, and an app that sets it per widget needs no knowledge of when maps are created. Alternatives: a static setting such as `Mapigrade.maximumCacheSizeBytes`, which an app must set before the first map and which can't differ between maps; recreating the map when the options change, which loses the map's state and shows a blank frame, for a setting an app sets once.

### D568: A separate experimental library, with no new dependency

`package:mapigrade/experimental.dart` exports `ExperimentalMapOptions`; `package:flutter_mapigrade/experimental.dart` re-exports it, so that a `flutter_mapigrade` app doesn't import a package it doesn't depend on directly. The main libraries don't export it. The `experimental` parameter is in the stable API; only the fields of `ExperimentalMapOptions` are experimental. An app that keeps the defaults never imports the experimental library, and an app that sets a field shows that in its imports and at the call site.

The class's and the libraries' documentation state the contract: names and fields can change or be removed in any release, and the CHANGELOG marks such a change as experimental, not **BREAKING**.

Alternatives: `@experimental` from `package:meta`, which adds a dependency; an `experimental` prefix on each field name, which a field keeps when it becomes stable, so stabilizing it breaks every caller.

### D569: `null` removes the limit; the widget checks for a negative value

`ExperimentalMapOptions` is a `final class` with a `const` constructor whose parameter `terrainDrapeMemoryLimitBytes` is `int?` with the default 256 MiB. An explicit `null` removes the limit; the field's documentation states this, because a reader may take `null` for "default". As the `package-api` requirement "Argument errors" requires for a `const` constructor, the widget, not the constructor, throws the `ArgumentError` for a negative value, when it is inserted into the tree or rebuilt. We accept 0, which mln-rs takes as the smallest drapes, rather than adding a minimum of our own.

Alternatives: 0 or a negative value for "no limit", which makes an invalid value mean something; a separate `bool` for "no limit", which allows contradicting combinations.

### D570: An `int64_t` argument of `map_texture_create`, negative for no limit

`map_texture_create` takes `int64_t terrain_drape_memory_limit`. A value of 0 or more sets the bit and the field of `mln_map_create_options`; a negative value leaves the bit unset. Dart has already rejected negative limits from the app, so a negative value reaches the core only as "no limit". On web, the controller sets `terrainDrapeMemoryLimit` to a `BigInt` with the existing `intToBigInt` helper, or leaves it out for no limit.

Alternative: a struct of creation options, which would gather the existing arguments but changes every caller for one value. We add a struct when a second experimental option needs the C API.

## Risks / Trade-offs

- [Distant terrain looks blurrier by default] → The CHANGELOG states it and names the option that removes the limit. 256 MiB kept the drapes near the center at full resolution in the measured view.
- [Two maps use up to twice the limit] → The field's documentation states that the limit applies to each map.
- [A later FFI release changes or moves the option, for example into `mln_map_options`] → The option is experimental, so we can change its type or meaning in a minor release.
- [An app changes the options on a widget in the tree and sees no effect] → The parameter's documentation states that the widget reads it when it creates its map and that a new key changes it, as for `defaultUserAgent`.

## Migration Plan

The change needs no migration. An app that wants the behaviour from before removes the limit:

```dart
import 'package:mapigrade/experimental.dart';

MapigradeMap(
  ...,
  experimental: const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null),
)
```
