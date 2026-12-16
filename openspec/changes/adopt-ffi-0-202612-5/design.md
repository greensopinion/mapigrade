## Context

See proposal.md, "Why". The current pin is release v0.202612.3: FFI commit `5a5e38e`, mln-rs `ed7821d`. Release v0.202612.5 is FFI commit `6df17f1fe` with mln-rs `7c072e8ce2137bcd3f74143bd044ee8569207009`. Its npm packages were published on 2026-12-16. Everything in this design comes from reading headers, mln-rs source and package contents. Nothing was built or run against the release.

**The API.** The release removed 73 identifiers from the headers, and our native code and tests use 25 of them:

| Removed | Our use | Replacement in v0.202612.5 |
|---|---|---|
| `mln_view_converter` and its functions | `frame_ground.h` and `map_texture.cpp` create a converter for a frame's view and convert with it | `mln_map_pixels_for_lat_lngs`, `mln_map_lat_lngs_for_pixels` and `mln_map_get_location_info`, which take the map and a view |
| `MLN_CAMERA_OPTION_PADDING`, `mln_camera.padding`, `MLN_CAMERA_FIT_OPTION_PADDING` | camera commands, the reported camera, fits | `focus` (`mln_focus`) on cameras and fits, and `margin` on fits. The map's padding (`mln_map_options.padding`) is the region that the app's UI covers |
| `mln_momentum_decay`, `mln_gesture_axis_options`, `MLN_GESTURE_PAN_OPTION_*`, `MLN_GESTURE_AXIS_OPTION_*` | `GestureOptionsOf()`: enabled axes, glides, momentum, snap to north | `mln_gesture_axes` for the enabled axes. `mln_map_options` with `MLN_MAP_OPTION_MOMENTUM` (`mln_camera_momentum`) and `MLN_MAP_OPTION_DETENTS` (`mln_camera_detents`) for the rest |
| `MLN_GESTURE_EVENT_NOTCH` and its data | haptic feedback at north | the runtime event `MLN_RUNTIME_EVENT_MAP_CAMERA_NOTCH` with `mln_runtime_event_camera_notch` |

Types also changed behind names that stayed. For example, `mln_camera_options` lost `padding` and gained `focus`. So a successful compile doesn't show that the port is complete.

We read the header contract of each FFI function and type that `packages/mapigrade/src/` uses (task 2.1). These differences behind names that stayed change our code:

| Changed | Our use | Change in our code |
|---|---|---|
| `mln_gesture_event_type`: with `MLN_GESTURE_EVENT_NOTCH` removed, `LONG_PRESS` is 4, `SINGLE_TAP` 5 and `DRAG_PENDING` 6 | Dart's `GestureEventType` repeats the numbers | `GestureEventType.longPress` is 4 |
| `mln_gesture_event` has no axis, kind or value | `map_texture_gesture_event` copied them for the notch | `map_texture_gesture_event` has the type, the pointer and the position only |
| `mln_map_snapshot.bounds` is `camera_settings` (`mln_camera_settings`), which also has the momentum and the detents | none before | the base momentum and detents come from `camera_settings` after the map's creation (D561) |
| `mln_camera_fit_options` sets `margin` and `focus`; the bits of its `fields` have new values | `FitCommandOf()` and the fit in `map_texture.cpp` | the fit sets `MLN_CAMERA_FIT_OPTION_MARGIN` and `MLN_CAMERA_FIT_OPTION_FOCUS` from the padding and the map's size (D560); the code uses the bits by name |
| `mln_gesture_options.axes` is `mln_gesture_axes`, with one `bool` per axis and an `MLN_GESTURE_AXES_*` bit for each | `GestureOptionsOf()` | sets the four bits and the four `bool`s |
| The runtime event `MLN_RUNTIME_EVENT_MAP_CAMERA_NOTCH` arrives only with `MLN_RUNTIME_EVENT_FLAG_MAP_CAMERA_NOTCH` in the map's event mask | the event mask of a map that owns its camera | the mask has the flag (D563) |
| In the TypeScript binding: `MapHandle.viewConverterCreate` is removed, and `pixelsForLatLngs`, `latLngsForPixels` and `getLocationInfo` of `MapHandle` take the view; `Camera.padding` is `focus`; `CameraFitOptions` has `margin` and `focus`; `GestureAxes` has one `boolean` per axis; `MapSnapshot` has `cameraSettings`; the runtime event 25 has the payload `cameraNotch` | `binding.dart` and `map_texture_controller_web.dart` | as in the C++ core |

