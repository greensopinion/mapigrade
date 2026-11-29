## Context

See proposal.md for the motivation.

- `maplibre_ffi.lock` pins FFI commit `4371ff6` with an empty release version and the hosted asset `maplibre-native-ffi-4371ff6` (designs D219, D251 and D252). Repository builds use the local FFI build that `scripts/build_maplibre_ffi.sh` installs in `third_party/maplibre-native-ffi/`. `scripts/package_xcframework.sh --local` zips that build for hosting.
- The FFI's mln-rs is the submodule `third_party/mln-rs` of the FFI. Between `4371ff6` and `b8074e8` the submodule moved from `71769bb` to `576b7b7`. mln-rs rewrote its history in that period: GitHub reports the two commits as diverged, 610 commits ahead and 364 behind, and the pin's commits (for example #738, #743, #744 and #745) are in the new history with other commit IDs. Ancestry checks in a shallow clone of mln-rs give wrong answers; compare on GitHub or in a full clone.
- The C++ core calls the FFI's C API directly. Dart binds only the core's `map_texture_*` functions, so the FFI's header changes reach Dart only through the core.
- The only call that the header diff breaks is `mln_map_projection_create` in `MapTexture::ProjectForTesting` (`src/core/map_texture.cpp`), which now takes the map as its first argument. `docs/architecture.md` describes the frame cameras as taken from `mln_map_projection_create()` on the frame result's view; that stays true.
- `apple-only-beta-release` is in progress: `0.2.0-beta.1` is built against `4371ff6` and its hosted asset, and is not yet published.

## Goals / Non-Goals

**Goals:**
- The package builds and passes its tests at `b8074e8` on macOS, iOS and Android, with Android from a local FFI build.
- The frame rate and alignment on the Mac don't get worse than on `main`.

**Non-Goals:**
- Using any new FFI API, terrain included.
- Building the FFI's Android runtime for distribution.

## Decisions

### D256. Pin the FFI's `main` commit, not a newer mln-rs

We pin FFI commit `b8074e8`, with the mln-rs submodule commit that the FFI chose (`576b7b7`). mln-rs `main` has terrain fixes after `576b7b7` (for example #1126, which keeps the camera out of terrain at rest, and #1096 and #1097 for queries behind the ground), but a local build with a newer submodule would be a combination that no FFI commit contains and that the FFI's CI didn't test, and the FFI's bindings may not match it.

Alternative: wait for an FFI commit with those fixes. The update itself doesn't need them, because it doesn't use terrain, and the terrain change can update the pin again.

### D257. A new hosted asset, after the prerelease

The new zip is the asset of a new GitHub prerelease `maplibre-native-ffi-b8074e8`, as D251 requires for a new build. Work on `main` starts after `0.2.0-beta.1` is published, so the prerelease is published with the asset it was verified with (tasks 4.2 and 4.3 of `apple-only-beta-release`). The asset `maplibre-native-ffi-4371ff6` stays, because the published prerelease references it.

Alternative: update the pin before the prerelease, so that the prerelease contains the newer mln-rs. That would repeat the prerelease's verification, and the newer mln-rs brings no feature that the prerelease uses.

### D258. The FFI's terrain options keep their defaults

Map creation doesn't set `MLN_MAP_OPTION_TERRAIN_SKIRT_LENGTH` or `MLN_MAP_OPTION_TERRAIN_DRAPE_MEMORY_LIMIT`, and the camera code doesn't set `center_clamped_to_ground`, which is on by default. Without terrain in the style, these options change nothing.

A style with a `terrain` property draws terrain after the update, while markers, polylines and `MapigradeFrame` convert coordinates at altitude 0. We accept this until the terrain change and state it in `docs/limitations.md`, instead of removing `terrain` from styles: removing it would need the package to rewrite style JSON, and the terrain change would remove that code again.

### D259. Notices from the installs of the commit

As with `4371ff6` (designs D219 and D227), `scripts/copy_ffi_notices.sh` and `ffi_notices_test.dart` read the installs of the pinned commit that `scripts/build_maplibre_ffi.sh` makes. mln-rs folded many of its crates into `mln_engine` and added crates (`mln_builtins`, `mln_ngon`, `mln_location_puck`, `mln_image_process`), so the third-party crates in `rust.md` can change. The package takes the set of notice files from the build (design D217), so a change in the set needs no code change.

## Risks / Trade-offs

- [The mln-rs refactors change behavior that the package relies on without a C API change, for example gestures, feature queries, feature state across style loads (design D249) or frame pacing] → Run all unit, native and integration tests on macOS, the iOS simulator and Android, and check the defects in `docs/upstream-fixes/` again; record each difference from `main` and ask the user before working around it.
- [The near and far planes changed (mln-rs #798 and #1069), which changes the frame matrices that `MapigradeFrame` and the layer's alignment read] → The alignment benchmark on the Mac compares the alignment error with `main`.
- [The local FFI build fails for a preset at the new commit, as `scripts/build_maplibre_ffi.sh` did after earlier FFI updates] → Fix the script in this change if the fix is small; otherwise stop and ask the user. An Android build failure doesn't block the Apple builds, and is recorded.
- [Binary size changes with the new mln-rs] → Record the zip's size next to its checksum, as task 2.1 of `apple-only-beta-release` did, and compare it with the size of `maplibre-native-ffi-4371ff6` (16,684,353 bytes).
- [Integration tests that also fail on `main`] → Run the failing tests on `main` too, and report only differences as regressions.

Outcomes of the tests and benchmarks (tasks 6.2 and 7.x):

- On macOS, a layer whose paint uses `feature-state` kept the previous style's colors after a style load ("state is kept when switching from a dark to a light style" failed in 2 of 2 runs and passed with `4371ff6` and on the iOS simulator). The user decided to record it and continue: `docs/upstream-fixes/mln-rs-stale-data-driven-paint-after-style-load.md` describes it, and `docs/limitations.md` states it.
- On the Android emulator, two camera timing tests of `mapigrade_map_test.dart` failed in 2 of 3 runs, against 0 of 3 with `4371ff6`; they pass on macOS and the iOS simulator. The user accepted this without a check on a device.
- On the Mac, the `MapigradeLayer` alignment benchmark rendered ahead (D19 of ios-texture-vertical-slice) and displayed about 100 instead of 118 map frames per second in 2 of 3 runs, because its `render_update` while rendering ahead stayed inside D19's hysteresis band. Task 7.4 repeats it with the Mac idle.

## Migration Plan

Applications get the update with the next package version. The hosted asset `maplibre-native-ffi-4371ff6` stays for `0.2.0-beta.1`. To roll back, revert the commit, which restores the lock and `Package.swift` to the old asset.
