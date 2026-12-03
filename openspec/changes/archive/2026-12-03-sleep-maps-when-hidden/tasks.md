## 1. Memory census and baseline

- [x] 1.1 Add `map_texture_memory_census_for_testing` on iOS and macOS (D295) and its Dart binding and test hook; verify with a C++ core test or a macOS integration test that it reports nonzero shared and private dirty memory, and that allocating and touching 64 MiB of private memory increases the private count by at least 60 MiB.
- [x] 1.2 Extend `packages/test_harness/integration_test/memory_measurement.dart` (or a new measurement) to report the census 12 s after the app goes to the background with one full-screen map; run it on the iPhone 13 in a release or profile build before any other change, and record shared, private and private ÷ shared in `docs/benchmarks.md` as the baseline.
- [x] 1.3 Record the Pixel's background memory before the change: PSS and graphics memory from `dumpsys meminfo` 12 s after the activity stops, with one full-screen map, in `docs/benchmarks.md`.

## 2. Core sleep and wake

- [x] 2.1 Add the sleep and wake commands and `MapTexture::SetAsleep` (D289): pause the gate, then queue sleep; on the map thread end the demand, detach and dispose the session, release the held frames and the display buffers, reset the slots; on wake prepare buffers, attach a session, resizing the map first if the scale factor changed. Verify with C++ core tests on fake targets: no frame is rendered while asleep, a wake renders a frame with the camera set while asleep, overlays and feature state survive, and a sleep followed at once by a wake ends attached.
- [x] 2.2 Attach a session only when the map is awake, has a size, and the target can present; attach one when a surface target gets a window and the map has none (D291). Verify with a core test on a fake surface target whose window arrives after the resize.
- [x] 2.3 Keep per-engine sleep state and the all-engines flag in `map_texture_api.cpp` (D290); maps created while their engine sleeps go to sleep before the first resize. Add `sleeps` and `session_attachments` to `map_texture_stats` (D294). Verify with core tests: sleeping engine A leaves engine B's map rendering; a map created while asleep attaches no session until the wake.
- [x] 2.4 Add the `WillSleep()` and `WillWake()` hooks to `RenderTarget` and call them from `SetAsleep` on the platform thread (D291); a memory warning for a sleeping map does nothing. Verify with the core tests and `ctest` passing.
- [x] 2.5 Add the C ABI functions for the platforms and the sleep test hook (`map_texture_set_asleep_for_testing`), and remove `SetAllPaused` callers that sleep replaces. Verify the build and the core tests on macOS.

## 3. Darwin

- [x] 3.1 Metal target: `WillSleep()` unregisters the slot textures; `WillWake()` registers new ones and stores their IDs; the sleep releases the buffer sets, the fallback buffer and the GPU device; the wake prepares buffers of the current size. Verify with the macOS integration tests of the map texture and with the sleep test hook.
- [x] 3.2 Flush Flutter's texture cache with an empty texture 2 s after the last unregistration of a burst; on iOS hold a background task from the sleep until the flush (D292). Verify on the iOS simulator with `map_texture_released_buffers_alive_for_testing` that no released buffer is alive 3 s after a sleep; on macOS, where Flutter's cache keeps them (D292), the test only reports the count.
- [x] 3.3 iOS: the background and foreground observers put every engine's maps to sleep and wake them; an app launched in the background starts asleep. Verify on the iPhone 13 with the integration tests of the spec scenarios.
- [ ] 3.4 macOS: observe app hide and unhide and the minimize and restore of each engine's window, and put an engine's maps to sleep while either applies (D290). Verify with an integration test that hides the app or minimizes the window and checks the stats, and by hand with Cmd-H and the minimize button in the test harness. Skipped by the user: the integration test passes; the check by hand was not done.

## 4. Android

- [x] 4.1 `WillSleep()` releases the reader through a target task after the sleep command, and `WillWake()` creates a new one; remove `Park`, the pbuffer and `SetReadersReleased`; the activity callbacks put the plugin's engine to sleep and wake it; the trim-surfaces test hook becomes the sleep test hook. Verify with the Android integration tests on the emulator (`scripts/emulator_integration_tests.sh`) and on the Pixel.

## 5. Dart

- [x] 5.1 `MapTextureController.textureIds` reads the current IDs from the native side (D293); add `sleeps` and `sessionAttachments` to the stats; add the sleep test hook to `test_hooks.dart`. Verify with `flutter test` in `packages/mapigrade` and `flutter analyze --fatal-infos`.

## 6. Integration tests

- [ ] 6.1 Add integration tests for the modified spec scenarios through the sleep test hook: continuous camera changes across a sleep, camera set while asleep, overlays and feature state kept without a style load, dispose while asleep, map created while asleep, memory warning while asleep, displayed slot after a wake (new texture IDs, frame displayed). Verify they pass on macOS, on the iOS simulator, on the iPhone 13 and on the Pixel. Skipped by the user: the tests pass on macOS, the iPhone 13 and the Pixel; the iOS simulator run was not done.
- [x] 6.2 Measure the duration from the wake to the first displayed frame on the Mac, the iPhone 13 and the Pixel (D296); record it in `docs/benchmarks.md`.

## 7. Measurements after the change

- [x] 7.1 Run the census of 1.2 on the iPhone 13 after the change; verify shared memory under 76 MB and that no display buffer of the map is alive, and report private ÷ shared (spec scenario "Map memory released on the reference iPhone"); record it next to the baseline.
- [x] 7.2 Run the Pixel measurement of 1.3 after the change and record it next to the baseline.
- [ ] 7.3 On the iPhone 13, background the test harness with a map, open several memory-heavy apps, and return; record whether the harness was restored or restarted, before (if not done in 1.2) and after the change. Skipped by the user.

## 8. Documentation

- [x] 8.1 Update `docs/architecture.md` (sleep and wake, the Android target without the pbuffer), `docs/limitations.md` (memory warnings, the gap on wake), `docs/benchmarks.md` (method of the census), and `packages/mapigrade/CHANGELOG.md` for library users. Verify by reading each against the implementation.
- [x] 8.2 Run `openspec validate sleep-maps-when-hidden --strict`, `flutter analyze --fatal-infos`, the Dart unit tests of every package and the C++ core tests; all pass.
