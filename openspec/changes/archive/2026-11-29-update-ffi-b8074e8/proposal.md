## Why

`maplibre_ffi.lock` pins MapLibre Native FFI commit `4371ff6` (2026-11-25), whose mln-rs (`71769bb`) rejects a style's `terrain` property. FFI commit `b8074e8` (2026-11-28, `main`) uses mln-rs `576b7b7`, which draws 3D terrain and adds a C API for it. We want to offer terrain in `MapigradeMap`, and we update the pin first, without terrain, so that a regression from the update can be told apart from a defect in the terrain work.

## What Changes

- Update the FFI pin to commit `b8074e8f51c68087d9fea30250bacfaa49b871e3`. No FFI release contains it, so the lock keeps an empty release version, and the xcframework URL and checksum name a new zip built from the commit and hosted as the asset of a new GitHub prerelease `maplibre-native-ffi-b8074e8` of `greensopinion/mapigrade` (designs D219, D251 and D252).
- Port the native code to the C API of `b8074e8`. The header diff from `4371ff6` has 115 added and 61 removed lines. The change that affects our code is that `mln_map_projection_create` takes the map as its first argument and accepts a null view. The FFI removed `mln_map_set_debug_flags`, `mln_map_set_rendering_stats_view_enabled` and `mln_map_set_globe_free_bearing_enabled`, and our code calls none of them. The port keeps the package's behavior.
- Update the committed FFI notices from the installs of the new commit (designs D227 and D248). The crate set of mln-rs changed, so `rust.md` is expected to change.
- Compare the change with `main` in the frame-rate, `MapigradeMap` and alignment benchmarks, and record the results in this change. `docs/benchmarks.md` and `docs/limitations.md` change only where a value that a package user reads changed.
- Start the change after `0.2.0-beta.1` of the `apple-only-beta-release` change is published, so that the prerelease keeps the asset `maplibre-native-ffi-4371ff6` that it was verified with.

- A style with a `terrain` property draws 3D terrain after the update; at `4371ff6` the map loads such a style and draws it flat. Markers, polylines and `MapigradeFrame` still convert coordinates at altitude 0, so over terrain they don't stay on the ground. `docs/limitations.md` states this until the terrain change.

Not in this change: terrain in `MapigradeMap`, which is a separate change. The FFI's new terrain options keep their defaults, and a style without terrain draws as before.

## Capabilities

### New Capabilities

### Modified Capabilities

None. The update keeps the package's behavior, so no requirement changes, and the change sets `skip_specs: true`.

## Impact

- `packages/mapigrade/maplibre_ffi.lock`, and the remote binary target in `packages/mapigrade/darwin/mapigrade/Package.swift`, which `scripts/update_ffi_pins.sh` writes.
- Native code: `packages/mapigrade/src/core/map_texture.cpp` (`ProjectForTesting`), and any other code that the new header breaks.
- `packages/mapigrade/notices/`, which `scripts/copy_ffi_notices.sh` writes.
- Documentation that names the pinned commit or its asset: `docs/packaging.md`, `docs/releasing.md`, `CONTRIBUTING.md`, the comments of the lock, and `docs/benchmarks.md`. `docs/limitations.md` gets the terrain limitation and the macOS style-switch defect that the tests found, which `docs/upstream-fixes/mln-rs-stale-data-driven-paint-after-style-load.md` describes.
- The update includes every mln-rs change between `71769bb` and `576b7b7`: mln-rs pull requests #746 to #1080, many of them breaking internal refactors (for example `mln_renderer` renamed to `mln_engine`, and the map, tile, storage, gesture and text crates folded into it). mln-rs rewrote its history in this period; the pin's commits are in the new history with other commit IDs. The package's tests and the benchmarks are the check that the refactors kept the behavior the package relies on.
- Android still needs a local FFI build (design D219), and no prerelease with Android can be published until an FFI release contains the commit.
