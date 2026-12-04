## 1. Native core

- [x] 1.1 Replace `MapTexture::SetAsleep(bool)` with `SetSleep(SleepKind)` (`kAwake`, `kKeepDisplayed`, `kKeepNothing`) and the target's `WillSleep()` with `WillSleep(SleepKind)`, including the changes between the two sleep kinds (D297). Verify with the C++ core tests (ctest) and the existing sleep integration tests on macOS.
- [x] 1.2 Keep a per-map hidden flag in `map_texture_api.cpp`, derive each map's sleep kind from it and from the engine and all-maps sleep, and add `map_texture_set_hidden(handle, hidden)` to the C ABI (D297). Verify with a native test that hides a map, hides and shows its engine, and checks the sleep kind after each step.
- [x] 1.3 In `ApplySleep(kKeepDisplayed)` release the display buffers except the slot Dart displays; keep the displayed slot's buffer as the fallback until Dart chooses a frame after the wake (D298). Verify with a native test that checks the frame of the kept slot is not overwritten before Dart chooses a later frame.

## 2. Platform targets

- [x] 2.1 Metal: in `WillSleep(kKeepDisplayed)` unregister the slots except the displayed one and, on iOS, schedule the texture cache flush; in `WillWake()` register the released slots (D298). Verify with an integration test on the iPhone 13 that expects exactly 1 live display buffer 3 s after the map is hidden.
- [x] 2.2 Android: in `WillSleep(kKeepDisplayed)` destroy the window surface, close the images except the one Flutter displays, release the readers and call `discardFreeBuffers()` on the kept image's reader (D299). Verify on the Pixel with `dumpsys meminfo` of a covered map before and after the change, and record the values in `docs/benchmarks.md`.

## 3. Dart

- [x] 3.1 Add the binding for `map_texture_set_hidden` and a hidden setter on `MapTextureController`. Verify through the widget tests of 3.2 with the fake controller, and the integration tests of 4.1 with the native binding: the FFI controller calls `@Native` functions, which a unit test can't replace.
- [x] 3.2 In `MapTextureView`, which `MapigradeMap` and the flutter_mapigrade layer use, set the map hidden from `TickerMode.getValuesNotifier` and `Visibility.of`, including at its first build (D300). Verify with widget tests: an opaque page pushed and popped (both widgets), a dialog shown, and an `IndexedStack` child hidden and shown.

## 4. Integration tests

- [x] 4.1 Add integration tests for the `map-texture` scenarios of "Maps hidden in a shown application sleep" and the new scenarios of "Maps sleep while the application is hidden" and "Display slots": page pushed and popped (kept frame, then the latest camera, no style load), camera set while hidden, application hidden and shown while the map is hidden, dispose while hidden, two maps with one hidden. Verify that they pass on macOS, the iPhone 13 and the Pixel.
- [x] 4.2 Add integration tests for the `map-widget` and `map-layer` scenarios, including the layer's children at the camera of the kept frame. Verify that they pass on macOS, the iPhone 13 and the Pixel.

## 5. Docs and release notes

- [x] 5.1 Update the Sleep section of `docs/architecture.md`, `docs/limitations.md`, and the Unreleased sections of both CHANGELOGs for library users. Verify by reading each against the code and the specs.
- [x] 5.2 Run the full validation: `openspec validate --strict`, `flutter analyze`, the Dart unit tests of all packages, the C++ core tests, and the macOS and Android debug builds. Verify that all pass.
