# Limitations

## Platforms and builds

- **Platforms:** Mapigrade runs on macOS 14.3 or later, iOS 15.0 or later, Android 10 (API level 29) or later, and on web in the desktop versions of Chrome, Safari and Firefox with WebGPU or WebGL2. Android apps can have a `minSdk` of 24, but show no map below API level 29. On web, versions 1.0.0 and later show a map, except a version whose CHANGELOG states that it has no map on web. There is no map on Linux or Windows. Our tests run web only in desktop browsers.
- **iOS and macOS builds:** the plugin supports only Swift Package Manager, not CocoaPods.
- **iOS simulator:** the simulator works only on Apple-silicon Macs, with `flutter run` and `flutter test`. `flutter build ios --simulator` fails.

## Map features

- On a globe, markers with `pitchAlignment: MarkerAlignment.map` or an `altitude` other than 0 aren't drawn, and markers aren't scaled with perspective.
- On a globe, `MapigradeController.queryRenderedFeatures` and `queryRenderedFeaturesInRect` query a different area than the one the map draws at the given position.
- Markers aren't hidden behind terrain or buildings.
