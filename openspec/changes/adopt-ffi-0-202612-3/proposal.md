## Why

`mapigrade` 1.0.2 pins the hosted build `maplibre-native-ffi-6d1a5ed-2`. A stable version needs a release pin, and the only exception is 1.0.x with that build, so we can't publish 1.1.0 with the current pin. We kept the hosted pin because `scripts/pin_ffi.sh` has no source of browser modules for a release pin. MapLibre publishes the browser modules of each FFI release as npm packages, so a release pin can have a map on web.

FFI release v0.202612.3 (FFI commit `5a5e38e`, mln-rs commit `ed7821d`) contains both commits of our hosted build and fixes that apps observe, such as maps that stopped after Safari restarted its networking process, and buildings that disappeared over terrain in pitched views.

## What Changes

- Pin FFI release v0.202612.3 with a release pin. Android builds get the FFI from Maven Central again, and iOS and macOS builds get the xcframework from the FFI's GitHub release.
- Take the browser modules of a release pin from the npm packages `@maplibre/native-ffi`, `@maplibre/native-ffi-runtime-webgl` and `@maplibre/native-ffi-runtime-webgpu`. Our scripts download the package archives and never run an npm client. `maplibre_ffi.lock` states their SHA-512 hashes. Switching the pin checks each archive's provenance, age, install scripts and dependencies.
- Accept the packages of 0.202612.3 although they are younger than 21 days. The exception applies to this version only.
- Port the C++ core, the Metal and Android targets, the native tests and the web controller to the release's API, in which maps own their render target and 56 of the 295 FFI identifiers that we use no longer exist.
- Match the URL patterns of header rules in `mapigrade`, because the release has no URL patterns of its own. The rules behave as before.
- Keep the map's bearing free at every zoom, for `MapigradeMap` and `MapigradeLayer`. The release locks the bearing to north below zoom 5.5 by default.
- Keep the maximum pitch of `CameraLimits` the same at every zoom. The release decreases it at low zoom by default.
- **BREAKING**: a gesture can move the camera of `MapigradeMap` a little past its zoom, pitch and bounds limits, and the camera returns to the limit when the gesture ends. While it is past a limit, the camera that `MapigradeCameraController` reports is too. Camera commands stay within the limits.
- A twist turns the map more slowly near north, as long as the snap to north is on.
- Render again after the GPU device is lost, such as when iOS rejects the map's GPU work in the background, with a new FFI device.

Not in this change: new public API for the bearing lock, the elastic limits or the resistance near north; the release of 1.1.0 itself.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-distribution`: browser modules come from the pinned build, a hosted build or a release; the checks on npm packages; the pin script writes their hashes.
- `third-party-notices`: the notices on web come from the pinned build's browser modules.
- `map-texture`: web is supported with a release pin; a map recovers after its GPU device is lost.
- `map-widget`: gestures can take the camera past its limits until they end; the maximum pitch applies at every zoom and the bearing has no limit; `Mapigrade.isSupported` on web no longer depends on a hosted pin.
- `map-gestures`: resistance near north.
- `map-layer`: rotation applies at every zoom; `MapigradeLayer.isSupported` on web no longer depends on a hosted pin.
- `demo-app`: the demo runs on web with either pin, and the public web demo is deployed from a release tag with either pin.

## Impact

- **Pin**: `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift`, `packages/mapigrade/notices/`, `packages/mapigrade/pubspec.yaml`, `lib/src/texture/web/browser_modules.dart`.
- **Scripts**: `scripts/pin_ffi.sh`, `scripts/fetch_web_ffi.sh`, and the skill `maplibre-ffi-pin`. `.github/workflows/deploy-demo.yml` fails today for a release pin and no longer does.
- **Native code**: `packages/mapigrade/src/core/`, `MapTextureMetal.mm`, `map_texture_android.cpp`, and `packages/mapigrade/test/native/`.
- **Web**: `lib/src/texture/web/binding.dart`, `web_runtime.dart`, `map_texture_controller_web.dart`.
- **Public API**: no signature changes. The API documentation of `CameraLimits`, `MapigradeCameraController` and `MapigradeGestures` changes.
- **Documents**: `docs/ffi-builds.md`, `docs/releasing.md`, `docs/limitations.md`, the READMEs of `mapigrade`, `flutter_mapigrade` and the demo, both CHANGELOGs.
- **Dependencies of apps**: Maven Central and the FFI's GitHub release replace our GitHub release. Apps make no request to npm, because the published archive contains the browser modules.
