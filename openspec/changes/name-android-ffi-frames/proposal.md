## Why

Crash reports from Android show no function names for the MapLibre Native FFI library, because `libmaplibre-native-c.so` is stripped in every build that we pin, our hosted builds and upstream releases. In the crash in `eglSwapBuffers` that the Epic Ride Weather app reports most often, 8 of the 27 frames have no name. `libmapigrade.so` doesn't have this problem, because applications build it and can keep its symbols.

The packages of both kinds of build also contain a static archive with the names of the same compiled functions, so an application can get the names for a library that it has already shipped.

## What Changes

- Add a command to `mapigrade` that an application's developer runs after an Android release build:

  ```sh
  dart run mapigrade:android_symbols --library <libmaplibre-native-c.so> --output <file>
  ```

  It writes a copy of the library with a symbol table. `llvm-symbolizer` and other ELF tools then name the functions of a crash report's frames. The library that the application ships doesn't change.
- The command works with a hosted pin and with a release pin. It gets the static archive from the pinned build, and refuses a library that isn't the pinned build's.
- `--archive <file>` uses a downloaded FFI package instead of the pinned build, for an application version that had another pin. It works for builds that exist already, including `maplibre-native-ffi-6d1a5ed-2`.
- Document the command in the README of `mapigrade` and in `docs/ffi-builds.md`, and run it for the new build after each switch of the FFI pin.

Not in this change:

- File names and line numbers. The FFI's release builds have no debug information.
- ABIs other than `arm64-v8a`.
- Changes to the assets of hosted builds or to the FFI's build.
- iOS and macOS. The FFI's xcframework contains a dSYM for each slice.
- The Epic Ride Weather app's `build-release.sh`, which can call the command after the app updates `mapigrade`.

## Capabilities

### New Capabilities

- `android-symbols`: names for the functions of the pinned FFI's Android library, for use with crash reports.

### Modified Capabilities

None.

## Impact

- **Package**: a new executable `packages/mapigrade/bin/android_symbols.dart` with its implementation in `packages/mapigrade/lib/src/symbols/`, which `lib/mapigrade.dart` doesn't export. Applications contain none of it. No new dependency.
- **Dart API**: no change.
- **Network**: the command downloads the pinned build's `arm64-v8a` package, about 22 MB, from GitHub.
- **Documents**: the README and CHANGELOG of `mapigrade`, `docs/ffi-builds.md`, and the skill `maplibre-ffi-pin`.
- **Other changes**: `adopt-ffi-0-202612-3` switches to a release pin and edits the same documents. Neither change depends on the other.
