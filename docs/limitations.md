# Limitations

## Platforms and builds

- **Platforms:** Mapigrade runs on macOS 14.3 or later, iOS 15.0 or later, Android 10 (API level 29) or later, and on web in the desktop versions of Chrome, Safari and Firefox with WebGPU or WebGL2. Android apps can have a `minSdk` of 24, but show no map below API level 29. On web, versions 1.0.0 and later show a map. There is no map on Linux or Windows. Our tests run web only in desktop browsers.
- **iOS and macOS builds:** the plugin supports only Swift Package Manager, not CocoaPods.
- **Internal errors in MapLibre:** on Android, iOS and macOS, a Rust panic in MapLibre Native FFI ends the app's process. The map can't report it to `onError`; the crash report shows it.
- **iOS simulator:** the simulator works only on Apple-silicon Macs, with `flutter run` and `flutter test`. `flutter build ios --simulator` fails.
- **Add-to-app hosts:** in a host on iOS or macOS that loads Flutter from a framework other than the main bundle's `App.framework`, `asset://` URLs fail.

## Map features

- PMTiles files load over HTTP only from a server that supports range requests. On web, this includes PMTiles files in Flutter assets, and the development server of `flutter run` doesn't support range requests.
- On a globe, markers with `pitchAlignment: MarkerAlignment.map` or an `altitude` other than 0 aren't drawn, and markers aren't scaled with perspective.
- On a globe, `MapigradeController.queryRenderedFeatures` and `queryRenderedFeaturesInRect` query a different area than the one the map draws at the given position.
- Markers aren't hidden behind terrain or buildings.
- Feature queries cover rendered features at a position or in a rectangle. The package has no query of a source's features.
- While the camera moves, a feature query matches labels and icons where MapLibre placed them last, which can differ from where the displayed frame draws them.

## The flutter_map layer

These apply to `MapigradeLayer` of the `flutter_mapigrade` package.

- No pitch: the layer takes the center, the zoom and the rotation of the `flutter_map` camera. For a map with pitch and 3D terrain, use `MapigradeMap` of the `mapigrade` package, without `flutter_map`.
- No globe: with a style whose `projection` is `globe` or `vertical-perspective`, the map draws a globe, but `flutter_map` and the layer's children use a flat map, so they don't line up with it. Use `MapigradeMap` of the `mapigrade` package for a globe.
- The map and the layer's children follow a gesture about one Flutter frame behind the `flutter_map` camera.
