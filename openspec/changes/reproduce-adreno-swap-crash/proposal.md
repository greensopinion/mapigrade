## Why

On Android phones with an Adreno GPU, an application that displays a map can end with a SIGSEGV in the GPU driver during `eglSwapBuffers`. The crash still occurs in 0.2.2-beta.3, which keeps image readers open while the map renders into them, so that fix didn't remove it. Nobody has reproduced the crash, so we can't choose or test a fix.

## What Changes

- A stress test on an experiment branch. It replaces the map's window many times while frames are pending, and logs each window and frame.
- Variants of the Android render target on the same branch, which test hooks select. Each leaves out one step that could cause the crash.
- At most 7 cloud runs on a Galaxy S25 (Adreno 830), after the user approves the cost.
- A recorded result: whether the crash was reproduced, what each variant changed, and the next step.
- No change to mapigrade's packages, public API or specs. The branch is not merged.

## Capabilities

### New Capabilities

None. The investigation adds no requirements.

### Modified Capabilities

None. The stress test stays out of the device tests, whose spec requires the same result in every run.

## Impact

- Code only on the experiment branch: `packages/device_tests`, the Android render target and the test hooks of `packages/mapigrade`.
- Cost: about $0.25 per cloud run, so about $2 for 7 runs, plus installation time. This is an estimate from the add-device-tests change.
- The result decides a later change that fixes or avoids the crash.
