## Why

`mapigrade` 1.0.4 pins FFI release v0.202612.3, with mln-rs `ed7821d`. FFI release v0.202612.5 (FFI commit `6df17f1`, mln-rs `7c072e8`) contains 134 mln-rs commits more, with fixes that apps observe:

- On Android, maps loaded slowly on networks with broken IPv6 (mln-rs#1886).
- Android apps without the `ACCESS_NETWORK_STATE` permission crashed on their first HTTP request (mln-rs#1909).
- GL on Adreno didn't keep the depth and stencil that a pass loads (mln-rs#1929).
- Labels kept the previous style's glyphs, and draped layers uncovered terrain.
- A style change costs 83% less (mln-rs#1925), and the first map no longer waits 20–40 ms for the system fonts (mln-rs#1918).

mln-rs main is 4 commits ahead of `7c072e8`, and we need none of them. The release changes the C API in ways that reach our public API: the camera no longer has padding, and momentum and detents moved from the gesture recognizer to the map.

## What Changes

- Pin FFI release v0.202612.5.
- Accept its npm packages although they are younger than 21 days. The exception applies to this version only. Our review found that:
  - the web build's 360 Rust crates are the same as in 0.202612.3;
  - the JavaScript changes are generated code with no new use of network APIs or `eval`;
  - the provenance names the release's tag, commit and workflow.
- Port the C++ core, the platform targets, the native tests and the web controller to the release's API:
  - convert between coordinates and screen points with the map's own conversion functions;
  - set momentum and the snap to north through the map's options;
  - report notches from the map's events.
- **BREAKING**: `MapigradeCamera.padding` is replaced by `MapigradeCamera.focus`, a `FractionalOffset` that places the camera's center in the widget. The default is the middle. To migrate, change padding of `top` and `bottom` in a map of height `h` to a focus whose `dy` is `(top + (h - top - bottom) / 2) / h`, and likewise for `dx`.
- `MapigradeCameraController.fitBounds` keeps its `padding`. The area fits in the widget less the padding and is centered in what remains, as before. The camera's focus after the fit is the middle of that area. Before, the camera's padding after the fit was the fit's padding.
- Glides on Android and on web follow the FFI's default friction instead of Android's fling curve. For an app this means:
  - hard flings glide less far;
  - releases slower than 200 logical pixels per second don't glide. Android's curve made them glide at most 12 logical pixels.
  - iOS and macOS keep friction with a half-life of 346 ms.
- Take the release's other gesture defaults. The snap to north and the resistance near north keep their angles and duration.

Not in this change: the map's padding, which `mln_map_options` now has; a public API for momentum; the release of a new version.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-widget`: the requirement "Camera fields", with a focus in place of padding, replaces "Camera model", because a MODIFIED requirement can't drop its scenario "Padding moves the center". New requirements "Focus argument errors" and "Fit placement".
- `map-texture`: the requirement "Camera of each displayed frame" refers to "Camera fields".
- `map-gestures`: the new requirement "Glide decay" states the glides per platform; "Touch gestures" refers to it.
- `demo-app`: the flyover's deterministic camera includes the focus in place of the padding.

## Impact

- **Pin**: `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift`, `packages/mapigrade/notices/`, `assets/web/`.
- **Native code**: `packages/mapigrade/src/core/` (`abi_conversion.h`, `frame_ground.h`, `map_texture.cpp`, `map_texture_api.h`), the Metal and Android targets, and `packages/mapigrade/test/native/`.
- **Web**: `lib/src/texture/web/binding.dart`, `map_texture_controller_web.dart`.
- **Public API**: `MapigradeCamera` (**BREAKING**), and the API documentation of `MapigradeCameraController.fitBounds` and `MapigradeGestures`.
- **Demo**: the flyover's follow camera uses a focus.
- **Documents**: `docs/ffi-builds.md` (the npm exception), both CHANGELOGs, `docs/benchmarks.md` if the numbers change.
- **Apps**: the Epic Ride Weather app's follow camera and `screen_clearance.dart` read `MapigradeCamera.padding`, and must move to `focus` when they take the new version.
