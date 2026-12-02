## Context

See proposal.md for the motivation.

- The lock pins the hosted build `maplibre-native-ffi-769990a`: FFI `769990a` with mln-rs `34f4215`. The working tree already pins the hosted build `maplibre-native-ffi-f466a5b`, made with `scripts/build_hosted_ffi.sh` and checked against its `SHA256SUMS` (designs D269 to D278). FFI `f466a5b` is upstream `main` and records mln-rs `443145e`, which has `34f4215` as an ancestor and contains maplibre/mln-rs#1222.
- The C++ core calls the FFI's C API. Dart binds only the core's `map_texture_*` functions. For the gesture recognizer, the core has flattened copies of the FFI's types (`map_texture_gesture_options`, `_input`, `_event`, `_result` in `src/core/map_texture_api.h`), and `map_texture_api.cpp` converts them (designs D237 and D240 of the add-mapigrade-map change).
- With the new pin, `map_texture_api.cpp` doesn't compile: the native tests stop at the compiler's error limit, and `flutter build macos` in `packages/test_harness` fails with 19 errors. The changes to `gesture.h` are the cause. The changes to `render_target.h`, `texture.h`, `runtime.h`, `projection.h`, `style_expression.h` and `gpu_device.h` add API (WebGL targets, camera-change parts) or change comments, and break none of our calls. `style.h` removes `mln_map_set_style_light_property` and `mln_map_get_style_light_property`, which we don't call: `light` goes through the root-property calls.
- maplibre-native-ffi#1838 moved platform pinches to continuous deltas with `DELTA_END` and `DELTA_CANCEL`. maplibre-native-ffi#1845 split `mln_gesture_options` into `axes`, `gestures` and `metrics`, replaced a pointer's `modes` with `drag_action` and `flags`, and added `SINGLE_TAP`.
- The style getters now encode a color as `"rgba(255,0,0,1)"`. `mln_style_expression_evaluate` keeps `["rgba", …]`, but we don't call it.

## Goals / Non-Goals

**Goals:**
- The package builds and passes its tests at `f466a5b` on macOS, iOS and Android, from the hosted build.
- Gestures behave as `map-gestures` specifies, with the one change in "Desktop input".

**Non-Goals:**
- The FFI's new gesture settings: anchors, drag and pinch rates, metrics, the box zoom's duration, delta timing, platform flings with measured speeds, and `SINGLE_TAP`.
- Camera events' `parts`, style transitions' `easing`, and WebGL.

## Decisions

### D283. The flattened gesture input follows the FFI's new input

`map_texture_gesture_input` keeps one field per FFI field, as before.

- It drops `scale`, `rotation` and `phase`.
- It adds `drag_action` and `flags` for `POINTER_DOWN`, and `has_anchor` for `DELTA`.
- `x` and `y` give a delta's anchor.
- `modes` stays for `MODES`.

The type values follow `mln_gesture_input_type`: 7 is `DELTA_END` and 8 is `DELTA_CANCEL`. `DELTA_END` is sent without a fling, because Flutter's `PointerPanZoomEndEvent` has no velocity; the recognizer then glides at the speed of the last 100 ms of deltas. `GestureInputType`, `GestureInput`, the FFI struct in `bindings.dart` and its conversion in `map_texture_controller_ffi.dart` change with it.

Alternative: keep the old flattened pinch, and convert it to deltas in C++. Dart would then describe an input that the FFI no longer has, and the conversion's state, the last scale and rotation, would sit in C++ instead of in the adapter that already keeps it.

### D284. Pointer downs choose a drag action and flags in Dart

The adapter decides what a pointer does from the platform event, as it decided the modes:

- A pointer with the right mouse button gets `MLN_GESTURE_DRAG_ROTATE`. Every other pointer gets `MLN_GESTURE_DRAG_PAN`, so that the held keys' modes (`MODES`) still select a rotation or a box zoom for it.
- A touch pointer gets `MLN_GESTURE_POINTER_ALLOW_PINCH | MLN_GESTURE_POINTER_ALLOW_TAP_DRAG`. Before #1845, a touch pointer had both implicitly. Mouse and pen pointers get no flags, as before.

### D285. Gesture options map to the axes and the tap zooms only

`GestureOptionsOf` sets the following and leaves every other setting at the FFI's defaults:

