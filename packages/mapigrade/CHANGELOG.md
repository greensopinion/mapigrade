## Unreleased

- Markers support maps drawn as a globe, with the style's `projection` set to `globe` or `vertical-perspective`. On a globe, a `MapigradeMarker` with the default `pitchAlignment` and `altitude` is drawn where the map draws its coordinate, and is hidden while its coordinate is on the far side of the globe. Before, markers were drawn at wrong positions on a globe, and markers on the far side were drawn over it.
- `MapigradeFrame.globe` states whether the displayed frame draws the map as a globe. On such a frame, `MapigradeFrame.project` gives no position for a coordinate on the far side of the globe or for an `altitude` other than 0, and `unproject` gives no coordinate for a position outside the globe.
- Known limitation: on a globe, markers with `pitchAlignment: MarkerAlignment.map` or an `altitude` other than 0 aren't drawn, and markers aren't scaled with perspective. With `rotationAlignment: MarkerAlignment.map`, a marker turns with the camera's bearing, which is north only at the map's center. With the projection `globe`, the map draws Mercator from zoom 12, and these markers are drawn again.
- Known limitation: on a globe, `MapigradeController.queryRenderedFeatures` and `queryRenderedFeaturesInRect` query a different area than the one the map draws at the given position.
- `MapigradeMap` runs in desktop browsers: Chrome, Safari and Firefox, with WebGPU or WebGL2. The style, camera commands and limits, the camera controller and its streams, gestures with mouse, trackpad and touch, taps, markers and children, header rules, `asset://` URLs, metrics, the hidden state, polylines, `MapigradeStyleOverlay`, feature queries, feature state, style properties and attribution work as on the other platforms. See the README section "Web" for the download size, server and CORS requirements.
- **BREAKING:** on web, `Mapigrade.isSupported` is true when the package contains the browser modules and the browser has WebGPU or WebGL2. It was always false on web before. If your app relied on it being false on web to leave out the map, check `kIsWeb` as well.
- On web, `Mapigrade.maximumCacheSizeBytes` has no effect, and the map doesn't send `defaultUserAgent`.
- On web, a two-finger scroll on a trackpad zooms the map, as a mouse wheel does, and a drag pans it. On macOS a two-finger scroll pans the map.
- On web, the license registry lists the notices of the browser build of MapLibre Native FFI.
- Known limitation: on a cross-origin isolated page, markers and children are one frame behind the map while the camera moves.
- Known limitation: in Chrome and Firefox a trackpad pinch zooms the map but doesn't turn it, because these browsers don't report the rotation to the page. Safari does, and there a pinch also turns the map.

## 0.2.2-beta.3

- This beta uses the same build of MapLibre Native FFI as 0.2.2-beta.2, which MapLibre didn't publish: FFI commit `6d1a5ed`, which is FFI commit `379b0bb` with mln-rs commit `5674e95`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-6d1a5ed`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-6d1a5ed).
- Fixed a possible cause of a crash on Android when a map was resized, in 0.2.2-beta.2 and earlier.
- Fixed a cause of a map disappearing for one frame on macOS after a resize, or after the page that covered it closed, in 0.2.2-beta.2 and earlier.
- Fixed: over terrain, while the map rendered slowly or the app was busy, `MapigradeFrame.project` and `unproject` could convert as if the ground were at sea level, and markers could be drawn far from their coordinates, in 0.2.2-beta.2 and earlier.
- `MapigradeMap` has the new parameter `defaultUserAgent`. The map sends its value, as given, as the `User-Agent` header of every HTTP request, so that tile providers can identify the application. Without it, the map sends MapLibre's default as before.

  ```dart
  MapigradeMap(
    style: StyleSource.url('https://tiles.example.com/style.json'),
    initialCamera: camera,
    defaultUserAgent: 'ExampleApp/1.2 (+https://example.com/contact)',
  )
  ```

  The map throws an `ArgumentError` for a value that is empty, contains only spaces and tabs, or contains a character other than printable ASCII and tab. The map reads the value when it is created.
- `HttpHeaderRule` accepts the header `User-Agent`, for which it threw an `ArgumentError` before. The value replaces the default `User-Agent` for the requests that the rule matches. A request that a server redirects to another origin has the default `User-Agent`.

## 0.2.2-beta.2

- This beta uses a build of MapLibre Native FFI that MapLibre didn't publish: FFI commit `6d1a5ed`, which is FFI commit `379b0bb` with mln-rs commit `5674e95`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-6d1a5ed`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-6d1a5ed).
- Fixed: on iPhones and iPads with an A9 or A10 chip, such as the iPad (5th generation), maps drew no lines or stayed blank, in 0.2.0 to 0.2.2-beta.1.
- Maps now follow the device's network status: they start no network requests while the device is offline, and retry the waiting ones when it's online again. On Android this needs the permission `android.permission.ACCESS_NETWORK_STATE` in your app's manifest; without it, maps behave as before.
- `onError` can now receive a `MapigradeRenderException` for a GPU error that wasn't reported before, such as one that leaves a map blank.
- The filter of a `symbol` layer can read `["pitch"]` and `["bearing"]`, for example to display labels only while the map is tilted.
- Fixed: icons were sometimes hidden as if they overlapped a nearby icon, when a sprite image has a `content` box.
- Fixed: a `background-pattern` was drawn up to a quarter of a pixel out of place on Android.

