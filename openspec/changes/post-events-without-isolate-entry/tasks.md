# Tasks

Paths are relative to `packages/mapigrade/`, except `docs/`, `scripts/` and `openspec/`, which are at the repository root. Work on a new branch from `main`. The checks named below:

- **Core checks**: `ctest --test-dir build/native-tests --output-on-failure` and `scripts/native_coverage.sh` pass.
- **macOS checks**: `../../scripts/macos_integration_tests.sh` in `packages/test_harness` passes. It runs `engines_test.dart` with `flutter drive`, which that file needs on macOS.
- **Android checks**: with `adb devices` checked first and no other session's tests on the device, the Android integration tests in `packages/test_harness` pass on the Pixel (`DEVICE=<Pixel id> ../../scripts/emulator_integration_tests.sh`), including the multiple-engines, sleep and resize tests; close the app afterwards.

## 1. Reproduction

- [x] 1.1 Add an integration test in `packages/test_harness/integration_test/` that runs a map that renders on every Flutter frame while eight background isolates run Dart code that allocates without pause, for 20 s. It records the longest time that `selectNewest` takes and the number of frames that Dart chose. Make the test fail when a `selectNewest` takes 50 ms or longer (later: 100 ms or longer, on Android only; see design D578), or when Dart chose fewer than half the Flutter frames. Run it on the Pixel at `main` and record the longest `selectNewest` time and the chosen frames in design D578. If no call takes 50 ms or longer, record that, and stop and ask the user whether to continue without a reproduction. Commit the test.

## 2. Events through a native port (designs D578, D581)

- [x] 2.1 Declare the `Dart_CObject` subset and the post-function type in `src/core/map_texture_api.h`. Replace the callback parameter of `map_texture_create` with the event port and the post function, and make `MapTexture::Deliver` post the event address as `kInt64`, freeing the event when the post returns false. Update `map_texture_api.cpp`, `map_texture.h` and the comment of `callback_mutex_`. Verify that the core builds on macOS, iOS and Android.
- [x] 2.2 Replace `OnEvent` as the callback in `test/native/map_texture_tests.mm` by a fake post function that hands each `kInt64` event to `OnEvent` and records `kNull` messages (design D581). Add a test in which the post function returns false: the event is freed natively, and the map keeps rendering. Verify that the core checks pass.
- [x] 2.3 In `lib/src/texture/map_texture_controller_ffi.dart` and `bindings.dart`, create a `RawReceivePort` per controller, pass its `sendPort.nativePort` and `NativeApi.postCObject` to `mapTextureCreate`, and handle each `int` message as `_onEvent` handles an event pointer. Remove the `NativeCallable`. Verify that the macOS checks pass. Commit tasks 2.1 to 2.3 together.

## 3. End message at dispose (design D579)

- [x] 3.1 Make `MapTexture::Dispose` post a `kNull` message under `callback_mutex_` and clear the port, so that `Deliver` posts nothing after it. Add a core test that disposes a map while its map thread sends frame-ready events: the fake post function records the `kNull` message last and no event after it. Verify that the core checks pass.
- [x] 3.2 Make `_FfiMapTextureController.dispose` keep the receive port open, and close it when the `kNull` message arrives; free and drop the events that arrive before it. Close the port at once when `map_texture_create` fails. Add an integration test that disposes a map while it renders: no event reaches `events`, `frames` or `readyFrames` after `dispose` returns, and the port is closed within 1 s. Verify that the macOS checks pass. Commit tasks 3.1 and 3.2 together.

## 4. No event from the frame choice (design D580)

- [x] 4.1 Add the `displayed` field to `map_texture_frame` and set it in `map_texture_select_newest`. Remove the `Emit(MAP_TEXTURE_EVENT_FRAME_DISPLAYED, ...)` call from the surface-target path of `MapTexture::SelectNewest`, and keep `frame_stats_.RecordPresented`. Add a core test with a surface target: choosing a frame sends no event and returns `displayed` 1; with a buffer target it returns 0. Verify that the core checks pass.
- [x] 4.2 Make `_FfiMapTextureController.selectNewest` send the frame, with no display time, to the map's event port when `displayed` is 1, and make the handler set `displayedFrame` and add the frame to `frames`. Verify that the Android checks pass, including the tests of `frames` and `displayedFrame`, and that the test of task 1.1 passes on the Pixel. Commit tasks 4.1 and 4.2 together.

## 5. Finish

- [ ] 5.1 Update the diagrams and text of `docs/architecture.md` that name `NativeCallable.listener` and the frame-displayed event on Android (the macOS and iOS diagram near line 30 and the Android diagram near line 198, and the text near line 229). Search `docs/` and code comments for other statements about the event callback, and verify that no stale statement remains. Commit.
- [ ] 5.2 Add an entry under "Unreleased" in `CHANGELOG.md`, following `~/.claude/rules/changelog-entries.md`: fixed, on Android an app could stop responding while a map was displayed and the app ran Dart code in background isolates. Commit.
- [ ] 5.3 Run the macOS checks, the Android checks and the core checks on the final commit, and `openspec validate post-events-without-isolate-entry --strict`; verify that all pass.
