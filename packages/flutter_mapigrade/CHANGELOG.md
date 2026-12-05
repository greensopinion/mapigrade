## Unreleased

- Uses MapLibre Native FFI release 0.202612.2, an official MapLibre release, in place of the build of FFI commit `f466a5b` that this repository hosted. Android builds download the FFI's runtime AAR from Maven Central, and iOS and macOS builds download `MaplibreNativeC.xcframework.zip` from the FFI's GitHub release.
- A pinch, a twist and a two-finger pan or tilt start once the fingers have moved more than 8 logical pixels, and the camera follows the fingers from there. Before, they started after about 2 logical pixels.
- `MapigradeController.attribution` lists the attribution that the sources of the loaded style require, as `MapigradeAttribution` entries with a text and a link, and notifies its listeners when it changes. Show it on or next to the map, as the OpenStreetMap licence and most tile providers require.
- A map releases its renderer and display buffers while the app is shown but the map isn't, for example under a pushed page or in an `IndexedStack` child that isn't shown. When the map is shown again, it displays its last frame until it has rendered a new one with its tiles and overlays loaded, or for at most 2 s; labels then fade in. A map under a dialog or another route that isn't opaque keeps rendering.
- Fixed: when the app was shown again, a map displayed frames without its overlays, such as polylines, and without the tiles it hadn't loaded yet, until it had loaded them again, in 0.2.0-beta.6. The map now stays empty until it has loaded them, for at most 2 s.
- iOS and macOS apps no longer need `STRIP_STYLE = non-global`.
- **BREAKING**: macOS release builds fail if the app sets `ARCHS = arm64`. Remove it from `macos/Runner/Configs/AppInfo.xcconfig`.
- **BREAKING**: `flutter build ios --simulator` fails. Use `flutter run` or `flutter test` on a simulator instead. You can remove `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`.
- **BREAKING**: `MapigradeLayer` takes its style as `style`, a `StyleSource`, instead of `styleUrl` or `styleJson`. Replace `styleUrl: url` with `style: StyleSource.url(url)`, and `styleJson: json` with `style: StyleSource.json(json)`.
- **BREAKING**: `MapigradeController.queryRenderedFeatures`, `MapigradeController.queryRenderedFeaturesInRect` and the methods of `MapigradeController.style` complete their `Future` with an `ArgumentError` for an invalid argument, such as a negative radius, instead of throwing it. If you catch the `ArgumentError` with `try`/`catch` around a call that you don't `await`, `await` the call or handle the error on its `Future`.
- **BREAKING**: invalid arguments throw in release and profile builds too, where only debug builds failed an assertion before:
  - `HttpHeaderRule` throws an `ArgumentError` for an invalid header name, for a value with a control character other than horizontal tab, and for a header that MapLibre or the platform manages, such as `Host` or `User-Agent`. Before, the map widget reported the managed header as a `MapigradeCreateException`. The message names the header and doesn't contain its value. If you handled that `MapigradeCreateException`, handle the `ArgumentError` where you create the rule instead.
  - `MapigradePolyline` throws an `ArgumentError` that names the argument for a negative width, for invalid `dashes`, for invalid `gradientStops` or empty `gradientColors`, and for `gradientColors` given together with `dashes`.
  - `MapigradePolylineLayer` throws a `StateError` when it isn't below a `MapigradeLayer`. Before, a release build drew nothing.
  - Giving a `MapigradeController` to a second `MapigradeLayer` while another layer has it makes the second layer throw a `StateError` in the next frame. Moving a controller from one layer to another in one rebuild doesn't throw.
  - `MapigradeLayer` throws an `ArgumentError` for a `LayerAlignment.prediction` whose `lead` isn't greater than 0. `LayerAlignment.prediction` stays `const`.

  Pass valid arguments, and give each controller to one layer at a time.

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
