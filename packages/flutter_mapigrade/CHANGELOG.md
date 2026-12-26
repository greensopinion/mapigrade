## Unreleased

- Fixed: on Android, while the app showed a map and ran Dart code in background isolates, for example with `compute` or `Isolate.run`, the UI could freeze until the background work ended, long enough for Android to report that the app isn't responding.

## 1.0.5

- Fixed: on Android, maps loaded slowly on networks that announce IPv6 but don't deliver it.
- Fixed: after a change to a style with another `glyphs` URL or other font faces, labels that the map already showed kept the previous font, or stayed blank.
- Fixed: while the camera zoomed in over terrain, parts of the map could be transparent.
- A change of the style takes less time, and the first map of an app shows sooner.
- Maps limit the GPU memory of the layers that they draw over terrain to 256 MiB each. Past the limit, terrain far from the center of the view looks blurrier. Before, there was no limit, and on an iPhone a pitched view of terrain could use about 1 GB of graphics memory. To remove the limit, pass `experimental: const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)` to `MapigradeLayer`.
- New experimental library `package:flutter_mapigrade/experimental.dart` with `ExperimentalMapOptions`, which `MapigradeLayer` takes as `experimental`. Its names and fields can change or be removed in any release; the CHANGELOG marks such a change as experimental, not **BREAKING**.

## 1.0.4

- Clarified the API documentation.

## 1.0.3

