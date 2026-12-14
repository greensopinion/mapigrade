# Proposal

## Why

On macOS, an application can crash when a map goes to sleep or is disposed while Flutter draws the map's last frame. mapigrade 1.0.2 has this defect: the cause is a race in Flutter's macOS engine, which frees a texture on the main thread while its raster thread still reads it, and mapigrade causes it each time it unregisters a map's textures.

MapLibre Native FFI 0.202612.3 (change `adopt-ffi-0-202612-3`) makes the crash more likely, because a map then reports that it is idle about 30 ms after a wake instead of about 310 ms. With it, both full runs of the macOS integration tests crashed. This change is therefore merged and released first, as a patch release of 1.0.x.

## What Changes

- On macOS, a map stops giving frames to its Flutter textures as soon as it sleeps or is disposed, and unregisters them only after Flutter's raster thread has finished any read that had started.
- On macOS, a map that wakes registers new textures, because the earlier ones can still be registered.
- A new integration test makes the race occur reliably, by slowing down the read of a texture. It crashes on macOS without the fix. It also runs on iOS, to confirm that iOS isn't affected.
- A draft of an issue for Flutter. It is posted only after the user approves it.

No exported API changes. iOS, Android and web are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement that releasing a map's Flutter textures doesn't crash the application while Flutter reads them.

## Impact

- `packages/mapigrade/darwin/mapigrade/Sources/mapigrade/MapTextureMetal.mm`: the Flutter textures and their registration.
- The native test hooks of `mapigrade` (`package:mapigrade/src/testing.dart`), and `packages/test_harness/integration_test/map_texture_test.dart`.
- `docs/architecture.md`, and the CHANGELOGs of `mapigrade` and `flutter_mapigrade`.
- `adopt-ffi-0-202612-3` changes the same native file. Its branch is rebased onto this change, and its macOS test run (task 6.3) waits for it.
