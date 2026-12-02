## Why

We want the next beta to use mln-rs `443145e`, which fixes the read-back of a layer's `visibility` (maplibre/mln-rs#1222). The FFI commit that records it, `f466a5b` (`main`, 2026-12-01), changes the gesture recognizer's C API (maplibre-native-ffi#1838 and #1845), so the native code of `mapigrade` doesn't compile against it.

## What Changes

- Pin the hosted build `maplibre-native-ffi-f466a5b` (FFI `f466a5b`, mln-rs `443145e`). The prerelease exists, its assets passed `shasum -a 256 -c SHA256SUMS`, and `scripts/pin_ffi.sh hosted maplibre-native-ffi-f466a5b` wrote the lock, `Package.swift` and the notices. Nothing is committed yet.
- Port the native code and the Dart gesture adapter to the new gesture API:
  - `mln_gesture_options` splits into `axes` (pan, zoom, bearing, pitch), `gestures` (drag, pinch, tap drag, double tap, two-finger tap, box zoom, deltas) and `metrics`. The double-tap and two-finger-tap zoom amounts move to `gestures.double_tap` and `gestures.two_finger_tap`.
  - A pointer down takes a drag action and flags instead of modes. Touch pointers have to opt into pinches and the double-tap drag with flags.
  - `MLN_GESTURE_INPUT_PINCH` is gone. A trackpad pinch becomes continuous deltas, a zoom of log2 of the scale and a bearing of minus the rotation, followed by `MLN_GESTURE_INPUT_DELTA_END`, or `MLN_GESTURE_INPUT_DELTA_CANCEL` when the platform cancels it. A delta has `has_anchor` and `anchor` instead of `position`.
  - The recognizer reports a new `MLN_GESTURE_EVENT_SINGLE_TAP`, and `MLN_GESTURE_EVENT_TAP` for each tap of a double tap.
- `DELTA_END` glides on every part that the deltas moved. A two-finger trackpad scroll on macOS therefore glides on when the fingers lift, as a trackpad pinch already does.
- A color that a style getter reads back has another form: `"rgba(255,0,0,1)"` instead of `["rgba", 255, 0, 0, 1]`. This affects `MapigradeController.style.rootProperty` and `layerProperty`. The API documentation, the tests and the CHANGELOG change with it.
- Keep the changes already made for mln-rs#1222: the tests check that `visibility` reads back as `"none"`, and the `layerProperty` documentation has no exception for it.
- Name the new hosted build in both READMEs and in the CHANGELOGs.

Not in this change:
- the FFI's new options with their defaults: anchors, drag and pinch rates, metrics, box zoom duration and delta timing;
- camera events' new `parts`;
- style transitions' `easing`;
- WebGL targets;
- replacing the Dart timer that holds a tap until a double tap is ruled out (design D239) with `SINGLE_TAP`.

## Capabilities

### New Capabilities

### Modified Capabilities

- `map-gestures`: "Desktop input" says that a two-finger trackpad scroll glides on when the fingers lift.
- `style-properties`: "Root properties" gives the new form of a color read back from the map.

## Impact

- Native code: `packages/mapigrade/src/core/map_texture_api.cpp` (`GestureOptionsOf`, `GestureInputOf`, `GestureResultOf`), the flattened gesture types in `packages/mapigrade/src/core/map_texture_api.h`, and the native tests in `packages/mapigrade/test/native/map_texture_tests.mm` that compare colors or send gesture inputs.
- Dart:
  - `packages/mapigrade/lib/src/texture/bindings.dart`, `map_texture_controller.dart` and `map_texture_controller_ffi.dart`, for the gesture input type and fields;
  - `packages/mapigrade/lib/src/map/gestures/map_gesture_adapter.dart`, for pointer downs and trackpad pan-zoom events;
  - the API documentation of the style getters in `packages/mapigrade/lib/src/mapigrade_controller.dart`.
- Tests: the unit tests of the gesture adapter, the integration tests in `packages/test_harness/integration_test/style_properties_test.dart` that compare colors, and the gesture integration tests, which check that the defaults of the restructured options keep the gestures' behavior.
- `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift` and `packages/mapigrade/notices/`. The Darwin notices gain the crates of the Vulkan and OpenGL backends, which the macOS build of `f466a5b` includes.
- `packages/mapigrade/README.md`, `packages/flutter_mapigrade/README.md`, both CHANGELOGs, and `docs/upstream-fixes/mln-rs-layer-visibility-read.md`.
- Building the hosted build on a Mac needs Homebrew's `vulkan-loader` and `molten-vk`, which the FFI's `.config/mise.macos.toml` lists. `docs/releasing.md` names the build's prerequisites.
