## Why

The Android render target (`packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`) contains a second implementation of the core's session target replacement: `SwitchSession` makes its own completion, services the session in its own loop, and decides itself when to give the session the next frame's id. It differs from the core's `ServiceUntil` in two ways: it waits at most 2 s, and it calls `WillRender` without checking that a frame demand is armed. That frame id path is the one that the Android stutter fix depended on, and only a device or emulator run tests the Android copy.

The target's image bookkeeping (the image of each slot, the images to close on another thread, and the image a sleep keeps) is spread over eight methods and two locks, and is written against `jobject` and `JNIEnv`, so no test reaches it without a device. Both sleep changes edited it.

This change follows `extract-core-units`, whose coverage tooling and test layout it uses.

## What Changes

- The Android target's window replacement uses a new core member, `MapTexture::ReplaceSessionTarget`, which the core's resize path uses too, in place of `SwitchSession`. This changes two internal behaviors of the Android target: the wait for the replacement is no longer limited to 2 s, and the session gets the next frame's id before a service call only while a demand is armed, as on macOS and iOS.
- The image bookkeeping moves into a header-only core unit, `ImageSlots<Handle>`, that `core_tests` tests with integer handles; the Android target keeps the JNI calls.

No public Dart API, C ABI function or struct layout changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The two behavior differences are internal to the Android target and below the level of the `map-texture` requirements, so no requirement changes, and the change sets `skip_specs: true`.

## Impact

- `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`.
- `packages/mapigrade/src/core/map_texture.cpp` and `map_texture.h` (`ReplaceSessionTarget`), and a new `src/core/image_slots.h`.
- `packages/mapigrade/test/native/`: a new test of `ReplaceSessionTarget` in `map_texture_tests.mm` with `FakeSurfaceTarget`, `core/image_slots_test.cpp`, and the coverage thresholds.
- Verification needs the Android emulator integration tests.
