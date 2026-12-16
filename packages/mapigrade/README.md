<p align="center">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/assets/mapigrade.svg" alt="Mapigrade logo" width="360">
</p>

# mapigrade

`mapigrade` is a Flutter map widget that renders [MapLibre](https://maplibre.org) styles with the GPU into a Flutter `Texture`. It renders through [MapLibre Native FFI](https://github.com/maplibre/maplibre-native-ffi), which uses [mln-rs](https://github.com/maplibre/mln-rs), MapLibre's map renderer written in Rust.

It runs on Android, iOS and macOS, and [in desktop browsers](#web).

## What Mapigrade does

- **The map is part of Flutter's scene.** On Android, iOS and macOS, Flutter draws it with a `Texture` widget, not a platform view. You can place widgets above it, clip it, capture it with `RepaintBoundary.toImage`, and apply effects such as `ColorFiltered` and `ShaderMask` to it.
- **Markers are Flutter widgets that stay on the map while the camera moves.** On a Mac and two iPhones, we measured markers within 0.03 logical pixels of their position in the displayed map frame, in every Flutter frame.
- **It renders MapLibre styles in 3D:** vector tiles, pitch, terrain and 3D buildings. The map draws polylines among the style's layers, for example below the labels and the buildings.
- **It renders at or near the display's refresh rate** on the devices we tested. See the [benchmarks](https://github.com/greensopinion/mapigrade/blob/main/docs/benchmarks.md).
- **One Dart API and one renderer** on Android, iOS, macOS and web.

<p align="center">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/mapigrade/screenshots/pitch-and-markers.jpg" alt="San Francisco Bay at a pitch, with upright pins that scale with distance and wind arrows that lie on the water" width="23%">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/mapigrade/screenshots/terrain.jpg" alt="Vancouver and the North Shore mountains with 3D terrain and pins on the summits" width="23%">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/mapigrade/screenshots/polylines.jpg" alt="Routes through downtown New York at a pitch, drawn below the 3D buildings and the labels" width="23%">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/mapigrade/screenshots/globe.jpg" alt="The map drawn as a globe, with pins at the places of women's cycling races in Kansas, Europe and Abu Dhabi" width="23%">
</p>

<p align="center"><strong><a href="https://greensopinion.github.io/mapigrade/demo/">Try the web demo</a></strong> in desktop Chrome, Safari or Firefox</p>

## Features

- [A map widget](#set-the-style-and-the-initial-camera) that takes a style URL or a style JSON document, including styles and PMTiles files in Flutter assets
- [Camera commands](#move-the-camera): jump, ease, fly and fit to bounds, with pitch, bearing and roll
- [Camera streams](#observe-the-camera)
- [Gestures and taps](#handle-taps-and-configure-gestures) on touch screens, trackpads, mice and keyboards
- [Markers](#add-markers): Flutter widgets at coordinates, upright or on the ground, at an altitude
- [Polylines](#draw-polylines) that the map draws among the style's layers
- [Sources, layers and images](#add-sources-and-layers-to-the-style) that the application adds to the style
- [Feature queries and feature state](#query-and-highlight-features)
- [Style properties](#change-style-properties) that change without a style load
- [Attribution](#show-attribution) of the loaded style
- [HTTP headers](#set-http-headers) for requests to tile servers
- [A tile cache and metrics](#set-the-tile-cache-size-and-read-metrics)

## Getting started

### Requirements

Flutter 3.47.0 or later.

| Platform | Minimum version | Architecture |
| --- | --- | --- |
| Android | API level 29 (apps build from API level 24) | `arm64-v8a`, `armeabi-v7a`, `x86_64` |
| iOS | 15.0 | arm64 (devices, and the simulator on Apple silicon Macs) |
| macOS | 14.3 | arm64 |
| Web | Chrome, Safari and Firefox on the desktop, with WebGPU or WebGL2 | |

We test on physical Android devices with Adreno, Mali, PowerVR and Xclipse GPUs, from Android 10 to 16, and on iPhones and an iPad, the oldest with an A9 processor.

On iOS and macOS the package supports Swift Package Manager only.

### Install

```sh
flutter pub add mapigrade
```

### Platform setup

- **macOS:** in `macos/Runner.xcodeproj`, set the project's deployment target to 14.3 or later. Add the `com.apple.security.network.client` entitlement to `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`. Without it the map can't load styles and tiles.
- **iOS simulator:** build with `flutter run` or `flutter test`.
- **Android:** no setup for `https://` URLs. To load `http://` URLs, allow cleartext traffic to their hosts in the app's [network security configuration](https://developer.android.com/privacy-and-security/security-config).

### A minimal app

```dart
import 'package:flutter/material.dart';
import 'package:mapigrade/mapigrade.dart';

void main() => runApp(const App());

const _vancouver = LatLng(49.2827, -123.1207);

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: MapigradeMap(
        style: StyleSource.url('https://tiles.openfreemap.org/styles/liberty'),
        initialCamera: const MapigradeCamera(
          center: _vancouver,
          zoom: 14,
          pitch: 50,
        ),
        onError: (exception) => debugPrint(exception.message),
        children: [
          MapigradeMarkers(
            markers: const [
              MapigradeMarker(
                coordinate: _vancouver,
                alignment: Alignment.bottomCenter,
                child: Icon(Icons.location_pin, size: 40, color: Colors.red),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
```

`package:mapigrade/mapigrade.dart` is the package's only API. Don't import libraries under `package:mapigrade/src/`, such as `src/integration.dart` and `src/testing.dart`: they aren't API, and they can change in any version. The sections below use two controllers, which the app creates and gives to the map: `MapigradeCameraController` for the camera, and `MapigradeController` for feature queries, feature state, style properties and attribution.

See the [API reference](https://pub.dev/documentation/mapigrade/latest/mapigrade/) for details. Each section below covers one task with an example.

## Set the style and the initial camera

```dart
MapigradeMap(
  style: StyleSource.url('asset://assets/style.json'),
  initialCamera: const MapigradeCamera(center: LatLng(45.83, 6.87), zoom: 11),
  limits: CameraLimits(minZoom: 4, maxPitch: 60),
  onStyleLoaded: () => debugPrint('style loaded'),
)
```

- `StyleSource.url` takes an `https://` URL, or an `asset://<asset key>` URL for a Flutter asset. `StyleSource.json` takes a style document.
- URLs in a style can also refer to Flutter assets, including PMTiles files: `pmtiles://asset://assets/tiles.pmtiles`.
- On web, PMTiles files load only from a server that supports HTTP range requests. The development server of `flutter run` doesn't, so it can fail to load PMTiles assets.
- On Android, exclude PMTiles assets from compression in `android/app/build.gradle.kts`. Otherwise each read decompresses the file from its start:

  ```kotlin
  android {
      androidResources {
          noCompress += "pmtiles"
      }
  }
  ```

- A new `style` loads in the same map and keeps the camera. `onStyleLoaded` is called after each style load.

## Move the camera

```dart
final cameraController = MapigradeCameraController();

// Give it to the map: MapigradeMap(cameraController: cameraController, ...)

final outcome = await cameraController.flyTo(
  const MapigradeCamera(center: LatLng(45.83, 6.87), zoom: 13, pitch: 45),
  duration: const Duration(seconds: 3),
);
```

- `jumpTo`, `easeTo`, `flyTo` and `fitBounds` complete with a `CameraTransitionOutcome` when their transition ends: `completed`, `cancelled` or `replaced`.
- A field that the command's camera leaves null keeps its value. For example, `easeTo(const MapigradeCamera(pitch: 0))` changes only the pitch.
- A command fails with a `StateError` until the map has been built with the controller. Create the controller in a `State`. A controller created in `build` is replaced on each rebuild.

## Observe the camera

```dart
cameraController.rests.listen((camera) => saveLastPosition(camera));
```

- `rests` emits the camera each time it comes to rest.
- `cameraChanges` emits a `CameraChange` for each displayed frame whose camera differs from the previous one. Its `source` states whether a gesture or a command moved the camera.
- `camera` is the camera of the map frame that the last Flutter frame displayed.

## Handle taps and configure gestures

```dart
MapigradeMap(
  style: style,
  initialCamera: camera,
  gestures: const MapigradeGestures(rotate: false, pitch: false),
  onTap: (tap) => debugPrint('${tap.position} ${tap.coordinate}'),
  onLongPress: (tap) => addPinAt(tap.coordinate),
)
```

- A `MapigradeTap` has the `position` relative to the map's top-left corner, and the `coordinate` at that position, which is null above the horizon.
- The map handles pan, zoom, rotation, pitch, glides and keyboard input by default. `MapigradeGestures` turns each of them on or off.
- While double-tap zoom is on, `onTap` is called after the double-tap timeout, when a second tap is ruled out.
- The map takes part in Flutter's gesture arena. A `GestureDetector` in a marker wins a tap on the marker, and in a scrollable, a one-finger drag goes to either the scrollable or the map.

## Add markers

```dart
MapigradeMarkers(
  markers: [
    MapigradeMarker(
      coordinate: const LatLng(45.8326, 6.8652),
      altitude: 0,
      alignment: Alignment.bottomCenter,
      child: GestureDetector(
        onTap: () => showSummitDetails(),
        child: const Icon(Icons.location_pin, size: 40),
      ),
    ),
  ],
)
```

- Place `MapigradeMarkers` in the map's `children`.
- `alignment` names the point of the child that is placed at the coordinate.
- A marker is upright by default. `pitchAlignment: MarkerAlignment.map` lays it on the ground, and `rotationAlignment: MarkerAlignment.map` turns it with the map.
- `altitude` is in meters above the ground that the map draws, terrain included.
- The map keeps the child of every marker mounted, including markers that are off screen. 1,000 markers added about 1 ms to the build time of a Flutter frame in our measurements.
- For a custom child of the map, `MapigradeFrame.of(context)` converts between coordinates and positions with the projection of the displayed frame, and rebuilds the child for each displayed frame.

## Draw polylines

```dart
MapigradeMap(
  style: style,
  initialCamera: camera,
  children: [
    MapigradePolylineLayer(
      polylines: [
        MapigradePolyline(
          points: const [LatLng(49.25, -123.1), LatLng(49.28, -123.12)],
          color: Colors.blue,
          strokeWidth: 6,
          borderStrokeWidth: 2,
          borderColor: Colors.white,
        ),
      ],
    ),
  ],
)
```

- The map draws the polylines among the style's layers, by default below labels and 3D buildings. `OverlayPlacement.belowLayer` and `OverlayPlacement.top` choose another place.
- The polylines are below every Flutter child of the map, such as markers, whatever the position of the polyline layer in `children`.
- The map keeps the polylines across style loads.
- Put polylines that change and polylines that don't in separate polyline layers. A change sends every polyline of its layer to the map again.
- The map doesn't hit test polylines.

## Add sources and layers to the style

```dart
MapigradeMap(
  style: style,
  initialCamera: camera,
  children: [
    MapigradeStyleOverlay(
      sources: {
        'stops': OverlaySource.geoJsonMap(stops, options: {'cluster': true}),
      },
      images: const {
        'stop': OverlayStyleImage(AssetImage('assets/stop.png')),
      },
      layers: const [
        {
          'id': 'stops-icon',
          'type': 'symbol',
          'source': 'stops',
          'layout': {'icon-image': 'stop'},
        },
      ],
    ),
  ],
)
```

- A `MapigradeStyleOverlay` adds sources, style layers and style images to the loaded style, as they would appear in a style document. `OverlaySource.json` takes a source of any type, such as `raster` or `vector`.
- The IDs are the application's: queries, feature state and `MapigradeStyle.layerProperty` take them. They must not start with `mapigrade-`, and two style overlays of one map must not share an ID.
- A layer's `source` names a source of the style overlay, of another style overlay, or of the style.
- `placement` sets where the layers go among the style's layers, as for polylines.
- Rebuild the style overlay to change it. The map gets only what changed: a changed `paint` or `layout` property doesn't replace the layer.
- A GeoJSON source sends its data when the data isn't the identical object that it sent last. Pass a new object for new data.
- The map adds the style overlay again after each style load.
- `onError` receives a `MapigradeOverlayException` when the style has one of the IDs, when a layer names a source that doesn't exist, or when MapLibre rejects a source or a layer.
- Use `MapigradeStyle` to change the layers of the style document, and a style overlay for the layers that the application adds.

## Query and highlight features

```dart
final controller = MapigradeController();

MapigradeMap(
  style: style,
  initialCamera: camera,
  controller: controller,
  onTap: (tap) async {
    final features = await controller.queryRenderedFeatures(tap.position);
    if (features.isEmpty || features.first.id == null) return;
    final feature = features.first;
    controller.setFeatureState(
      sourceId: feature.sourceId,
      sourceLayerId: feature.sourceLayerId,
      id: feature.id,
      state: {'selected': true},
    );
  },
)
```

- `queryRenderedFeatures` returns the features that the displayed map frame draws near a position, those of the topmost style layer first. `queryRenderedFeaturesInRect` queries a rectangle.
- To draw a feature differently, the style reads its feature state with a `["feature-state", "selected"]` expression.
- A feature without an ID can't take feature state. A source's `promoteId` in the style gives features an ID from one of their properties.
- The map keeps feature state across style loads.

## Change style properties

```dart
MapigradeMap(
  style: style,
  initialCamera: camera,
  controller: controller,
  onStyleLoaded: () => controller.style
      .setLayerProperty('hillshade', 'visibility', showHillshade ? 'visible' : 'none'),
)
```

- `controller.style` sets and reads layer properties, root properties such as `terrain` and `sky`, and global-state properties, without a style load.
- Each style load discards the properties that the app set. Set them again from `onStyleLoaded`.
- A call fails with a `MapigradeStyleException` while no style is loaded, and when MapLibre rejects the name or the value. The failure completes the call's `Future`; `onError` isn't called.
- `controller.style` doesn't add sources or layers to the loaded style. Use a [style overlay](#add-sources-and-layers-to-the-style) for that.

## Show attribution

The OpenStreetMap licence and most tile providers require that the app shows their attribution. The package draws no attribution. Show it in the app:

```dart
ValueListenableBuilder(
  valueListenable: controller.attribution,
  builder: (context, entries, _) => Text(entries.map((e) => e.text).join(' · ')),
)
```

- `controller.attribution` has the entries that the sources of the loaded style require. Each `MapigradeAttribution` has a `text` and a `link`, which is null or an `http` or `https` URI.
- The entries change when a style or a source's TileJSON has loaded.

## Set HTTP headers

```dart
MapigradeMap(
  style: StyleSource.url('https://tiles.example.com/style.json'),
  initialCamera: camera,
  httpHeaders: [
    HttpHeaderRule(
      url: 'https://tiles.example.com/**',
      headers: {'X-Access-Key': accessKey},
    ),
  ],
)
```

- A request gets the headers of the first rule whose `url` glob matches the request's complete URL. `*` matches any characters except `/`, and `**` matches any characters.
- Write a glob that matches only the hosts that may receive the headers.
- Requests that the map serves from its cache or from assets get no headers.
- The map reads `httpHeaders` and `defaultUserAgent` when it is created. To change them, give the map a new `key`, which creates a new map.

### Set the User-Agent

```dart
MapigradeMap(
  style: StyleSource.url('https://tiles.example.com/style.json'),
  initialCamera: camera,
  defaultUserAgent: 'ExampleApp/1.2 (+https://example.com/contact)',
)
```

- The map sends `defaultUserAgent`, as given, as the `User-Agent` header of every HTTP request. Without it, the map sends MapLibre's default, which starts with `mln-rs/`.
- Tile providers ask for a value that identifies the application: a product name and version, and a contact in parentheses.
- To send another `User-Agent` to some URLs, add the header `User-Agent` to an `HttpHeaderRule`. It replaces the default for the requests that the rule matches.
- When a server redirects a request to another origin (scheme, host and port), the redirected request gets none of the rule's headers, and has the default `User-Agent`.
- The value must contain a character other than space and tab, and only printable ASCII characters and tabs. Otherwise the map throws an `ArgumentError`.

## Handle errors

- `onError` receives a `MapigradeLoadException` when the style or a resource that the style needs fails to load, a `MapigradeRenderException` when rendering fails, a `MapigradeOverlayException` when the map can't add a polyline layer or a style overlay to the style as given, and a `MapigradeCreateException` when the map can't be created. Without `onError`, the map reports these failures through `FlutterError.reportError`.
- A style call or a query that fails completes its `Future` with a `MapigradeStyleException` or a `MapigradeQueryException`.
- A call on a controller whose map isn't in the tree fails with a `StateError`.
- `Mapigrade.isSupported` is false where the package can't draw a map, for example on Linux, or on web without the browser modules. There the map reports one `MapigradeCreateException`, draws nothing, and builds its children.

## Set the tile cache size and read metrics

```dart
Mapigrade.maximumCacheSizeBytes = 200 * 1024 * 1024;

final metrics = MapigradeMetrics();
// MapigradeMap(metrics: metrics, ...)
final snapshot = metrics.snapshot();
```

- The maps of an app share one tile cache, with a maximum size of 50 MiB by default. Set `maximumCacheSizeBytes` before the app creates a map; it applies to maps created later.
- A `MapigradeMetricsSnapshot` has the cumulative counts of rendered and displayed map frames and the render time. Compute rates from two snapshots.

## Lifecycle and memory

The app calls nothing for any of the following.

- A map sleeps while the app is in the background, and while the map is under an opaque route or in a child of an `IndexedStack` that isn't shown. A sleeping map renders nothing and releases its renderer and its display buffers, except the frame that it displays.
- When a map wakes, it displays the frame from before the sleep, or no frame after the app was in the background, until it has rendered a frame with its tiles loaded, for at most 2 s.
- A camera command sent while the map sleeps takes effect, and the map shows the new camera after it wakes.
- A map releases its resources when its widget is removed from the tree. The controllers have no `dispose`.

## Limit the memory of terrain (experimental)

Each map limits the GPU memory of the layers that it draws over its terrain to 256 MiB. Past the limit, it draws the terrain farthest from the center of the view at a lower resolution, so that terrain looks blurrier. To change the limit, or to remove it with `null`:

```dart
import 'package:mapigrade/experimental.dart';

MapigradeMap(
  experimental: const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null),
  // ...
)
```

- The limit applies to each map on its own.
- The map reads the options when it creates its map. To change them, give it a new `key`.
- `ExperimentalMapOptions` and the library `experimental.dart` can change or be removed in any release. The CHANGELOG marks such a change as experimental, not breaking.

## Web

On web, the map renders into a canvas element of its own, which `MapigradeMap` shows with a platform view, and Flutter draws the map's children and markers above it. The map uses WebGPU where the browser has a WebGPU adapter, except in Safari, and WebGL2 otherwise. We tested in Chrome, Safari and Firefox on a Mac.

- **Browser modules:** versions 1.0.0 and later contain the browser build of MapLibre Native FFI. An app's build downloads nothing more for web.
- **Download size:** when the app creates its first map, the browser downloads the modules of one backend: about 9 MB, or about 3.5 MB with gzip compression.
- **Server:** serve `.wasm` files with the content type `application/wasm`. With another content type, the browser compiles the modules more slowly.
- **Header rules:** the map sends the headers of `HttpHeaderRule`s with each matching request. A server of another origin must allow the headers in its CORS preflight response, and a request with such headers fails when the server redirects it.
- **`User-Agent`:** the map doesn't send `defaultUserAgent`, because the browser sets `User-Agent`. The browser can also replace a `User-Agent` that a header rule sets.
- **Tile cache:** `Mapigrade.maximumCacheSizeBytes` has no effect. The browser's HTTP cache stores the map's downloads.
- **WebGL2 maps:** a browser limits the number of WebGL contexts of a page, for example to 16 in Chrome. Each map with the WebGL2 backend uses one.
- **Trackpad:** a two-finger scroll zooms the map, as a mouse wheel does, a pinch zooms it, and a click-drag pans it. Only in Safari does a pinch also turn the map, because Chrome and Firefox don't report a trackpad's rotation to the page. In every browser, a drag with the right mouse button or with Ctrl held turns and tilts the map.
- **Cross-origin isolated pages:** on such a page, Flutter's skwasm renderer draws on a Web Worker, and children and markers are one frame behind the map while the camera moves.

## Limitations

- No map on Linux or Windows: `Mapigrade.isSupported` is false there. We haven't built an app for Linux or Windows.
- Feature queries cover rendered features at a position or in a rectangle. The package has no query of a source's features.
- On a globe, markers with `pitchAlignment: MarkerAlignment.map` or an `altitude` other than 0 aren't drawn, and markers aren't scaled with perspective.
- On a globe, `MapigradeController.queryRenderedFeatures` and `queryRenderedFeaturesInRect` query a different area than the one the map draws at the given position.
- Markers aren't hidden behind terrain or buildings.
- While the camera moves, a feature query matches labels and icons where MapLibre placed them last, which can differ from where the displayed frame draws them.
- In an add-to-app host on iOS or macOS that loads Flutter from a framework other than the main bundle's `App.framework`, `asset://` URLs fail.

## Android crash reports

The library of MapLibre Native FFI in an Android app, `libmaplibre-native-c.so`, has no symbol table, so crash reports show no names for its functions. After a release build, run this command in the app's directory. It writes a copy of the library with a symbol table:

```sh
dart run mapigrade:android_symbols \
  --library build/app/intermediates/merged_native_libs/release/mergeReleaseNativeLibs/out/lib/arm64-v8a/libmaplibre-native-c.so \
  --output libmaplibre-native-c.named.so
```

Keep the copy with the other debug symbols of the app version. For a frame such as `pc 0000000000a6e3d8 … libmaplibre-native-c.so`, pass the address and the copy to `llvm-symbolizer`, which is in the Android NDK under `toolchains/llvm/prebuilt/<host>/bin/`:

```sh
llvm-symbolizer --obj=libmaplibre-native-c.named.so 0xa6e3d8
```

- The command doesn't change the app's library. It downloads about 22 MB from GitHub.
- It works for `arm64-v8a` only, and gives no file names or line numbers.
- About 2% of the code stays without a name, because several functions have the same code. `llvm-symbolizer` prints `unknown_<address>` for it.
- For an app version that was built with a `mapigrade` version that has another FFI build, run the command with `--archive` and the file `maplibre-native-c-android-arm64.tar.gz` from the GitHub release of that FFI build. The `maplibre_ffi.lock` of that `mapigrade` version has the release's URL in `MAPLIBRE_FFI_ASSETS_URL`.

## Native libraries

The package contains no native libraries of MapLibre Native FFI. The first build on a machine downloads them:

- **Android:** the libraries, about 64 MB, from Maven Central (`org.maplibre.nativeffi:maplibre-native-ffi-runtime-android`) or from a [Mapigrade GitHub release](https://github.com/greensopinion/mapigrade/releases).
- **iOS and macOS:** `MaplibreNativeC.xcframework.zip`, about 57 MB, from a GitHub release of [MapLibre Native FFI](https://github.com/maplibre/maplibre-native-ffi) or of Mapigrade. Swift Package Manager checks it against the checksum that the package states.

Gradle and Swift Package Manager cache the downloads for later builds.

On web, the package contains the browser modules of MapLibre Native FFI as Flutter assets, which only web builds bundle. See [Web](#web).

## Licences and third-party notices

The package is licensed under the BSD 3-Clause License.

The package registers the notices of MapLibre Native FFI and the libraries it includes with Flutter's license registry. An app that shows `showLicensePage` or `LicensePage` lists them without code of its own. An app with its own licence screen must read them from `LicenseRegistry.licenses`. We haven't reviewed whether each licence is acceptable for a given app.

Map data has its own terms. See [Show attribution](#show-attribution).

## More

- [Example app](https://github.com/greensopinion/mapigrade/tree/main/packages/mapigrade/example)
- [Demo app](https://github.com/greensopinion/mapigrade/tree/main/packages/demo), with a flyover over terrain, markers, polylines and feature queries
- [Web demo](https://greensopinion.github.io/mapigrade/demo/), the demo app in desktop Chrome, Safari and Firefox
- [API reference](https://pub.dev/documentation/mapigrade/latest/mapigrade/)
- [CHANGELOG](https://github.com/greensopinion/mapigrade/blob/main/packages/mapigrade/CHANGELOG.md)
- [Issue tracker](https://github.com/greensopinion/mapigrade/issues)
