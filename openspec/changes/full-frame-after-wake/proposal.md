## Why

After a wake, the first frame that Flutter displays doesn't draw the map's polyline overlay, although the `map-texture` scenario "Overlays and feature state kept" requires it. The wake attaches a new render session, whose renderer has to lay out every source again, and the core publishes the session's first frame before that layout finishes. On the Android emulator the first frame after the wake showed the style's background without the route in 10 of 10 traced runs, and the route returned 0.2 to 5 s later. The integration test "Route drawn again after a sleep, without a style load" passes only when the frame with the route arrives within its 600 ms check, and it failed on PR #22's emulator job.

## What Changes

- After a wake, the core doesn't publish a frame that MapLibre reports as partial (`MLN_RENDER_MODE_PARTIAL`), until it has published the first full frame (`MLN_RENDER_MODE_FULL`) after the wake. Until then, Flutter displays the kept frame of a map that was hidden in its shown application, and no map frame otherwise, as it does now until the first frame after the wake.
- If no full frame arrives within 2 s after the wake, the core publishes partial frames again, so that a map whose sources don't finish loading still shows its camera.
- After a wake, feature queries wait for the first frame that the core publishes, instead of the first frame it renders, so that they don't read a partial frame.
- The stats count the partial frames that the core didn't publish after a wake.
- A test hook sets the timeout, so that the integration tests don't depend on the device's speed.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement "Complete frames after a wake": after a wake, a map displays no frame drawn before its sources finished loading, until its first complete frame or until 2 s after the wake; feature queries after a wake read a displayed frame.

## Impact

- Native core (`src/core/map_texture.cpp`, `map_texture.h`): the hold after a wake in `HandleFrameResult()`, the timeout, the query wait, a stats counter.
- C ABI (`map_texture_api.h`) and Dart bindings: the stats field and the test hook for the timeout; `MapTextureStats` in `package:mapigrade/testing.dart`.
- Integration tests in `packages/test_harness`: the polyline wake test checks the first published frame after the wake; new tests for the hold, the timeout and queries after a wake; the wake timing test measures to the first published frame.
- `docs/architecture.md` (Sleep section), the Unreleased sections of both CHANGELOGs.
