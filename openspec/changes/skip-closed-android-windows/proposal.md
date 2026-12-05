## Why

An app on 0.2.0-beta.6 that draws maps with `MapigradeMap` reported `MapigradeRenderException: eglCreateWindowSurface failed` from many accounts, on Android 12 to 16 and many manufacturers. When a map is resized twice before the map thread has handled the first resize, the second resize closes the `ImageReader` of the first. The map thread then creates a window surface on that reader's window, which is abandoned, and `eglCreateWindowSurface` fails with `EGL_BAD_ALLOC` (most reports) or, on Samsung devices, `EGL_BAD_NATIVE_WINDOW`. The map then replaces the window with the second resize's window, so the error has no visible effect. Each error still reaches Dart, and the app handles each one on the main thread, which the app's ANR reports show.

## What Changes

- On Android, the map thread skips a window that a later resize or wake replaced before the map thread received it, and creates no window surface for it.
- If creating the window surface fails, the map thread reports the render error only when no later window was sent. A failure on the latest window is still reported to Dart.
- No public Dart API, C ABI function or struct layout changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: the requirement "Surface replacement and removal on Android" states that resizes in quick succession report no render error and render the next frame into a surface of the last size.

## Impact

- `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`: `CreateReader`, `SendWindow` and `ReplaceWindow`.
- `packages/test_harness/integration_test/map_texture_test.dart`: a new test of resizes in quick succession, which runs on the Android emulator.
- `docs/architecture.md`, "Android".
- `packages/mapigrade/CHANGELOG.md`: a "Fixed" entry for 0.2.0-beta.6.
- Android has no native unit tests, so only the emulator integration test checks this change.
