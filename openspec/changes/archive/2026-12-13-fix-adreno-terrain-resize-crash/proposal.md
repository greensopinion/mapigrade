## Why

The Epic Ride Weather app crashes in `eglSwapBuffers` of the Adreno driver when route playback ends (28 reports from 2026-12-01 to 2026-12-12). The archived change `reproduce-playback-swap-crash` reproduced the crash on the cloud Galaxy Z Flip8 `b8q-37`: the stress test `playback` crashes in its first shrink transition, where a tilted map with terrain gets a new size in each Flutter frame. The same test without terrain and hillshade completed 45 shrink transitions. The crash is likely a driver defect that a sequence of render passes triggers. The candidate is MapLibre's ground depth render pass, which gets new textures for each new map size. No run has tested the candidate alone, and mapigrade 1.0.1 has no fix.

## What Changes

- Experiments on the branch `experiment-adreno-swap-crash`, each with a stress test on `b8q-37`, found one change that stops the crash (`results.md`):
  1. the ground depth render pass keeps its textures while the map's size changes (mln-rs): crash;
  2. the session's target keeps the size of the installed window's surface during a transition (mapigrade): crash;
  3. a flush after the ground depth render pass (mln-rs): not run;
  4. a window that is skipped doesn't end the demand (mapigrade): crash;
  5. a new size of a map whose window is unchanged resizes the render session and doesn't replace its target (mapigrade): no crash in two runs.
- The `playback` test logs the size of each frame and the size of its window surface, and checks the network while the map loads, so that a run that fails to load shows why. The test `playback_offline` runs the same sequence with a local style and a local DEM tile, without the network.
- The change delivers experiment 5 on a branch from `main`: on Android, a new size of a map whose window is unchanged resizes the render session. mapigrade 1.0.1 replaces the session's target for each new size, and mln-rs's GL backend then makes a new EGL context and renderer each time. The change also removes that work per new size, which costs frames during a size animation on every Android device.
- A device test resizes a pitched map with terrain in each Flutter frame of an animation, without the network, so that the device tests cover this sequence on every listed device.
- A draft of an mln-rs issue about the GL backend, which makes a new EGL context and renderer for every `mln_render_session_set_target`. We post it only with the user's approval.
- A CHANGELOG entry for the fixed crash.

No API changes.

Out of scope: on `b8q-37`, maps of the network test `playback` stopped after 34 to 38 frames and never loaded, in 3 of 5 runs. It is a defect of its own, without a known cause. `docs-local/open-gaps.md` tracks it, and this change proposes a change for it before it is archived (D519).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement, "Size changes of a map with terrain": no crash and no render error while a pitched map with terrain gets a new size in each Flutter frame.
- `device-tests`: the requirement "Device compatibility checks" gets a check of that sequence.

## Impact

- **mapigrade:** `android/src/main/cpp/map_texture_android.cpp`; `packages/mapigrade/CHANGELOG.md`. No change of the FFI pin.
- **Device tests:** `packages/device_tests/integration_test/device_test.dart`. On the experiment branch: `lib/playback_test.dart` and the tests in `integration_test/stress/`.
- **mln-rs:** none. The edits of experiments 1 and 3 are deleted.
- **Public actions, each with the user's approval:** the mln-rs issue, the push of the mapigrade branch.
- **Cost:** about $0.25 per cloud run. The 10 approved runs are used, about $2.50. The last verification needs a new approval for up to 5 runs, about $1.25.
- **Other platforms:** none. Only the Android render target changes.
- **Open change `adopt-ffi-0-202612-3`:** it changes the pin, and this change doesn't. This change's fix must be kept when that change is applied.
