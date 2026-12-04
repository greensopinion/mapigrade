## 1. Native core

- [x] 1.1 Let the wrapper of `mln_render_session_drain_frame_results` in `test/native/ffi_wrappers.mm` report the next n rendered frames as `MLN_RENDER_MODE_PARTIAL`, for the tests of 1.2 to 1.4. Verify with a native test that sets n = 2 and observes two partial results.
- [x] 1.2 In `ApplyWake()` set the hold and its deadline; in `HandleFrameResult()` keep the newest partial frame unpublished while the hold is set, release the previous one, publish the first full frame and end the hold; end the hold and release the kept frame on a sleep (D303, D304). Verify with native tests in `map_texture_tests.mm`: after a wake with two partial frames, Dart receives no frame-ready event until the full frame, and the full frame is the first published frame; a sleep during the hold releases the kept frame.
- [x] 1.3 Bound the wait of `RunOnce()` by the deadline, and at the deadline publish the kept partial frame and end the hold, or end the hold if no frame was rendered (D304). Verify with a native test with a timeout of 200 ms and partial frames only: one frame is published about 200 ms after the wake, and later partial frames are published as they render.
- [x] 1.4 After a wake, clear `queries_wait_for_frame_` when a frame is published instead of when one is rendered (D305). Verify with a native test that queues a query right after a wake with two partial frames, and checks that it runs after the full frame is published.
- [x] 1.5 Add `wake_partial_frames_held` and `wake_timeouts` to `map_texture_stats`, and `map_texture_set_wake_full_frame_timeout_for_testing()` to the C ABI (D306). Verify with the tests of 1.2 and 1.3, which read the counters, and the C++ core tests (ctest).

## 2. Dart

- [x] 2.1 Add the bindings, `MapTextureStats.wakePartialFramesHeld` and `wakeTimeouts`, and `setWakeFullFrameTimeoutForTesting(Duration?)` exported from `package:mapigrade/testing.dart` (D306). Verify with `flutter analyze` and the Dart unit tests of `mapigrade`, and through the integration tests of 3.1 to 3.3.

## 3. Integration tests

- [x] 3.1 Change "Route drawn again after a sleep, without a style load" in `polyline_layer_test.dart`: set the timeout to 30 s, record the displayed frame id before the sleep, and check the route in the first frame with a later id. Verify that it fails without 1.2 (on the Android emulator with software rendering, where the first frame after the wake was partial in 10 of 10 runs) and passes with it on that emulator in 30 of 30 repetitions.
- [x] 3.2 Add an integration test for the scenario "Source that doesn't finish loading": a style with a vector source served by a local `HttpServer` that never answers one tile request; after a wake, a frame with the most recent camera is displayed about 2 s after the wake, and `wakeTimeouts` is 1. Verify that it passes on macOS and the Android emulator.
- [x] 3.3 Add integration tests for the scenarios "Kept frame until the first complete frame" (a map hidden in its shown application, then shown: the kept frame stays displayed until the first full frame) and "Feature query right after the wake" (the query returns the polyline's feature). Verify that they pass on macOS and the Android emulator.
- [x] 3.4 In `map_texture_test.dart`, make "time from a wake to the first displayed frame" measure to the first published frame, and record the new values. Verify that it passes on macOS and the Android emulator.
- [x] 3.5 Run the sleep and wake integration tests of `map_texture_test.dart`, `polyline_layer_test.dart` and `feature_query_test.dart` on macOS, the iPhone 13 and the Pixel, one background command per device. Verify that all pass.

## 4. Docs and release notes

- [x] 4.1 Update the Sleep section of `docs/architecture.md` (the hold, the deadline, queries after a wake), and the Unreleased sections of both CHANGELOGs for library users: after the app or the map is shown again, the map no longer shows frames whose tiles or overlays haven't loaded, for up to 2 s; a fix of 0.2.0-beta.6, in which the map showed the style's background without its overlays at first. Verify by reading each against the code and the spec.
- [ ] 4.2 Run the full validation: `openspec validate full-frame-after-wake --strict`, `flutter analyze`, the Dart unit tests of all packages, the C++ core tests, the macOS native tests, and `scripts/emulator_integration_tests.sh` on the Android emulator. Verify that all pass.