`mln_map_viewport` gained `padding`, `mln_tile_id` lost `wrap`, and `MLN_TILE_OPERATION_NULL` was removed. Our code uses none of them, and `MLN_TILE_OPERATION_ERROR` kept its value.

**The npm packages.** We examined the three packages at 0.202612.5 on 2026-12-16 with `scripts/check_ffi_npm_packages.py --accept-npm-age 0.202612.5`, and compared them with those of 0.202612.3, for which the user made the earlier exception after the review in the design of adopt-ffi-0-202612-3:

| Check | Result |
|---|---|
| SHA-512 hash equals the registry's | passed for all three |
| Provenance names `maplibre/maplibre-native-ffi`, the tag `v0.202612.5` and its commit | passed for all three; the signer is the workflow `release.yml` at the tag on a GitHub-hosted runner |
| Install scripts | none |
| Dependencies | none; `@maplibre/native-ffi` has optional peer dependencies on the FFI's own runtime packages only |
| Rust crates of the web build (`bindings/typescript/web/Cargo.lock`) | the same 360 crates with the same checksums as in 0.202612.3 |
| SBOM | one third-party component added: `hashlink` 0.12.2. It was already in the lock file and is now linked: mln-rs#1887 uses it. crates.io published it on 2026-09-07; its publisher is its maintainer |
| JavaScript | the `snippets/` files are unchanged from 0.202612.3; the other changes are export lists, renumbered generated shims, generated `Intl.Collator` bindings in the text shaper, and the API changes in the bundle. No new use of `fetch`, `XMLHttpRequest`, `WebSocket`, `eval`, `new Function`, `importScripts`, cookies or storage; every URL is a documentation link |

As for 0.202612.3, we didn't rebuild the wasm modules from source or audit the upstream build's tools.

## Goals / Non-Goals

**Goals:**

- A release pin of v0.202612.5 with which the packages build and their tests pass on macOS, iOS, Android and web.
- The public camera model of the release, with a focus in place of padding.
- The platform feel of glides on iOS and macOS, and the FFI's behavior everywhere else.

**Non-Goals:**

- The map's padding (`mln_map_options.padding`). It describes a region that the app's UI covers, and draws the same picture as a focus. What it adds is a smaller frame for fits and flights, and a choice of what stays in place when the region changes (`mln_padding_keep`). No app of ours covers the map with UI, and adding it later doesn't break the API.
- Public API for momentum, detents or notches.
- Android's fling curve.

## Decisions

### D555: Pin release v0.202612.5

Use `scripts/pin_ffi.sh release v0.202612.5 --accept-npm-age 0.202612.5`. mln-rs main is four commits ahead of the release (`920f365`, `2fce5d5`, `656ab2b`, `aecbc6e`: web download size, web handle release, transition timing, a CI test). We need none of them, so a hosted build isn't worth leaving the release pin.

### D556: Accept the npm packages of 0.202612.5

The user accepted the packages of 0.202612.5 on 2026-12-16 after the review in "Context". The exception applies to this version only, like the exception of D480 for 0.202612.3. Record it in `docs/ffi-builds.md` with its reason. For a later version, wait 21 days or ask the user.

### D557: Port the calls in place

Port each call where it is, as D487 did. Read the header contract of every FFI function and type that `packages/mapigrade/src/` and the web controller use, including those whose names stayed, and add each difference that changes our code to the table in "Context" before porting it.

### D558: Convert with the map and the frame's view

