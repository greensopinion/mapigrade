<p align="center">
  <img src="assets/mapigrade.svg" alt="Mapigrade logo" width="360">
</p>

# Mapigrade

Mapigrade is a Flutter plugin that renders MapLibre maps into a Flutter `Texture` widget, as the base layer of a `flutter_map` map or as a map widget of its own. It renders through [MapLibre Native FFI](https://github.com/maplibre/maplibre-native-ffi), which uses [mln-rs](https://github.com/maplibre/mln-rs), MapLibre's map renderer written in Rust.

Because the map is part of Flutter's scene, it appears in screen captures and Flutter's effects apply to it. Mapigrade also keeps `flutter_map` overlays aligned with the displayed map frame, including while the camera moves.

The usual way to show a native map in Flutter is a platform view, which Flutter composites separately from its own widgets. Depending on the platform and configuration, this causes defects:

- Overlays move relative to the map while the camera moves.
- Captures with `RepaintBoundary.toImage` don't contain the map.
- Effects such as `ColorFiltered` and `ShaderMask` leave the map unchanged.

Mapigrade doesn't use a platform view, so it avoids these defects.

https://github.com/user-attachments/assets/8a97dd3e-6307-4aac-9a1c-eacadac929df

<p align="center"><strong><a href="https://greensopinion.github.io/mapigrade/demo/">Try the web demo</a></strong> in desktop Chrome, Safari or Firefox</p>

## Status

Mapigrade runs on macOS and iOS (arm64), on Android (API level 29 or later, in apps with a `minSdk` of 24 or later; `arm64-v8a`, `armeabi-v7a` and `x86_64`), and on web in desktop Chrome, Safari and Firefox ([packages/mapigrade](packages/mapigrade/README.md#web)).

In 1.x, a minor version, such as 1.1.0, can contain changes that break the API. The CHANGELOG marks each with **BREAKING** and states its migration. To get no such change from `flutter pub upgrade`, constrain the package to one minor version, such as `'>=1.0.0 <1.1.0'`. Mapigrade is used in production on tens of thousands of devices. See [docs/limitations.md](docs/limitations.md) for its limitations.

Use Mapigrade in your app: [packages/flutter_mapigrade](packages/flutter_mapigrade/) or [packages/mapigrade](packages/mapigrade/); see Choosing a package.

Build the demo for Android, iOS or macOS from [packages/demo](packages/demo/).

## Choosing a package

Mapigrade has two packages. Both draw the same map, with the same styles, polylines, feature queries and feature state.

- Use [`flutter_mapigrade`](packages/flutter_mapigrade/) if your app uses `flutter_map`. `MapigradeLayer` is the base layer of a `flutter_map` map: `flutter_map` handles the camera and the gestures, and its layers and plugins draw above the map. The map can't be pitched.
- Use [`mapigrade`](packages/mapigrade/) if your app doesn't use `flutter_map`, or needs a feature that only `MapigradeMap` has: pitch, which shows 3D terrain and 3D buildings; the globe projection; and markers that stay on terrain or float at an altitude. `MapigradeMap` is a map widget of its own, with MapLibre's gestures and camera. You move the camera with jumps, eases and flights, and place widgets on the map with `MapigradeMarkers`.

`flutter_mapigrade` depends on `mapigrade`, so an app that uses both widgets depends on both packages.

Other open-source Flutter packages that display MapLibre maps include [`maplibre_gl`](https://pub.dev/packages/maplibre_gl) and [`maplibre`](https://pub.dev/packages/maplibre).

## Documentation

- Architecture: [docs/architecture.md](docs/architecture.md)
- Limitations: [docs/limitations.md](docs/limitations.md)
- Benchmarks: [docs/benchmarks.md](docs/benchmarks.md)
- Historical documents: [docs/history/](docs/history/)
- Build, tests and measurements: [CONTRIBUTING.md](CONTRIBUTING.md)
- MapLibre Native FFI builds and updates: [docs/ffi-builds.md](docs/ffi-builds.md)

## Repository layout

```
packages/mapigrade/            Flutter plugin: native code, MapigradeMap, map controller, polylines
packages/flutter_mapigrade/    MapigradeLayer, the flutter_map layer
packages/demo/                 demo app
packages/test_harness/         integration tests and benchmarks
docs/                          architecture, benchmarks and limitations
```

The full layout is in [CONTRIBUTING.md](CONTRIBUTING.md).

## Development requirements

Apps that use the plugin don't build MapLibre Native FFI. The plugin uses the prebuilt libraries of the pinned FFI build: an upstream FFI release, or a build that we host in a GitHub release of this repository. On iOS and macOS, Swift Package Manager downloads them. On Android, Gradle gets them from Maven Central for an upstream release, and from the GitHub release for a hosted build. On web it uses the browser modules of the pinned build, which the package contains; in this repository, `scripts/fetch_web_ffi.sh` downloads them, from npm for an upstream release and from the GitHub release for a hosted build. The demo app, the example and the test harness in this repository use the same build. A local FFI build is optional; it is for testing an FFI commit that the pin doesn't name ([docs/ffi-builds.md](docs/ffi-builds.md#local-builds)).

We develop and test on an Apple silicon Mac with macOS 14.3 or later, Xcode 26.6 and Flutter 3.47.5, and for Android, the Android SDK with NDK 30.0.16248370. These are the versions we test with, not minimum versions; other versions may work. The full list, including what an iPhone and an Android device need, and the pinned versions are in [CONTRIBUTING.md](CONTRIBUTING.md).

## Build and run

```sh
# Get the Dart dependencies of the workspace, then run the demo app. The
# first build downloads the pinned MapLibre Native FFI build.
flutter pub get
cd packages/demo
flutter run -d macos
flutter run -d <simulator id>             # iOS simulator (Apple silicon Macs only)
flutter run --release -d <iPhone id>      # iPhone; `flutter devices` lists the ids
flutter run --release -d <Android id>     # Android device or emulator, API level 29 or later
flutter run -d chrome                     # after scripts/fetch_web_ffi.sh at the repository root
```

To work on the plugin, run the test harness instead; see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

The source code is licensed under the BSD 3-Clause License; see [LICENSE](LICENSE). The logo and the other files in [assets/](assets/) are dedicated to the public domain under the Creative Commons CC0 1.0 Universal Public Domain Dedication (CC0 1.0); see [LICENSE-MEDIA](LICENSE-MEDIA).

The plugin registers the notices of MapLibre Native FFI and the third-party code it includes with Flutter's license registry, so `showLicensePage` lists them.
