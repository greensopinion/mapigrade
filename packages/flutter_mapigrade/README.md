<p align="center">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/assets/mapigrade.svg" alt="Mapigrade logo" width="360">
</p>

# flutter_mapigrade

`flutter_mapigrade` is a layer for [`flutter_map`](https://pub.dev/packages/flutter_map) that renders [MapLibre](https://maplibre.org) styles with the GPU into a Flutter `Texture`. It renders through [MapLibre Native FFI](https://github.com/maplibre/maplibre-native-ffi), which uses [mln-rs](https://github.com/maplibre/mln-rs), MapLibre's map renderer written in Rust.

It runs on Android, iOS and macOS, and [in desktop browsers](#web).

## What Mapigrade does

- **It is a `flutter_map` layer.** The camera, the gestures and the other layers are `flutter_map`'s. An app that uses `flutter_map` replaces its `TileLayer` and keeps the rest.
- **The map is part of Flutter's scene.** On Android, iOS and macOS, Flutter draws it with a `Texture` widget, not a platform view. You can place widgets above it, clip it, capture it with `RepaintBoundary.toImage`, and apply effects such as `ColorFiltered` and `ShaderMask` to it.
- **`flutter_map` layers stay on the map while the camera moves.** The layer draws its children at the camera of the map frame that it displays. On a Mac and two iPhones, we measured an error of 0 logical pixels in every Flutter frame.
- **It renders MapLibre styles from vector tiles.** The map draws polylines among the style's layers, for example below the labels.
- **It renders at or near the display's refresh rate** on the devices we tested. See the [benchmarks](https://github.com/greensopinion/mapigrade/blob/main/docs/benchmarks.md).
- **One Dart API and one renderer** on Android, iOS, macOS and web.

<p align="center">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/flutter_mapigrade/screenshots/flyover.jpg" alt="Nice with the route of a stage of the Tour de France Femmes and its pins above the map" width="30%">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/flutter_mapigrade/screenshots/layer-polylines.jpg" alt="Routes through downtown New York, drawn in the map below the labels" width="30%">
  <img src="https://raw.githubusercontent.com/greensopinion/mapigrade/main/packages/flutter_mapigrade/screenshots/inspect.jpg" alt="The old town of Nice with a highlighted feature and its properties" width="30%">
</p>

<p align="center"><strong><a href="https://greensopinion.github.io/mapigrade/demo/">Try the web demo</a></strong> in desktop Chrome, Safari or Firefox</p>

## Features

- [A base layer](#place-the-layer-and-its-overlays) that takes a style URL or a style JSON document, including styles and PMTiles files in Flutter assets
- [Overlay layers](#place-the-layer-and-its-overlays) that stay aligned with the map
- [Polylines](#draw-polylines) that the map draws among the style's layers
- [Sources, layers and images](#add-sources-and-layers-to-the-style) that the application adds to the style
- [Feature queries and feature state](#query-and-highlight-features)
- [Style properties](#change-style-properties) that change without a style load
- [Attribution](#show-attribution) of the loaded style
- [HTTP headers](#set-http-headers) for requests to tile servers
- [Another layer](#use-another-layer-where-the-map-isnt-supported) where the map isn't supported, such as on Linux
- [A tile cache and metrics](#set-the-tile-cache-size-and-read-metrics)

## Getting started

### Requirements

Flutter 3.47.0 or later, and `flutter_map` 8.3.2 or later.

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
flutter pub add flutter_mapigrade flutter_map latlong2
```

The package depends on [`mapigrade`](https://pub.dev/packages/mapigrade), which contains the native code and the types that the layer shares with it, such as `MapigradeController` and `MapigradePolyline`. `flutter_mapigrade` exports these types, so an app imports only `package:flutter_mapigrade/flutter_mapigrade.dart`. Both packages always have the same version.

### Platform setup

- **macOS:** in `macos/Runner.xcodeproj`, set the project's deployment target to 14.3 or later. Add the `com.apple.security.network.client` entitlement to `macos/Runner/DebugProfile.entitlements` and `macos/Runner/Release.entitlements`. Without it the map can't load styles and tiles.
- **iOS simulator:** build with `flutter run` or `flutter test`.
- **Android:** no setup for `https://` URLs. To load `http://` URLs, allow cleartext traffic to their hosts in the app's [network security configuration](https://developer.android.com/privacy-and-security/security-config).

### A minimal app

```dart
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_mapigrade/flutter_mapigrade.dart';
import 'package:latlong2/latlong.dart';

void main() => runApp(const App());

const _vancouver = LatLng(49.2827, -123.1207);

class App extends StatelessWidget {
  const App({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      body: FlutterMap(
        options: const MapOptions(initialCenter: _vancouver, initialZoom: 12),
        children: [
          MapigradeLayer(
            style: StyleSource.url('https://tiles.openfreemap.org/styles/liberty'),
            onError: (exception) => debugPrint(exception.message),
            children: const [
              MarkerLayer(
                markers: [
                  Marker(
                    point: _vancouver,
                    alignment: Alignment.topCenter,
                    child: Icon(Icons.location_pin, size: 40, color: Colors.red),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
```

`package:flutter_mapigrade/flutter_mapigrade.dart` is the package's only API. The camera is `flutter_map`'s: set it with `MapOptions` and move it with a `MapController`. Some sections below use a `MapigradeController`, which the app creates and gives to the layer, for feature queries, feature state, style properties and attribution.

See the [API reference](https://pub.dev/documentation/flutter_mapigrade/latest/flutter_mapigrade/) for details. Each section below covers one task with an example.

## Place the layer and its overlays

```dart
FlutterMap(
  options: const MapOptions(initialCenter: LatLng(49.25, -123.1)),
  children: [
    MapigradeLayer(
      style: StyleSource.url('asset://assets/style.json'),
      children: [
        MarkerLayer(markers: markers),
        PolylineLayer(polylines: polylines),
      ],
    ),
    const Scalebar(),
  ],
)
```

- Place `MapigradeLayer` first among the children of the `FlutterMap`.
- Place the layers that move with the map, such as a `MarkerLayer` or a `PolylineLayer`, in the `children` of the `MapigradeLayer`. A layer placed after the `MapigradeLayer` among the `FlutterMap` children moves relative to the map while the camera moves.
- Place the widgets that don't move with the map, such as zoom buttons or a scale bar, after the `MapigradeLayer` among the `FlutterMap` children. Place a widget that changes the camera, or that reads it to decide what to do, there too.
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

- A new `style` loads in the same map. `onStyleLoaded` is called after each style load. For a style URL it can be called twice, once for the cached copy and once for the network response.

## Draw polylines

```dart
MapigradeLayer(
  style: style,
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
    MarkerLayer(markers: markers),
  ],
)
```

- The map draws the polylines of a `MapigradePolylineLayer` among the style's layers, by default below labels and 3D buildings. `OverlayPlacement.belowLayer` and `OverlayPlacement.top` choose another place. `flutter_map`'s `PolylineLayer` draws its polylines above the map, where a route covers the labels.
- The polylines are below every Flutter child of the layer, such as markers, whatever the position of the polyline layer in `children`.
- The map keeps the polylines across style loads.
- Put polylines that change and polylines that don't in separate polyline layers. A change sends every polyline of its layer to the map again.

Use `flutter_map`'s `PolylineLayer` in the layer's `children` when the polylines must be above the map, or when the app needs one of these:

- hit testing of polylines, because the map doesn't hit test them;
- culling and simplification parameters;
- `PatternFit`, which scales a pattern to fit the line. MapLibre repeats the pattern as given and restarts it where a line crosses a tile boundary;
- a gradient in a straight screen direction from the first point to the last. A gradient of `MapigradePolyline` runs along the line;
- translucent polylines that overlap without getting darker.

To switch from `PolylineLayer` and `Polyline`, change the class names to `MapigradePolylineLayer` and `MapigradePolyline`. The properties that `Polyline` also has keep its names, types and defaults, with these differences:

- Replace `pattern` with `dashes`. `StrokePattern.dashed` takes lengths in logical pixels, and `dashes` takes multiples of the line's width, so divide each length by the width. In place of `StrokePattern.dotted`, give a dash of length 0 with a round `strokeCap`.
- Replace `colorsStop` with `gradientStops`, and check each gradient.

## Add sources and layers to the style

```dart
MapigradeLayer(
  style: style,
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

FlutterMap(
  options: MapOptions(
    onTap: (position, _) async {
      final features = await controller.queryRenderedFeatures(position.relative!);
      if (features.isEmpty || features.first.id == null) return;
      final feature = features.first;
      controller.setFeatureState(
        sourceId: feature.sourceId,
        sourceLayerId: feature.sourceLayerId,
        id: feature.id,
        state: {'selected': true},
      );
    },
  ),
  children: [
    MapigradeLayer(style: style, controller: controller),
  ],
)
```

- `queryRenderedFeatures` returns the features that the displayed map frame draws near a position, those of the topmost style layer first. Features of `fill-extrusion` layers come nearest the camera first among themselves. `queryRenderedFeaturesInRect` queries a rectangle.
- The results don't name the style layer that drew a feature. To tell layers apart, query once per group of `layerIds`.
- To draw a feature differently, the style reads its feature state with a `["feature-state", "selected"]` expression.
- A feature without an ID can't take feature state. A source's `promoteId` in the style gives features an ID from one of their properties.
- The map keeps feature state across style loads.
- A call fails with a `StateError` until the layer has been built with the controller. Create the controller in a `State`. A controller created in `build` is replaced on each rebuild.

## Change style properties

```dart
MapigradeLayer(
  style: style,
  controller: controller,
  onStyleLoaded: () => controller.style
      .setLayerProperty('hillshade', 'visibility', showHillshade ? 'visible' : 'none'),
)
```

- `controller.style` sets and reads layer properties, root properties such as `sky`, and global-state properties, without a style load.
- Each style load discards the properties that the app set. Set them again from `onStyleLoaded`.
- A call fails with a `MapigradeStyleException` while no style is loaded, and when MapLibre rejects the name or the value. The failure completes the call's `Future`; `onError` isn't called.
- `controller.style` doesn't add sources or layers to the loaded style. Use a [style overlay](#add-sources-and-layers-to-the-style) for that.

## Show attribution

The OpenStreetMap licence and most tile providers require that the app shows their attribution. The package draws no attribution. Show it in the app, for example with `flutter_map`'s `RichAttributionWidget` after the layer among the `FlutterMap` children, and open the links with [`url_launcher`](https://pub.dev/packages/url_launcher):

```dart
ValueListenableBuilder(
  valueListenable: controller.attribution,
  builder: (context, entries, _) => RichAttributionWidget(
    attributions: [
      for (final entry in entries)
        TextSourceAttribution(
          entry.text,
          prependCopyright: false,
          onTap: switch (entry.link) {
            final link? => () => launchUrl(link),
            null => null,
          },
        ),
    ],
  ),
)
```

- `controller.attribution` has the entries that the sources of the loaded style require. Each `MapigradeAttribution` has a `text` and a `link`, which is null or an `http` or `https` URI.
- The entries change when a style or a source's TileJSON has loaded.

## Set HTTP headers

```dart
MapigradeLayer(
  style: StyleSource.url('https://tiles.example.com/style.json'),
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
- The layer reads `httpHeaders` and `defaultUserAgent` when it creates its map. To change them, give the layer a new `key`, which creates a new map.

### Set the User-Agent

```dart
MapigradeLayer(
  style: StyleSource.url('https://tiles.example.com/style.json'),
  defaultUserAgent: 'ExampleApp/1.2 (+https://example.com/contact)',
)
```

- The map sends `defaultUserAgent`, as given, as the `User-Agent` header of every HTTP request. Without it, the map sends MapLibre's default, which starts with `mln-rs/`.
- Tile providers ask for a value that identifies the application: a product name and version, and a contact in parentheses.
- To send another `User-Agent` to some URLs, add the header `User-Agent` to an `HttpHeaderRule`. It replaces the default for the requests that the rule matches.
- When a server redirects a request to another origin (scheme, host and port), the redirected request gets none of the rule's headers, and has the default `User-Agent`.
- The value must contain a character other than space and tab, and only printable ASCII characters and tabs. Otherwise the layer throws an `ArgumentError`.

## Use another layer where the map isn't supported

```dart
FlutterMap(
  options: const MapOptions(initialCenter: LatLng(49.25, -123.1)),
  children: [
    if (MapigradeLayer.isSupported)
      MapigradeLayer(style: style)
    else
      TileLayer(
        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
        userAgentPackageName: 'com.example.app',
      ),
  ],
)
```

- `MapigradeLayer.isSupported` is false on web without the browser modules (see [Web](#web)), on Android below API level 29, and on an Android device with none of the supported ABIs, such as a 32-bit `x86` device.
- An app for web builds with the package, compiled to JavaScript or to WebAssembly.
- Where `isSupported` is false, a `MapigradeLayer` reports one `MapigradeCreateException` and draws nothing.

## Handle errors

- `onError` receives a `MapigradeLoadException` when the style or a resource that the style needs fails to load, a `MapigradeRenderException` when rendering fails, a `MapigradeOverlayException` when the map can't add a polyline layer or a style overlay to the style as given, and a `MapigradeCreateException` when the map can't be created. Without `onError`, the layer reports these failures through `FlutterError.reportError`.
- A style call or a query that fails completes its `Future` with a `MapigradeStyleException` or a `MapigradeQueryException`.
- A call on a controller whose layer isn't in the tree fails with a `StateError`.

## Set the tile cache size and read metrics

```dart
MapigradeLayer.maximumCacheSizeBytes = 200 * 1024 * 1024;

final metrics = MapigradeMetrics();
// MapigradeLayer(metrics: metrics, ...)
final snapshot = metrics.snapshot();
```

- The maps of an app share one tile cache, with a maximum size of 50 MiB by default. Set `maximumCacheSizeBytes` before the app creates a map; it applies to maps created later.
- A `MapigradeMetricsSnapshot` has the cumulative counts of rendered and displayed map frames and the render time. Compute rates from two snapshots.

## Lifecycle and memory

The app calls nothing for any of the following.

- A map sleeps while the app is in the background, and while the map is under an opaque route or in a child of an `IndexedStack` that isn't shown. A sleeping map renders nothing and releases its renderer and its display buffers, except the frame that it displays.
- When a map wakes, it displays the frame from before the sleep, or no frame after the app was in the background, until it has rendered a frame with its tiles loaded, for at most 2 s.
- A map releases its resources when its layer is removed from the tree. The controller has no `dispose`.

## Limit the memory of terrain (experimental)

Each map limits the GPU memory of the layers that it draws over its terrain to 256 MiB. Past the limit, it draws the terrain farthest from the center of the view at a lower resolution, so that terrain looks blurrier. To change the limit, or to remove it with `null`:

```dart
import 'package:flutter_mapigrade/experimental.dart';

MapigradeLayer(
  experimental: const ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null),
  // ...
)
```

- The limit applies to each map on its own.
- The layer reads the options when it creates its map. To change them, give it a new `key`.
- `ExperimentalMapOptions` and the library `experimental.dart` can change or be removed in any release. The CHANGELOG marks such a change as experimental, not breaking.

## Web

On web, the map renders into a canvas element of its own, which the layer shows with a platform view, and Flutter draws the layer's children and the layers after it above the map. The browsers, the browser modules of MapLibre Native FFI, the download size, the server and CORS requirements and the differences of header rules, `User-Agent` and the tile cache are those of the `mapigrade` package; see the section "Web" of its [README](https://pub.dev/packages/mapigrade#web). We tested the layer in Chrome on a Mac.

## Limitations

- No pitch: the layer takes the center, the zoom and the rotation of the `flutter_map` camera. For a map with pitch and 3D terrain, use `MapigradeMap` of the [`mapigrade`](https://pub.dev/packages/mapigrade) package, without `flutter_map`.
- No globe: with a style whose `projection` is `globe` or `vertical-perspective`, the map draws a globe, but `flutter_map` and the layer's children use a flat map, so they don't line up with it. Use `MapigradeMap` of the `mapigrade` package for a globe.
- The map and the layer's children follow a gesture about one Flutter frame behind the `flutter_map` camera.
- No map on Linux or Windows: `MapigradeLayer.isSupported` is false there. We haven't built an app for Linux or Windows.
- Feature queries cover rendered features at a position or in a rectangle. The package has no query of a source's features.
- While the camera moves, a feature query matches labels and icons where MapLibre placed them last, which can differ from where the displayed frame draws them.
- In an add-to-app host on iOS or macOS that loads Flutter from a framework other than the main bundle's `App.framework`, `asset://` URLs fail.

## Native libraries

Neither package contains the native libraries of MapLibre Native FFI. The first build on a machine downloads them:

- **Android:** the libraries, about 64 MB, from Maven Central (`org.maplibre.nativeffi:maplibre-native-ffi-runtime-android`) or from a [Mapigrade GitHub release](https://github.com/greensopinion/mapigrade/releases).
- **iOS and macOS:** `MaplibreNativeC.xcframework.zip`, about 57 MB, from a GitHub release of [MapLibre Native FFI](https://github.com/maplibre/maplibre-native-ffi) or of Mapigrade. Swift Package Manager checks it against the checksum that the package states.

Gradle and Swift Package Manager cache the downloads for later builds.

## Licences and third-party notices

The package is licensed under the BSD 3-Clause License.

`mapigrade` registers the notices of MapLibre Native FFI and the libraries it includes with Flutter's license registry. An app that shows `showLicensePage` or `LicensePage` lists them without code of its own. An app with its own licence screen must read them from `LicenseRegistry.licenses`. We haven't reviewed whether each licence is acceptable for a given app.

Map data has its own terms. See [Show attribution](#show-attribution).

## More

- [Example app](https://github.com/greensopinion/mapigrade/tree/main/packages/flutter_mapigrade/example)
- [Demo app](https://github.com/greensopinion/mapigrade/tree/main/packages/demo), with polylines and feature queries
- [Web demo](https://greensopinion.github.io/mapigrade/demo/), the demo app in desktop Chrome, Safari and Firefox
- [API reference](https://pub.dev/documentation/flutter_mapigrade/latest/flutter_mapigrade/)
- [CHANGELOG](https://github.com/greensopinion/mapigrade/blob/main/packages/flutter_mapigrade/CHANGELOG.md)
- [Issue tracker](https://github.com/greensopinion/mapigrade/issues)
