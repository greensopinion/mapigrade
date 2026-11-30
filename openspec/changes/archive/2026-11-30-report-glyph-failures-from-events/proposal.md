## Why

With the pinned FFI 769990a, a glyph range that fails to load is no longer reported to the application's failure handler. The core recognizes a glyph failure by the log record "Failed to load glyph range …", which a process-global log callback receives. mln-rs 34f4215, which 769990a builds, logs with structured fields since mln-rs #1140, and its record now reads "Failed to load a glyph range", so the callback ignores it. The integration test "glyphs that fail to load report a load failure" (`packages/test_harness/integration_test/resource_test.dart`) fails on macOS, and the published 0.2.0-beta.2 has the same gap. We need the fix before 0.2.0-beta.3.

## What Changes

- The core reports a failed glyph range from the FFI's runtime event `MLN_RUNTIME_EVENT_MAP_GLYPHS_ERROR`, which names the map, the font stack, the range and the error, as a load failure of that map.
- The message names the range, the font stack and the cause, and stays the same for each failed attempt at the same range, so that the widgets report it once as the `map-layer` requirement "Failure reporting" describes.
- The core no longer installs a process-global MapLibre log callback. An application that sets its own FFI log callback keeps it.
- Out of scope: failures of the style's sprite, which the FFI reports with `MLN_RUNTIME_EVENT_MAP_SPRITE_ERROR`. They aren't reported today, and they get a change of their own.

## Capabilities

### New Capabilities

### Modified Capabilities
- `map-layer`: the requirement "Failure reporting" gets a scenario for a glyph range that fails to load. `map-widget` refers to this requirement, so `MapigradeMap` gets the same behavior.

## Impact

- Native core (`packages/mapigrade/src/core/map_texture.cpp`, `map_texture.h`): the map event mask and `OnEvents` handle the glyph error event; the log callback, `OnLogRecord`, `map_thread_owner` and `kGlyphFailurePrefix` are removed.
- Native tests (`packages/mapigrade/test/native/`): the log callback tests and wrappers are replaced by a glyph event test.
- Integration test: `resource_test.dart` "glyphs that fail to load report a load failure" passes again, on macOS, iOS and Android.
- `packages/mapigrade/test/native/CMakeLists.txt` finds the FFI of a hosted pin where `scripts/fetch_ffi_release.sh` unpacks it. Since the hosted pin, it looked in the directory of `MAPLIBRE_FFI_VERSION`, which is empty for a hosted pin, so the native tests, locally and in CI, couldn't build against the pinned FFI.
- No API change and no FFI change. The FFI pin stays at 769990a.
- The package CHANGELOGs state the fix under "Unreleased".
