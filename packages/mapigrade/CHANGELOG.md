## Unreleased

- `MapigradeController.style` returns a `MapigradeStyle`, which sets and reads root properties (such as `terrain`), style layer properties (such as `visibility`, paint properties and `filter`) and global-state properties of the loaded style, without a style reload. These properties belong to the loaded style: each style load discards them, so set them again from `onStyleLoaded`. A call that the map rejects completes with a `MapigradeStyleException`, whose `MapigradeStyleFailure` says why.
- A glyph range that fails to load is reported to `onError` again, as a `MapigradeLoadException` that names the range and the font stack. 0.2.0-beta.2 didn't report it. The package no longer sets a process-wide MapLibre log callback.
- `MapigradeCameraController.fitBounds` applies its `padding`, `bearing` and `pitch` again. 0.2.0-beta.2 ignored them.

## 0.2.0-beta.2

- Supports Android again. The map is drawn by mln-rs, the Rust port of MapLibre Native, at commit `34f4215`, through MapLibre Native FFI at commit `769990a`: FFI `main` at `06a6848`, with mln-rs moved to `34f4215`. No FFI release contains them yet. mln-rs `34f4215` formats numbers without ICU's C library, which App Store Connect doesn't accept in iOS apps (maplibre/mln-rs#1181). The Android, iOS and macOS builds download a build of that commit from this repository's GitHub release [`maplibre-native-ffi-769990a`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-769990a), which MapLibre didn't publish.
- A style with a `terrain` property draws 3D terrain. Polylines lie on it, and markers, `MapigradeFrame`'s conversions and the coordinates of taps use the ground that the displayed frame draws, terrain included. `MapigradeFrame.project`'s `altitude` is above the drawn ground.
- **BREAKING**: `CameraLimits.maxPitch` defaults to 85 instead of 60, so that the camera can look across terrain.

## 0.2.0-beta.1

- This beta supports iOS and macOS only: it uses a version of MapLibre Native FFI that has no release yet, and Android builds need the FFI's release from Maven Central. On Android, apps build and run, and `Mapigrade.isSupported` is false.
- First release. It contains:
  - `MapigradeMap`, a map widget with MapLibre's gestures and camera. The camera (`MapigradeCamera`) has pitch, roll, field of view and padding, and `CameraLimits` keeps it within zoom and pitch ranges and `GeoBounds`.
  - `MapigradeCameraController`, which jumps, eases or flies the camera, or fits it to bounds. Each of these completes with how the transition ended (`CameraTransitionOutcome`). The controller also gives the camera of the displayed map frame, and streams of camera changes and of rests.
  - Touch, trackpad, mouse and keyboard gestures, which share input with other widgets through Flutter's gesture arena. `MapigradeGestures` turns each gesture on or off. `onTap`, `onLongPress` and `onSecondaryTap` report the position and the coordinate (`MapigradeTap`).
  - `MapigradeMarkers`, which places widgets at coordinates, upright or lying on the map (`MarkerAlignment`), and `MapigradeFrame`, which converts between coordinates and positions on the map.
  - `MapigradePolylineLayer`, whose polylines the map draws among the style's layers, and `MapigradeController`, for feature queries and feature state.
  - `Mapigrade.isSupported` and `Mapigrade.maximumCacheSizeBytes`.
- The map is drawn by mln-rs, the Rust port of MapLibre Native, through MapLibre Native FFI at commit `4371ff6`, which no FFI release contains yet. The iOS and macOS builds download a build of that commit from this repository's GitHub release [`maplibre-native-ffi-4371ff6`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-4371ff6).