`frame_ground.h` and `map_texture.cpp` call `mln_map_pixels_for_lat_lngs`, `mln_map_lat_lngs_for_pixels` and `mln_map_get_location_info` with the map and the frame's `mln_view`, and no longer create or cache a converter per frame. The functions are marked `execution=snapshot`. Before the port, read their thread contract in the header. Today the conversions of `frame_ground.h` run on any thread, including the Dart thread, so the functions must allow calls from any thread. If they don't, stop and report.

The functions convert on the ground that the map drew last, not on the ground of the frame that the view comes from. Before the port, each frame's converter kept its ground. So after the map draws different terrain, for example a newly loaded elevation tile, a frame that Flutter still displays converts on the newer ground: `MapigradeFrame.project`, taps and raised markers can differ from where that frame draws the ground. Marker positions computed when the frame is recorded are unaffected. The C API has no function that converts on a frame's own ground. We accept a difference of up to 1 logical pixel for all releases, the tolerance of the marker scenarios; the terrain integration test checks it.

On web, the controller calls the binding's matching methods of the map handle in place of `viewConverterCreate`.

### D559: `MapigradeCamera.focus` replaces `padding`

`MapigradeCamera` has `focus`, a Flutter `FractionalOffset`, in place of `padding`. The focus maps to `mln_focus` directly: with no map padding, the visible area is the widget.

- **Type.** `FractionalOffset` has the same origin and range as `mln_focus` and adds no exported name. We rejected `Alignment`, whose range is -1 to 1, and `Offset`, which reads as pixels.
- **Argument errors.** `MapigradeCamera` stays `const`. `MapigradeMap` throws an `ArgumentError` naming `focus` when it is inserted or rebuilt with an initial camera whose focus has a `dx` or `dy` outside 0 to 1. A camera command completes with that error before it reaches the native code. This is the package-api requirement "Argument errors".
- **Reported cameras.** `MapigradeCameraController.camera`, `CameraChange` and `MapigradeFrame` report the focus of the frame's camera.
- **Rejected: keeping `padding` by setting the map's padding with each command.** That would turn a camera field into state of the map that gestures and later commands keep, and the reported camera's padding would no longer describe the camera.

A focus is a fraction, so after a resize the center is drawn at the same fraction of the new size. Padding kept the same number of logical pixels. The CHANGELOG states this with the migration.

### D560: A fit keeps its padding

`fitBounds(padding:)` keeps its name and its meaning: the area fits in the widget less the padding, centered in what remains. The core turns the padding into the fit's `margin`, which equals the padding, and the fit's `focus`, which is the middle of the widget less the padding, from the map's size when the command runs. The header of `mln_camera_fit_options` describes this combination for a fit centered in a frame that is off the visible area's middle. The camera keeps that focus after the fit, as it kept the fit's padding before.

We rejected renaming the parameter to `margin`. That would break every caller for a meaning that didn't change, and `flutter_map`'s `CameraFit` calls the same thing `padding`.

### D561: Momentum: the FFI's settings, with friction of 346 ms on iOS and macOS

`mln_map_options` sets `mln_camera_momentum` as a whole: every axis, each with a model, the model's parameters, and minimum, maximum and stop speeds. A zeroed value disables gliding. So:

1. When the map is created, after its creation completes, the core reads `camera_settings.momentum` and `camera_settings.detents` from `mln_map_get_snapshot()` and keeps them as the map's base settings.
2. `map_texture_gesture_options` replaces `momentum_model` with nothing and keeps `half_life_ms`. A positive `half_life_ms` replaces the half-life of each axis whose base model is friction, and keeps that axis's stop speed and limits. 0 keeps the base. An axis whose base model isn't friction keeps its base. In that case the FFI changed its default, and D564 applies.
3. With `glides` off, the core sets every axis's model to `MLN_MOMENTUM_MODEL_NONE`.
4. Dart sets `half_life_ms` to 346 on iOS and macOS, and to 0 on Android and on web, in every browser.

