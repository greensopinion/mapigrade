## Why

The Epic Ride Weather app crashes in `eglSwapBuffers` of the Adreno driver when route playback ends (28 reports from 2026-12-01 to 2026-12-12). The archived change `reproduce-playback-swap-crash` reproduced the crash on the cloud Galaxy Z Flip8 `b8q-37`: the stress test `playback` crashes in its first shrink transition, where a tilted map with terrain gets a new size in each Flutter frame. The same test without terrain and hillshade completed 45 shrink transitions. The crash is likely a driver defect that a sequence of render passes triggers. The candidate is MapLibre's ground depth render pass, which gets new textures for each new map size. No run has tested the candidate alone, and mapigrade 1.0.1 has no fix.

## What Changes

- Experiments on the branch `experiment-adreno-swap-crash`, each with `playback` on `b8q-37`, find one change that stops the crash:
  1. the ground depth render pass keeps its textures while the map's size changes (mln-rs);
  2. the session's target keeps the size of the installed window's surface during a transition (mapigrade);
  3. a flush after the ground depth render pass (mln-rs).
- The `playback` test logs the size of each frame and the size of its window surface, and checks the network while the map loads, so that a run that fails to load shows why.
- The change delivers the fix that worked, on a branch from `main`:
  - for an mln-rs fix: a patch on the pinned mln-rs commit, a hosted FFI build with it, and the new pin;
  - for a mapigrade fix: the code change in the Android render target.
- A device test resizes a pitched map with terrain in each Flutter frame of an animation, without the network, so that the device tests cover this sequence on every listed device.
- Drafts of an mln-rs issue and, for an mln-rs fix, of a pull request. We post them only with the user's approval.
- A CHANGELOG entry for the fixed crash.

No API changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement, "Size changes of a map with terrain": no crash and no render error while a pitched map with terrain gets a new size in each Flutter frame.
- `device-tests`: the requirement "Device compatibility checks" gets a check of that sequence.

## Impact

- **mapigrade:** `packages/mapigrade/maplibre_ffi.lock`, `darwin/mapigrade/Package.swift` and `notices/` for a new hosted pin, or `android/src/main/cpp/map_texture_android.cpp` and `src/core/map_texture.cpp` for a mapigrade fix; `packages/mapigrade/CHANGELOG.md`.
- **Device tests:** `packages/device_tests/integration_test/device_test.dart`. On the experiment branch: `lib/playback_test.dart`.
- **mln-rs:** `crates/core/engine/src/render/terrain/ground.rs` or `crates/backends/gl/src/gpu.rs`, as a commit on the fork `greensopinion/mln-rs` based on the pinned commit `5674e95a8`. A fork commit of the FFI records it.
- **Public actions, each with the user's approval:** pushes to the forks, the prerelease of `greensopinion/mapigrade` with the hosted build, the mln-rs issue and pull request, the push of the mapigrade branch.
- **Cost:** about $0.25 per cloud run. The design limits the runs to 10, about $2.50. The approval of the earlier change doesn't apply.
- **Other platforms:** an mln-rs fix changes the ground depth render pass on every platform. A hosted build replaces the native libraries of every platform.
- **Open change `adopt-ffi-0-202612-3`:** it changes the pin too. This change is based on the current pin; whichever is applied second takes the other's pin into account.