## 0.2.2-beta.1

- This beta uses a build of MapLibre Native FFI that MapLibre didn't publish: FFI commit `5c36fd1`, which is the FFI of release 0.202612.2 with mln-rs commit `feb4ad9`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-5c36fd1`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-5c36fd1).
- Fixed: a new map sometimes displayed only the style's background layer for about 1.5 s before it displayed tiles that were in the tile cache, in 0.2.1 and earlier ([#51](https://github.com/greensopinion/mapigrade/issues/51)). It happened to the first map after the device restarted or after the cache had not been read for a while, and the delay increased with the size of the tile cache.
- The first map that writes to an existing tile cache after the update takes longer once, while it adds two indexes to the cache. An earlier version of the package still reads the cache.

## 0.2.1

- `MapigradeStyleOverlay` adds sources, style layers and style images to the loaded style, written as they would appear in a style document. Put it in the `children` of a `MapigradeMap`. For example, draw GeoJSON points as icons with a `symbol` layer, or add a `raster` source and a layer that draws it:

  ```dart
  MapigradeStyleOverlay(
    sources: {'stops': OverlaySource.geoJsonMap(stops)},
    images: const {'stop': OverlayStyleImage(AssetImage('assets/stop.png'))},
    layers: const [
      {
        'id': 'stops-icon',
        'type': 'symbol',
        'source': 'stops',
        'layout': {'icon-image': 'stop'},
      },
    ],
  )
  ```

  The map uses your IDs, so `queryRenderedFeatures`, `setFeatureState` and `MapigradeController.style.layerProperty` take them. An ID must not start with `mapigrade-`. Rebuild the widget to change the overlay: the map gets only what changed. The map adds the overlay again after each style load. `placement` sets where the layers go among the style's layers, as for `MapigradePolylineLayer`.
- `onError` receives a `MapigradeOverlayException` when the map can't add an overlay as given. Its `failure` says why: `idConflict` when the style has one of the IDs, `sourceMissing` when a layer names a source that doesn't exist, `anchorMissing` when the style has no layer with the ID of an `OverlayPlacement.belowLayer`, or `rejected` when MapLibre rejects a source, a layer or an image.
- `MapigradeController.style.setLayerProperty` completes with an `ArgumentError` for a layer of a `MapigradeStyleOverlay` or a `MapigradePolylineLayer`. Change such a layer by rebuilding its widget.
- **BREAKING**: when the style has no layer with the ID of an `OverlayPlacement.belowLayer`, `onError` receives a `MapigradeOverlayException` with the failure `anchorMissing` instead of a `MapigradeLoadException`. When the map can't add the sources or layers of a `MapigradePolylineLayer`, `onError` receives a `MapigradeOverlayException` with the failure `rejected` instead of a `MapigradeRenderException`. If your `onError` handles these failures by type, handle `MapigradeOverlayException`.
- Fixed: an Android release build of an app ended its process when a map became hidden, for example under an opaque route or in an `IndexedStack` child that isn't shown, in 0.2.0. If you added a keep rule for `com.greensopinion.mapigrade.MapSurface` to your app as a workaround, you can remove it.

## 0.2.0

- First stable release. `MapigradeMap` is a map widget with MapLibre's camera and its touch, trackpad, mouse and keyboard gestures. With it:
  - `MapigradeCameraController` moves the camera.
  - `MapigradeMarkers` places widgets at coordinates.
  - `MapigradePolylineLayer` draws polylines among the style's layers.
  - `MapigradeController` queries features, sets feature state, changes the loaded style, and lists the attribution that the style's sources require.
- `package:mapigrade/mapigrade.dart` exports `LatLng`, the coordinate type of the API, from `latlong2`, so an app needs no `latlong2` dependency. If your app also imports another library that declares a `LatLng`, hide one of the two, for example `import 'package:mapigrade/mapigrade.dart' hide LatLng;`.
- A style with a `terrain` property draws 3D terrain.
- A map stops rendering and releases its renderer while it isn't shown: while the app is hidden, under an opaque route, or in an `IndexedStack` child that isn't shown. When it is shown again, it shows its last frame, or nothing after the app was hidden, until it has loaded its tiles again, for at most 2 s.
- Supports Android from API level 29 (apps build from API level 24), iOS 15.0 and macOS 14.3. Apps build for web, but the package draws no map there. `flutter build ios --simulator` fails; use `flutter run` or `flutter test` on a simulator.
- Uses MapLibre Native FFI release 0.202612.2, which draws the map with mln-rs.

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