Base settings mean we copy no constant of the FFI's except the one that D240 chose. The FFI's tuning of the minimum, maximum and stop speeds still applies on every platform. We rejected writing all values ourselves, and copying Android's fling curve, which the C API doesn't provide: the user judged the shorter hard flings on Android an edge case.

### D562: The snap to north sets the bearing's detent

With the snap to north on, the core sets the base bearing detent. With it off, it sets a zeroed bearing detent, which disables both the snap and the resistance near north. The other axes keep their base detents. The notches keep the FFI's default, one at north, so that haptic feedback doesn't depend on the snap, as before. The FFI's default bearing detent has the 12-degree resistance at strength 0.5 and the snap within 7 degrees over 300 ms, which D485 and the `map-gestures` spec state.

The core sends the momentum and the detents with one `mln_map_set_options` call when the options change. It doesn't wait for the completion, because the recognizer's functions don't wait for the map thread.

### D563: Notches come from the map's events

The core adds `MLN_RUNTIME_EVENT_FLAG_MAP_CAMERA_NOTCH` to the map's event mask. `OnEvents` emits a new `MAP_TEXTURE_EVENT_NOTCH` with the axis, the value and the kind, and the gesture adapter plays the selection feedback for a bearing notch as it does now. The gesture result no longer has notches. On web, the controller subscribes to the same event in the binding and reports it the same way.

A notch now arrives through the event handler instead of the gesture call, a few milliseconds later. The FFI reports a notch at most every 50 ms and once per crossing. Check by hand that the feedback still coincides with the crossing (task 7.4).

### D564: Take the other changes as they are

As D490: where a test fails because the release behaves differently, first decide from the FFI and mln-rs source whether the new behavior is intended. If it is, change the test, and add a spec delta when a requirement states the earlier behavior. If it is a defect, stop and report it. This applies in particular to:

- the gesture defaults that the engine now reports (mln-rs#1869, #1877);
- pinches whose touches meet (#1952), and taps after a cancelled delta (#1953);
- fits and constraints measured from the focal point (#1893, #1905);
- counters of frames, draws and writes, which are now 64-bit (#1956), in the layer metrics.

### D565: Measure before accepting the release

Run the benchmarks of `docs/benchmarks.md` for pitch 0, pitch 60, terrain and globe with the old and the new pin on the Pixel, the iPhone 13 and in the browsers. Keep `lod_zoom_tolerance` at 1. Accept the release when the requirement "Frame rate" still passes and no median frame rate decreases by more than 10%. Otherwise stop, and report the numbers to the user.

## Risks / Trade-offs

- [The conversion functions don't allow calls outside the map thread] → D558 reads the contract first and stops if it doesn't hold. The frame-ground tests run conversions from the Dart thread while the map renders.
- [A displayed frame converts on a newer ground] → D558 accepts up to 1 logical pixel. In the failure on the iOS simulator in CI (2026-12-16), the difference was under 0.05 px.
- [The base settings are read before the FFI applies its defaults] → read them only after the map's creation completes. A native test compares the base momentum with the defaults that the header states.
- [Apps that compute padding in pixels see the center move after a resize] → the CHANGELOG states it with the migration. The Epic Ride Weather app is the only known consumer of `padding`.
- [Haptic feedback is late] → task 7.4 checks by hand on the iPhone 13 and the Pixel. If the feedback is noticeably late, stop and report.
- [The npm packages contain an attack that the checks don't find] → the same accepted risk as for 0.202612.3. The packages' inputs are the same crates as before, and the provenance ties them to the release's workflow.

## Migration Plan

- Apps replace `MapigradeCamera.padding` with `focus`, as the CHANGELOG entry describes. `fitBounds` needs no change.
- Rollback: pin v0.202612.3 again with `scripts/pin_ffi.sh release v0.202612.3`, and revert the commits of this change.

## Open Questions

- mln-rs#1879 lifts the 60 Hz pacing on iOS when no frame rate limit is set. The iPhone 13 has a 60 Hz display. Whether a ProMotion iPhone now renders at 120 Hz with our frame demand doesn't change this change. Measure it when a benchmark on a 120 Hz device is next needed.
