## Unreleased

- `MapigradeMarker.altitude` places a marker at a height in meters above the ground, terrain included, for example to keep a weather icon above a point of a route when the map is tilted. The marker is ordered, scaled with perspective and hidden by the point at that height. Markers at any altitude aren't hidden behind terrain.

## 0.2.0-beta.3

- This beta uses the same build of MapLibre Native FFI as 0.2.0-beta.2, which MapLibre didn't publish: FFI commit `769990a`, with mln-rs commit `34f4215`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-769990a`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-769990a).
- Change the loaded style without reloading it, through `MapigradeController.style`. For example, show or hide a style layer, change its paint properties or `filter`, change the terrain's exaggeration or turn terrain off, or set a global-state value that the style's expressions read. The getters read the values back. Each style load discards these changes, so make them again in `onStyleLoaded`. When the map rejects a change, the call's `Future` completes with a `MapigradeStyleException`, whose `failure` says why, for example `notFound` for a layer ID that the style doesn't have. Known limitation: reading a layer's `visibility` returns null, because of a defect in MapLibre.
- Fixed: `MapigradeCameraController.fitBounds` ignored `padding`, `bearing` and `pitch` in 0.2.0-beta.2.
- Fixed: a font that fails to load, for example because the style's glyph server doesn't have it, is reported to `onError` again, as a `MapigradeLoadException` that names the font. 0.2.0-beta.2 didn't report it.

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
