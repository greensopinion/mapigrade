## Why

Google Play reports SIGSEGV crashes in `eglSwapBuffers` from an app on mapigrade 0.2.0-beta.6 and 0.2.1, with samples from a Galaxy S26. In both stacks, the map thread crashed while it presented a frame at the start of a window replacement. On Android, a resize can close an `ImageReader` while the map thread still renders into its window, which is the likely cause. Nobody has reproduced the crash.

The change `skip-closed-android-windows` listed this case as a Non-Goal, because no report showed it then. The crash reports reverse that decision.

## What Changes

- On Android, an `ImageReader` stays open until the map thread has finished with its window and every image of the reader is closed.
- Integration tests on Android check that the map thread never uses the window of a closed reader, and that readers are closed afterwards.
- No public Dart API changes. The C ABI gets functions for tests only.

The change may also remove the panic "Reading GL_VERSION failed", which apps see as a failed `set_target`: a reader closed during a window replacement can cause it. This is not confirmed.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: the requirement "Surface replacement and removal on Android" states that the system keeps a replaced surface until it has stopped using it, and then releases it.

## Impact

- `packages/mapigrade/android/src/main/kotlin/com/greensopinion/mapigrade/MapSurface.kt`: when a reader is closed.
- `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`: the release of a window, the JNI methods and the functions for tests.
- `packages/mapigrade/src/core/map_texture_api.h` and `packages/mapigrade/lib/src/texture/`: the functions for tests.
- `packages/test_harness/integration_test/map_texture_test.dart`: new tests.
- `docs/architecture.md`, "Android", and `packages/mapigrade/CHANGELOG.md`.
- Memory: until the map thread has replaced a window, a map can have one more reader with allocated buffers than before.
