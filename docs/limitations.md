# Limitations

## Platforms and builds

- **Platforms:** Mapigrade runs on macOS 14.3 or later, iOS 15.0 or later, Android 10 (API level 29) or later, and on web in the desktop versions of Chrome, Safari and Firefox with WebGPU or WebGL2. Android apps can have a `minSdk` of 24, but show no map below API level 29. On web, only versions whose CHANGELOG states that they contain the browser modules show a map. There is no map on Linux or Windows, or in mobile browsers.
- **iOS and macOS builds:** the plugin supports only Swift Package Manager, not CocoaPods.
- **iOS simulator:** the simulator works only on Apple-silicon Macs, with `flutter run` and `flutter test`. `flutter build ios --simulator` fails.

## Map features

- The map doesn't support the globe.
- Markers aren't hidden behind terrain or buildings.
