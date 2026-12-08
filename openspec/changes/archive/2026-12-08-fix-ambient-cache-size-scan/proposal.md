## Why

A new map sometimes displays only the style's background layer for about 1.4 s before it displays cached tiles (mapigrade issue #51). Each map's runtime computes the size of the cache by reading every cached resource before it answers the map's first cache read, and the time this takes increases with the size of the cache. The measurements are in `design.md`.

## What Changes

- Report the defect to mln-rs and contribute a fix: an index on each of the cache database's two resource tables, from which the runtime computes the cache's size without reading every resource. We proposed the indexes with version 7 of the schema; the maintainer merged them without a schema version change (D407).
- Pin mapigrade to a MapLibre Native FFI build that contains the fix.
- Verify on the iPhone 15 Pro Max, with the application and cache that showed the defect, that the first full frame of a cached view no longer waits for the size computation.
- Delete the diagnostic instrumentation on the branch `diagnose-slow-first-full-frame` after the verification.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement that the time to display a cached view does not increase with the number of resources in the cache.

## Impact

- **mln-rs** (`crates/core/engine/src/storage/offline_database/`): the schema, the open path and the size computation. An issue and a pull request in maplibre/mln-rs.
- **MapLibre Native FFI pin** (`packages/mapigrade/maplibre_ffi.lock`, `Package.swift`, notices): a hosted build until an upstream release contains the fix.
- **Cache file**: gains two indexes at the first size computation by a fixed runtime and stays at `user_version` 6, so a runtime without the fix still opens it (D407).
- **mapigrade code**: none, apart from the deletion of the instrumentation. No exported API changes.
- **CHANGELOG**: a fix entry.