- `axes.pan`, `axes.zoom`, `axes.bearing` and `axes.pitch`, from `MapigradeGestures` and the momentum of design D240, as before;
- `gestures.double_tap` and `gestures.two_finger_tap`: each is `enabled` when its zoom amount isn't 0, with `zoom_levels` set to that amount.

A disabled tap zoom still reports its event, as a zoom of 0 did before. A disabled `axes.zoom` stops pinches, double-tap drags and tap zooms from zooming, as before.

When the FFI changes a default, we evaluate the change, and we usually take the new default. We set an option to the earlier value only when the new default breaks a requirement or makes a gesture worse for users, and we record why. We compared the recognizer's defaults in mln-rs `34f4215` and `443145e`, and we take every new default:

- A double-tap drag (quick zoom) zooms around the camera center instead of the point where the finger pressed. While the finger moves, its position isn't a point that the user aims at, and mln-rs chose the camera center on purpose. No requirement specifies the anchor.
- The taps of a double tap must be within 300 ms and 40 logical pixels of each other, instead of 500 ms and 30 pixels. The 300 ms match Flutter's `kDoubleTapTimeout`, for which the adapter holds a tap (D239). With 500 ms, a second tap between 300 and 500 ms zoomed the map after `onTap` had been called.
- A touch moves 8 logical pixels before the recognizer starts a drag, instead of 3. It has no effect in `MapigradeMap`, because the gesture arena passes a drag to the recognizer only after Flutter's pan slop of 18 pixels (D238).
- The rotate drag's and the pinch tilt's 0.5 degrees per pixel, the double-tap drag's 1/128 level per pixel, the pinch thresholds, the long press's 500 ms and the box zoom's 500 ms are unchanged.

### D286. A trackpad pan-zoom is one continuous delta per update

`PointerPanZoomStartEvent` resets the adapter's last scale and rotation and sends nothing. Each `PointerPanZoomUpdateEvent` sends one continuous `DELTA`, anchored at the event's position, that contains:

- the pan, when pan is on;
- a zoom of log2 of the scale since the last update, when zoom is on;
- a bearing of minus the rotation since the last update, in degrees, when rotate is on.

The update sends nothing when all three are 0. `PointerPanZoomEndEvent` sends `DELTA_END`. A pan-zoom pointer that Flutter takes away sends `DELTA_CANCEL`.

`DELTA_END` glides every part that the deltas moved, so a two-finger scroll now glides on. Before #1838, only a pinch's zoom and rotation glided. A glide after a two-finger scroll matches Flutter's scrollables and macOS's own maps. The `map-gestures` delta specifies it.

### D287. Taps keep the Dart timer

The recognizer now reports `TAP` for each tap of a double tap, and `DOUBLE_TAP` on the second lift. The adapter already drops a `TAP` whose result also has a `DOUBLE_TAP`, and holds a first `TAP` until Flutter's `kDoubleTapTimeout` passes (D239), so `onTap` keeps its behavior. The task that checks taps confirms that both events of the second lift arrive in one result. If they don't, the adapter also drops a held tap when a `DOUBLE_TAP` arrives, as it does now. The adapter ignores `SINGLE_TAP`.

### D288. A color reads back in the map's new form

`MapigradeStyle` passes the getters' JSON through, as before. Its documentation and the `style-properties` scenario name `"rgba(255,0,0,1)"`. We don't convert to the earlier form, because the getters return the value as MapLibre encodes it (design of the add-style-properties change), and an application that compared the earlier form has to change either way.

## Risks / Trade-offs

- [The FFI's new defaults differ from the old ones in ways that no test checks] → We compared the defaults in the mln-rs source, and D285 lists each difference and why we take it. The gesture integration tests on macOS, the iPhone 13 and the Pixel check the specified gestures.
- [The 54 mln-rs commits after `34f4215` may change rendering or performance] → The full integration test suites on the three platforms. We don't run the benchmarks unless a test or the manual check shows a regression.
- [`f466a5b` has no FFI release, so the beta depends on our hosted build again] → As for 0.2.0-beta.2 and beta.3, the CHANGELOGs and READMEs name the build and say that MapLibre didn't publish it.

## Migration Plan

Commit the pin and the port together, because the native code doesn't build with one and not the other. Then prepare the beta from a `release/<version>` branch, as `docs/releasing.md` describes.

## Open Questions

None.