- On web, PMTiles files load only from a server that supports HTTP range requests. On Android, iOS and macOS, this applies to PMTiles files that the map loads over HTTP. The development server of `flutter run` doesn't support range requests, so it can fail to load PMTiles assets.
- A map renders again after the device or the browser took its GPU device away, for example when iOS rejected the map's GPU work in the background.
- Fixed: in Safari, maps stopped after Safari restarted its networking process.
- Fixed: on macOS, the app could crash when a map was removed or hidden, or when the app was hidden or its window was minimized.
- Uses MapLibre Native FFI [0.202612.3](https://github.com/maplibre/maplibre-native-ffi/releases/tag/v0.202612.3), which MapLibre published. Android builds download it from Maven Central, and iOS and macOS builds from its GitHub release.

## 1.0.2

- Fixed: on Android devices with an Adreno GPU, such as the Galaxy Z Flip8, the app could crash in the graphics driver (`eglSwapBuffers`) while a map with terrain or a hillshade layer changed its size in every frame, as during an animation of the map's height.
- On Android, a map renders more frames while its size changes in every frame.

## 1.0.1

- Fixed: a map could stop rendering for good after a resize. It now reports a `MapigradeRenderException` to `onError` after 5 s and renders again.
- Fixed: on Android, when such a map existed, the app stopped responding while its activity was destroyed, and Android reported an ANR.

## 1.0.0

- Web support: `MapigradeLayer` draws maps in browsers with WebGPU or WebGL2. See the README section "Web".
- `MapigradeLayer.defaultUserAgent` sets the `User-Agent` header.
- Maps make no network requests while the device is offline. On Android, add the permission `ACCESS_NETWORK_STATE` for this.
- `onError` receives a `MapigradeRenderException` for GPU errors that weren't reported before.
- The filter of a `symbol` layer can read `["pitch"]` and `["bearing"]`.
- The first map after the upgrade takes longer once while it adds indexes to the tile cache.
- Fixed in 0.2.1 and earlier:
  - A new map could show only the style's background for about 1.5 s before it showed cached tiles ([#51](https://github.com/greensopinion/mapigrade/issues/51)).
  - On iPhones and iPads with an A9 or A10 chip, maps drew no lines or stayed blank.
  - A possible cause of a crash on Android when a map was resized.
  - On macOS, a map could disappear for one frame after a resize or after a covering page closed.
  - Icons were sometimes hidden when a sprite image has a `content` box.
  - On Android, a `background-pattern` was drawn up to a quarter of a pixel out of place.
- In 1.x, a minor version can contain breaking changes, marked **BREAKING** here. To avoid them, constrain the package to one minor version, such as `'>=1.0.0 <1.1.0'`.
- Uses a build of MapLibre Native FFI that MapLibre didn't publish: FFI commit `6d1a5ed`, which is FFI commit `379b0bb` with mln-rs commit `5674e95`, from this repository's GitHub release [`maplibre-native-ffi-6d1a5ed-2`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-6d1a5ed-2). Android builds download it from there instead of Maven Central.

## 0.2.2-beta.3

- This beta uses the same build of MapLibre Native FFI as 0.2.2-beta.2, which MapLibre didn't publish: FFI commit `6d1a5ed`, which is FFI commit `379b0bb` with mln-rs commit `5674e95`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-6d1a5ed`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-6d1a5ed).
- Fixed a possible cause of a crash on Android when a map was resized, in 0.2.2-beta.2 and earlier.
- Fixed a cause of a map disappearing for one frame on macOS after a resize, or after the page that covered it closed, in 0.2.2-beta.2 and earlier.
- `MapigradeLayer` has the new parameter `defaultUserAgent`. The map sends its value, as given, as the `User-Agent` header of every HTTP request, so that tile providers can identify the application. Without it, the map sends MapLibre's default as before.

  ```dart
  MapigradeLayer(
    style: StyleSource.url('https://tiles.example.com/style.json'),
    defaultUserAgent: 'ExampleApp/1.2 (+https://example.com/contact)',
  )
  ```

  The layer throws an `ArgumentError` for a value that is empty, contains only spaces and tabs, or contains a character other than printable ASCII and tab. The layer reads the value when it creates its map.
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

- `MapigradeStyleOverlay` adds sources, style layers and style images to the loaded style, written as they would appear in a style document. Put it in the `children` of a `MapigradeLayer`. For example, draw GeoJSON points as icons with a `symbol` layer, or add a `raster` source and a layer that draws it:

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

- Depends on the new package [`mapigrade`](https://pub.dev/packages/mapigrade), with the same version. `package:flutter_mapigrade/flutter_mapigrade.dart` exports the types that the two packages share, so it is still the only import you need.
- Uses MapLibre Native FFI release 0.202612.2, which draws the map with mln-rs instead of MapLibre Native. Rendering details such as anti-aliasing can differ from 0.1.0, and your app's license page lists other components.
- `MapigradeController.style` changes the loaded style without reloading it, for example to show or hide a style layer or to change its paint properties.
- `MapigradeController.attribution` lists the attribution that the style's sources require. Show it on or next to the map.
- A map stops rendering and releases its renderer while it isn't shown: while the app is hidden, under an opaque route, or in an `IndexedStack` child that isn't shown. When it is shown again, it shows its last frame, or nothing after the app was hidden, until it has loaded its tiles again, for at most 2 s.
- iOS and macOS apps no longer need `STRIP_STYLE = non-global`.
- Fixed: on Android, resizing a map several times in quick succession reported `LayerRenderException: eglCreateWindowSurface failed`, in 0.1.0.
- **BREAKING**: these types are renamed:

  | 0.1.0 | 0.2.0 |
  | --- | --- |
  | `LayerController` | `MapigradeController` |
  | `LayerException` | `MapigradeException` |
  | `LayerCreateException` | `MapigradeCreateException` |
  | `LayerLoadException` | `MapigradeLoadException` |
  | `LayerQueryException` | `MapigradeQueryException` |
  | `LayerRenderException` | `MapigradeRenderException` |
  | `LayerMetrics` | `MapigradeMetrics` |
  | `LayerMetricsSnapshot` | `MapigradeMetricsSnapshot` |
  | `LayerPlacement` | `OverlayPlacement` |

- **BREAKING**: `MapigradeLayer` takes its style as `style` instead of `styleUrl` or `styleJson`. Replace `styleUrl: url` with `style: StyleSource.url(url)`, and `styleJson: json` with `style: StyleSource.json(json)`.
- **BREAKING**: invalid arguments throw in every build mode, where only debug builds failed an assertion before. `HttpHeaderRule`, `MapigradePolyline` and `LayerAlignment.prediction`'s `lead` throw an `ArgumentError`. A `MapigradePolylineLayer` that isn't below a `MapigradeLayer`, and a `MapigradeController` that two layers have at once, throw a `StateError`. `HttpHeaderRule` throws for the headers that the layer reported as a `LayerCreateException` before.
- **BREAKING**: `MapigradeController.queryRenderedFeatures` and `queryRenderedFeaturesInRect` complete their `Future` with an `ArgumentError` for an invalid argument instead of throwing it. Handle the error on the `Future`.
- **BREAKING**: macOS release builds fail if the app sets `ARCHS = arm64`, and `flutter build ios --simulator` fails. Remove `ARCHS = arm64` from `macos/Runner/Configs/AppInfo.xcconfig`, and build for a simulator with `flutter run` or `flutter test`. You can remove `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.

## 0.2.0-beta.6

- Maps release their renderer and display buffers while the app is hidden. On iOS, with one full-screen map, this reduced the app's dirty shared memory in the background from 82 MB to 33 MB. A map keeps its state, but loads its tiles again when the app is shown, so it is empty for a moment.

## 0.2.0-beta.5

- This beta uses the same build of MapLibre Native FFI as 0.2.0-beta.4, which MapLibre didn't publish: FFI commit `f466a5b`, with mln-rs commit `443145e`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-f466a5b`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-f466a5b).
- Fixed: iOS builds failed with "'libproc.h' file not found" in 0.2.0-beta.4.

## 0.2.0-beta.4

- This beta uses a build of MapLibre Native FFI that MapLibre didn't publish: FFI commit `f466a5b` on `main`, with mln-rs commit `443145e`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-f466a5b`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-f466a5b).
- **BREAKING**: a color that `MapigradeController.style.rootProperty` or `layerProperty` reads back has another form: a color set as `"#ff0000"` reads back as the string `"rgba(255,0,0,1)"` instead of the list `["rgba", 255, 0, 0, 1]`. If your code compares or parses a color that it read back, change it to the new form, or keep the value that you set.
- Fixed: `MapigradeController.style.layerProperty` returned null for a layer's `visibility` in 0.2.0-beta.3.

## 0.2.0-beta.3

- This beta uses the same build of MapLibre Native FFI as 0.2.0-beta.2, which MapLibre didn't publish: FFI commit `769990a`, with mln-rs commit `34f4215`. The Android, iOS and macOS builds download it from this repository's GitHub release [`maplibre-native-ffi-769990a`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-769990a).
- Change the loaded style of a `MapigradeLayer` without reloading it, through the `style` of the layer's `MapigradeController`: for example, show or hide a style layer, or change its paint properties or `filter`. Each style load discards these changes, so make them again in `onStyleLoaded`. See `mapigrade`'s CHANGELOG for details. The package exports the new types `MapigradeStyle`, `MapigradeStyleException` and `MapigradeStyleFailure`.
- Fixed: a font that fails to load, for example because the style's glyph server doesn't have it, is reported to `onError` again, as a `MapigradeLoadException` that names the font. 0.2.0-beta.2 didn't report it.

## 0.2.0-beta.2

- Supports Android again, with the version of `mapigrade` that has the same version number. The map is drawn by mln-rs, the Rust port of MapLibre Native, at commit `34f4215`, through MapLibre Native FFI at commit `769990a`: FFI `main` at `06a6848`, with mln-rs moved to `34f4215`. No FFI release contains them yet. mln-rs `34f4215` formats numbers without ICU's C library, which App Store Connect doesn't accept in iOS apps (maplibre/mln-rs#1181). The Android, iOS and macOS builds download a build of that commit from this repository's GitHub release [`maplibre-native-ffi-769990a`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-769990a), which MapLibre didn't publish.

## 0.2.0-beta.1

- This beta supports iOS and macOS only: it uses a version of MapLibre Native FFI that has no release yet, and Android builds need the FFI's release from Maven Central. On Android, apps build and run, and `MapigradeLayer.isSupported` is false. For Android, use 0.1.0.
- **BREAKING**: these types are renamed, without aliases for the old names:

  | 0.1.0 | Now |
  | --- | --- |
  | `LayerController` | `MapigradeController` |
  | `LayerException` | `MapigradeException` |
  | `LayerCreateException` | `MapigradeCreateException` |
  | `LayerLoadException` | `MapigradeLoadException` |
  | `LayerQueryException` | `MapigradeQueryException` |
  | `LayerRenderException` | `MapigradeRenderException` |
  | `LayerMetrics` | `MapigradeMetrics` |
  | `LayerMetricsSnapshot` | `MapigradeMetricsSnapshot` |
  | `LayerPlacement` | `OverlayPlacement` |

- `flutter_mapigrade` depends on the new package [`mapigrade`](https://pub.dev/packages/mapigrade), which contains the types above, and exports them: `package:flutter_mapigrade/flutter_mapigrade.dart` is still the only import you need.
- The map is drawn by mln-rs, the Rust port of MapLibre Native, through MapLibre Native FFI at commit `4371ff6`, which no FFI release contains yet. The iOS and macOS builds download a build of that commit from this repository's GitHub release [`maplibre-native-ffi-4371ff6`](https://github.com/greensopinion/mapigrade/releases/tag/maplibre-native-ffi-4371ff6). Rendering details such as anti-aliasing can differ from 0.1.0.
- Your app's license page lists `mapigrade`, mln-rs, the Rust standard library and the Rust crates of the app's platform, in place of MapLibre Native, ICU, FastPFOR, nunicode, PMTiles and the Android NDK C++ runtime.
- `MapigradeLayer.isSupported` and `MapigradeLayer.maximumCacheSizeBytes` are the same settings as `Mapigrade.isSupported` and `Mapigrade.maximumCacheSizeBytes` in `mapigrade`: setting the cache size through either class sets it for both.

## 0.1.0

- Updated MapLibre Native FFI to 0.202610.3.
- Breaking change on Android: the map sends HTTP requests through the platform's HTTP client, which applies the app's network security configuration. Android blocks cleartext HTTP by default, so a style URL or a URL in a style that starts with `http://` needs the app to allow cleartext traffic to its host. `https://` and `asset://` URLs work as before.
- The Android license entries for Kotlin and rustls-platform-verifier are removed, because the FFI's Android library no longer contains that code.
- Disposing a map no longer blocks the platform thread while the map thread stops. On Android this blocking caused an ANR.

## 0.0.4

- Added `MapigradePolylineLayer`, which an application places in the `children` of `MapigradeLayer`, and `MapigradePolyline`. The map draws the polylines among the style's own layers, by default below the labels, and keeps them across style loads. `LayerPlacement` places them below the labels, below a named style layer, or above all style layers.

## 0.0.3

- Lowered the plugin's Android `minSdk` from 29 to 24, so that apps with Flutter's default `minSdk` build without an override. The map still needs API level 29; below it `MapigradeLayer.isSupported` is false.
- Added `LayerController`, which `MapigradeLayer` takes as `controller`, to query the features that the map renders at a point or in a rectangle (`QueriedFeature`), and to set and remove their feature state, for example to identify and highlight the feature the user tapped.

## 0.0.2

- Lowered the minimum iOS version from 15.5 to 15.0.
- Updated MapLibre Native FFI to 0.202610.2.

## 0.0.1

Initial release. `MapigradeLayer` displays a MapLibre Native map as the base layer of a `flutter_map` map.

Supported platforms: Android API level 29 (`arm64-v8a`, `armeabi-v7a` and `x86_64`), iOS 15.5 (arm64) and macOS 14.3 (arm64).
