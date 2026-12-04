# Adoption gaps

What app developers need from the package that it doesn't provide yet. This list was written on 2026-10-20 against commit 7b2ebc6, after the publish-readiness change, which covered distribution, CI, notices and the FFI release pin. It was revised on 2026-10-24 against commit 7a599fe, when 0.0.2 was the published version, and on 2026-12-04 against commit 6fe94f5, when 0.2.0-beta.6 was the published prerelease. Items are ordered by importance within each section.

## Gaps that prevent adoption

### No map on web

Since the web-build-compatibility change (commit 8e688cf), apps built for web build with the package, and `MapigradeLayer.isSupported` is false on web, so an app places another layer there. The layer draws no map on web. Two options for drawing one: `vector_map_tiles` with the same style, or maplibre-gl-js rendering into an offscreen canvas, with the layer drawing each frame as an image.

### The application settings are long

An app sets the macOS 14.3 deployment target and the macOS network client entitlement, uses Swift Package Manager on iOS and macOS, doesn't set `ARCHS = arm64` on macOS, and allows cleartext traffic on Android to load `http://` URLs. Each setting is a step where a developer can fail. For every setting that the plugin can't apply itself, provide a checklist or a script that checks an app.

`flutter build ios --simulator` fails, because the package has no `x86_64` simulator library; `flutter run` and `flutter test` work on a simulator. The package doesn't support the iOS simulator on Intel Macs, because the FFI's xcframework has an arm64 simulator slice only. The README's Supported platforms table lists arm64 only; state it in the installation section too, where a developer on an Intel Mac reads first.

### The minimum Flutter version is high

The package requires Flutter 3.47.0 and Dart 3.13.4. Many production apps use older releases. Test the package against the oldest Flutter release that supports its build hooks, and lower the constraints to that release.

## Gaps for production apps

### No attribution

`limitations.md` states that a product must show the OpenStreetMap attribution. Neither the layer nor `MapigradeMap` exposes the attribution of the style's sources. The demo shows attribution with `flutter_map`'s `RichAttributionWidget`, but it hard-codes the text for each style, and the example shows none. Expose the attribution of the style's sources, so that an app can show it without knowing the style, or add the demo's approach to the example and the README.

### Device coverage

- Android ran on one GPU, the Adreno 620 of the Pixel 4a (5G), and on emulators. Mali and PowerVR GPUs, Samsung devices and devices with little memory weren't tested. A Firebase Test Lab matrix that runs the integration tests would cover them.
- The thermal behavior with rendering ahead and the battery use weren't measured.
- A style with a hillshade layer wasn't measured. MapLibre Native's core rendered each DEM tile's prepare pass on every frame, which dropped hillshade styles to 5 to 20 fps on an iPhone 15 Pro (flutter-maplibre issue #710); mln-rs, which this package uses, prepares each tile once. Measure a hillshade style on an iPhone to confirm.
- In the background on the iPhone 13, the app's dirty shared memory was under the 76 MB limit of the iOS freezer, but its dirty private memory was 1.07 to 1.67 times the shared memory, not the 2 times the freezer requires (`limitations.md`). Whether iOS freezes or terminates a backgrounded app depends on the app's own private memory.

### Map features

`MapigradeController` queries the features rendered at a point or in a rectangle, and sets and removes feature state. Its `style` sets and reads root, layer and global-state properties of the loaded style, so an app can show or hide style layers, set filters and change the terrain without a style reload; the app sets these properties again after each style load. The package has no API to add or remove sources, layers or images, such as a GeoJSON source, or to download offline regions. `flutter_map` overlays cover markers and polylines.

Query results don't name the style layer that drew a feature. Three defects in MapLibre Native limit the queries further: results of several layers aren't in style order, features of symbol layers have no feature state, and a removal and a change of feature state in one source layer before the same render lose a change. `docs/upstream-fixes/` describes the defects, with the upstream PRs where they exist. The `feature-query` spec and the `MapigradeController` documentation don't state these limits yet.

### No guidance on choosing between this package and vector_map_tiles

`vector_map_tiles` is the alternative for `flutter_map` users who want vector maps. Write a short guide that compares the two (rendering fidelity, app size, platforms, web support) and describes how to migrate.

## Smaller items

- Add GitHub issue templates that ask for the device, GPU, Flutter version and FFI version.
- Document in the plugin README that the release APK is 86.1 MB with all three ABIs, and how to build for fewer ABIs (`abiFilters` with `disable-abi-filtering=true`). This is in `limitations.md` and `packaging.md` only.
- Map creation waits for a method-channel round trip to get the engine token. `PlatformDispatcher.instance.engineId` gives it synchronously.

