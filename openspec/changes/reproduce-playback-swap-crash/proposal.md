## Why

On Android phones with an Adreno GPU, the Epic Ride Weather app ends with a SIGSEGV in the GPU driver during `eglSwapBuffers`. It is the app's most frequent crash, and it continues with mapigrade 1.0.1. The change `reproduce-adreno-swap-crash` didn't reproduce it. New crash reports and the names of the MapLibre frames now suggest a trigger that its stress test lacked: the app's route playback resizes the map on every Flutter frame of a 350 ms animation, with terrain and a moving, tilted camera.

We want to fix the root cause, so we need a reproduction that shows which step the crash depends on.

## What Changes

- A stress test on the experiment branch that repeats the app's route playback: the map grows, plays with terrain and pitch, and shrinks.
- Variants of the test that each leave out or change one step.
- A copy of the GPU driver library from the cloud device, for the analysis of the crash.
- At most 10 cloud runs on a Galaxy Z Flip8, after the user approves the cost. The runs stop after 2 if neither crashes.
- A recorded result: whether the crash was reproduced, which step it depends on, and the next step.
- No change to mapigrade's packages, public API or specs. The branch is not merged.

Not in this change:

- The fix. It gets its own change once the cause is known.
- A workaround in the Epic Ride Weather app, such as one resize per transition. We consider it only if we can't find the cause.
- Playback or resize state in the app's crash reports.

## Capabilities

### New Capabilities

None. The investigation adds no requirements.

### Modified Capabilities

None. The stress test stays out of the device tests, whose spec forbids network use and requires the same result in every run.

## Impact

- **Code:** only on the branch `experiment-adreno-swap-crash`: `packages/device_tests`, the Android render target and the test hooks of `packages/mapigrade`.
- **Cost:** about $0.25 per cloud run, so about $2.50 for 10 runs. This is an estimate from the add-device-tests change.
- **Network:** the test loads public map styles, tiles and glyphs on the cloud device.
- **Later changes:** the result decides the change that fixes the crash.
