## Why

`mapigrade` pins a hosted build of MapLibre Native FFI commit `f466a5b`, and a version without a prerelease suffix can't be published with a hosted pin, so the hosted pin blocks 0.2.0. We stayed on the hosted pin because the xcframeworks of FFI releases 0.202612.0 and 0.202612.1 didn't install on iPhones (maplibre/maplibre-native-ffi#1867). FFI release v0.202612.2, published on 2026-12-05, contains the fix (#1868) and the mln-rs fixes that we rely on (mln-rs#1151, mln-rs#1222).

## What Changes

- Pin FFI release v0.202612.2 with a release pin. The lock, the xcframework URL and checksum in `Package.swift`, and the notices change with it.
- Make the Android build with a release pin depend on `org.maplibre.nativeffi:maplibre-native-ffi-runtime-android`. From 0.202612.0 the FFI publishes its Android runtime AAR under this name; `maplibre-native-ffi-runtime-opengl-android`, which the build names now, has no version 0.202612.2. The build keeps the ABIs `arm64-v8a`, `armeabi-v7a` and `x86_64`.
- Take the release's behavior as it is, and change tests where they assert the earlier behavior:
  - a two-finger press pinches, rotates or tilts once it moves past the touch slop, and a second finger added to a running drag keeps panning;
  - the gesture recognizer reports `handled` as false for pointer moves that it doesn't use;
  - `asset://` URLs open only files inside the asset directory;
  - hillshade, labels past a tileset's last zoom, and features of tiles at the edge of the view render differently.
- Keep the hosted pin as it is: `scripts/pin_ffi.sh hosted`, `scripts/build_hosted_ffi.sh` and the Android build's hosted mode don't change, so a later change can pin an unreleased FFI commit again. This change doesn't make a hosted build of a commit after `f466a5b`.
- State the changes that an app observes in the CHANGELOGs, and update the documents that name the hosted pin or the earlier AAR.

Not in this change: the release's new API (`user_agent`, `pointer_gesture_active`, deferred drags, registries and plugins), and the release of 0.2.0.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The `package-distribution` requirements already state the release pin, its three Android ABIs and the hosted pin, and they name no AAR. No requirement of `map-gestures` states the behavior that the release changes. The change sets `skip_specs: true`. If a test during the change shows that a requirement no longer holds, add a delta for that requirement then.

## Impact

- `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift`, `packages/mapigrade/notices/`.
- `packages/mapigrade/android/build.gradle.kts`: the AAR's name, and the Prefab module if the AAR renamed it.
- `packages/mapigrade/src/core/`: a recompile against the release's headers. Every FFI identifier that the plugin uses exists in them; `mln_runtime_options` and `mln_gesture_result` have new fields that the plugin doesn't set or read.
- Tests of gestures, assets and rendering that assert the earlier behavior.
- `docs/packaging.md`, `docs/releasing.md`, `docs/limitations.md`, `docs-local/open-gaps.md`, both READMEs' "Supported platforms" sections, both CHANGELOGs.
- Apps: Android builds download the runtime AAR from Maven Central instead of the hosted build's Android archives. iOS and macOS builds download the xcframework from the FFI's GitHub release.
