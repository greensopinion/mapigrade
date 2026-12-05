## Unreleased

- `package:mapigrade/mapigrade.dart` exports `LatLng`, the coordinate type of the API, from `latlong2`. An app no longer needs a `latlong2` dependency or the import of `package:latlong2/latlong.dart` to use the package; an app that has them compiles as before, but the analyzer reports `unnecessary_import` in a file that imports both and uses only `LatLng` from `latlong2`; remove the `latlong2` import there. If your app also imports another library that declares its own `LatLng`, hide one of the two, for example `import 'package:mapigrade/mapigrade.dart' hide LatLng;`.
- Uses MapLibre Native FFI release 0.202612.2, an official MapLibre release, in place of the build of FFI commit `f466a5b` that this repository hosted. Android builds download the FFI's runtime AAR from Maven Central, and iOS and macOS builds download `MaplibreNativeC.xcframework.zip` from the FFI's GitHub release.
- A pinch, a twist and a two-finger pan or tilt start once the fingers have moved more than 8 logical pixels, and the camera follows the fingers from there. Before, they started after about 2 logical pixels.
- `MapigradeController.attribution` lists the attribution that the sources of the loaded style require, as `MapigradeAttribution` entries with a text and a link, and notifies its listeners when it changes. Show it on or next to the map, as the OpenStreetMap licence and most tile providers require.
- A map releases its renderer and display buffers while the app is shown but the map isn't, for example under a pushed page or in an `IndexedStack` child that isn't shown. When the map is shown again, it displays its last frame until it has rendered a new one with its tiles and overlays loaded, or for at most 2 s; labels then fade in. A map under a dialog or another route that isn't opaque keeps rendering.
- Fixed: on Android, resizing a map several times in quick succession, for example during a layout animation, reported `MapigradeRenderException: eglCreateWindowSurface failed`, in 0.2.0-beta.6. The map displayed frames of the last size.
- Fixed: when the app was shown again, a map displayed frames without its overlays, such as polylines, and without the tiles it hadn't loaded yet, until it had loaded them again, in 0.2.0-beta.6. The map now stays empty until it has loaded them, for at most 2 s.
- iOS and macOS apps no longer need `STRIP_STYLE = non-global`.
- **BREAKING**: macOS release builds fail if the app sets `ARCHS = arm64`. Remove it from `macos/Runner/Configs/AppInfo.xcconfig`.
- **BREAKING**: `flutter build ios --simulator` fails. Use `flutter run` or `flutter test` on a simulator instead. You can remove `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.
- **BREAKING**: `MapigradeMap` takes its style as `style`, a `StyleSource`, instead of `styleUrl` or `styleJson`. Replace `styleUrl: url` with `style: StyleSource.url(url)`, and `styleJson: json` with `style: StyleSource.json(json)`.
- **BREAKING**: `MapigradeController.queryRenderedFeatures`, `MapigradeController.queryRenderedFeaturesInRect` and the methods of `MapigradeController.style` complete their `Future` with an `ArgumentError` for an invalid argument, such as a negative radius, instead of throwing it. If you catch the `ArgumentError` with `try`/`catch` around a call that you don't `await`, `await` the call or handle the error on its `Future`.
- **BREAKING**: invalid arguments throw in release and profile builds too, where only debug builds failed an assertion before:
  - `HttpHeaderRule` throws an `ArgumentError` for an invalid header name, for a value with a control character other than horizontal tab, and for a header that MapLibre or the platform manages, such as `Host` or `User-Agent`. Before, the map widget reported the managed header as a `MapigradeCreateException`. The message names the header and doesn't contain its value. If you handled that `MapigradeCreateException`, handle the `ArgumentError` where you create the rule instead.
  - `MapigradePolyline` throws an `ArgumentError` that names the argument for a negative width, for invalid `dashes`, for invalid `gradientStops` or empty `gradientColors`, and for `gradientColors` given together with `dashes`.
  - `MapigradePolylineLayer` throws a `StateError` when it isn't below a map widget. Before, a release build drew nothing.
  - `MapigradeMarkers` throws an `ArgumentError` that names the marker's index for a marker whose `altitude` isn't finite, and a `StateError` when it isn't below a `MapigradeMap`. `MapigradeMarker` stays `const`.
  - Giving a `MapigradeController` or a `MapigradeCameraController` to a second map widget while another map widget has it makes the second widget throw a `StateError` in the next frame. Moving a controller from one map widget to another in one rebuild doesn't throw.

  Pass valid arguments, and give each controller to one map widget at a time.

## 0.2.0-beta.6

- Maps release their renderer and display buffers while the app is hidden. On iOS, with one full-screen map, this reduced the app's dirty shared memory in the background from 82 MB to 33 MB. A map keeps its state, but loads its tiles again when the app is shown, so it is empty for a moment.

## 0.2.0-beta.5

- This beta uses the same build of MapLibre Native FFI as 0.2.0-beta.4, which MapLibre didn't publish: FFI commit `f466a5b`, with mln-rs commit `443145e`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-f466a5b`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-f466a5b).
- Fixed: iOS builds failed with "'libproc.h' file not found" in 0.2.0-beta.4.

## 0.2.0-beta.4

- This beta uses a build of MapLibre Native FFI that MapLibre didn't publish: FFI commit `f466a5b` on `main`, with mln-rs commit `443145e`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-f466a5b`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-f466a5b).
- `MapigradeMarker.altitude` places a marker at a height in meters above the ground, terrain included, for example to keep a weather icon above a point of a route when the map is tilted. The marker is ordered, scaled with perspective and hidden by the point at that height. Markers at any altitude aren't hidden behind terrain.
- On macOS, `MapigradeMap` keeps panning after a two-finger scroll on a trackpad when the fingers lift while they move, and slows down to a stop, as it already keeps zooming after a trackpad pinch.
- On touch screens, a double-tap drag in `MapigradeMap` zooms around the middle of the map instead of around the point where the finger pressed.
- A double tap in `MapigradeMap` needs the second tap within 300 ms of the first, instead of 500 ms, which matches the time for which `onTap` waits for a second tap. A second tap after 300 ms is a tap of its own.
- **BREAKING**: a color that `MapigradeController.style.rootProperty` or `layerProperty` reads back has another form: a color set as `"#ff0000"` reads back as the string `"rgba(255,0,0,1)"` instead of the list `["rgba", 255, 0, 0, 1]`. If your code compares or parses a color that it read back, change it to the new form, or keep the value that you set.
- Fixed: `MapigradeController.style.layerProperty` returned null for a layer's `visibility` in 0.2.0-beta.3.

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
