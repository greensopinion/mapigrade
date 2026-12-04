# Limitations and findings of the macOS, iOS and Android vertical slices

Measured results are in `benchmarks.md`. The designs and their amendments are in `openspec/changes/archive/2026-10-09-macos-texture-vertical-slice/design.md` (macOS) `openspec/changes/archive/2026-10-10-ios-texture-vertical-slice/design.md` (iOS, decisions D11 to D18) and the android-texture-vertical-slice change's design (Android, decisions D51 to D60).

## App bundle size

### macOS

Release builds, arm64, measured with `du -sk` on 2026-10-09:

| Bundle | Size |
| --- | --- |
| `flutter create` template app (baseline) | 37,716 KB |
| example app with this plugin | 51,816 KB |
| increase | 14,100 KB (13.8 MiB) |
| of which `MapLibreNativeC.framework` | 12,884 KB |

The rest of the increase is the plugin's native code in the app executable and the example's own Dart code. The FFI library is built for arm64 only; a universal build would roughly double the framework.

### iOS

`Runner.app` of release builds for iOS devices (`flutter build ios --release --no-codesign`, arm64), measured with `du -sk` on 2026-10-10. The builds are unsigned; signing adds the code signature and the provisioning profile.

| Bundle | Size |
| --- | --- |
| `flutter create` template app (baseline) | 14,224 KB |
| example app with this plugin | 27,736 KB |
| increase | 13,512 KB (13.2 MiB) |
| of which `MapLibreNativeC.framework` | 12,852 KB |

This is the size of the app bundle, not the App Store download size, which Apple computes after compression and app thinning.

### Android

Release APKs for arm64 (`flutter build apk --release --target-platform android-arm64`), measured on 2026-10-16 with MapLibre Native FFI commit `677a1cfdf1ab2b914f633d4abc790b7136d3a321`:

| APK | Size |
| --- | --- |
| `flutter create` template app (baseline) | 15,487,478 bytes |
| test harness with this plugin | 31,191,841 bytes |
| increase | 15,704,363 bytes (15.0 MiB) |
| of which `libmaplibre-native-c.so` | 13,397,064 bytes (5,808,262 bytes with gzip -9) |
| of which `libflutter_mapigrade.so` | 297,840 bytes (108,048 bytes with gzip -9) |

The APK stores native libraries uncompressed, so the app can map them without extracting them. The rest of the increase is the test harness's Dart code and assets, the plugin's notices (about 78 KB, see Licenses), and `libdartjni.so` for three ABIs (330 KB), which `path_provider_android`, a dependency of `flutter_map`, adds. The Play Store download is compressed and split by ABI, so it is smaller than the APK.

Since the publish-readiness change the APK contains the libraries of the FFI release for `arm64-v8a`, `armeabi-v7a` and `x86_64`. On 2026-10-20, with FFI release 0.202610.1, the test harness's release APK was 86.1 MB, and 31.0 MB with the app's `abiFilters` set to `arm64-v8a` and the Gradle property `disable-abi-filtering=true`, without which the Flutter Gradle plugin replaces an app's `abiFilters` with all three ABIs.

## Licenses and third-party notices

Both packages are licensed under the BSD 3-Clause License (`packages/mapigrade/LICENSE` and `packages/flutter_mapigrade/LICENSE`, and an identical `LICENSE` at the repository root).

Apps built with the package show the notices of MapLibre Native FFI in Flutter's license registry, so `showLicensePage` lists them without code in the app (third-party-notices change). Each tarball of an FFI release has the notices in `share/maplibre-native-c/`: its `LICENSE` and the files in `licenses/`. `scripts/copy_ffi_notices.sh` copies every one of them into `packages/mapigrade/notices/`, from the pinned release, or while the lock names no release, from the local FFI build of the pinned commit, and the package registers one entry per file. The set of files follows the FFI, without a list in the package (design D217 of the update-ffi-0-202610-3 change, D227 and D248 of the port-ffi-gesture-recognizer change):

- A file that the Apple and the Android presets have with the same content goes to `notices/common/`, which every app contains. Otherwise the Apple presets' copy goes to `notices/darwin/`, which only macOS and iOS apps contain, and the Android presets' copy to `notices/android/`, which only Android apps contain.
- A file is copied unchanged, except an HTML file, which is copied as its text in a `.txt` file, so that the license page shows no markup.
- An entry is named after the component that the package knows the file covers, for example "MapLibre Native FFI Rust crates" for `rust.md`, or otherwise after the file's name without its extension.

At the pinned commit `b8074e8` (2026-11-29), every app lists the FFI's `LICENSE`, mln-rs and the Rust standard library, and the Rust crates that its platform's library contains, which differ between the Apple presets and the Android preset. With FFI release 0.202610.3 (2026-11-01), every app listed the FFI's `LICENSE`, MapLibre Native (with the third-party code it includes), ICU, FastPFOR, nunicode and PMTiles, and Android apps also listed the Rust crates of the FFI's image decoding and the NDK's C++ runtime. Release 0.202610.2 also had Android notices for Kotlin and the patched rustls-platform-verifier, which the FFI's Android HTTP client used until maplibre/maplibre-native-ffi#1184.

No review has been done of whether each license is acceptable for a given app. The notices are shown; their acceptability is the app's decision.

On the license page:

- "MapLibre Native FFI" appears above the alphabetical list. The page places the first package of the registry there, and the package registers its notices before `main` (design D95 of the third-party-notices change).
- The Markdown files (`maplibre-native.md`, `rust.md`) are shown as text, including headings, code fences and link syntax.
- Our "ICU" entry and the Flutter engine's "icu" entry are separate rows, because the page compares package names case-sensitively.

Size of the notices, measured on 2026-10-14 with release builds of the test harness, with and without the notice assets: the Android APK grew by 79,799 bytes (about 78 KB), and the macOS app bundle by 112 KB on disk (`du -sk`) and 29,482 bytes zipped.

Map data: the example uses OpenFreeMap tiles (OpenStreetMap data, ODbL) and the MapLibre demo tiles. The example does not show the attribution that OpenStreetMap data requires. A product must show it.

## Decisions and findings

### D3b instead of D3: one render texture and a GPU copy per frame

D3 rendered directly into the three IOSurface buffers and switched the session's target with `mln_metal_borrowed_texture_set_target()` before each frame. `set_target` was cheap (7.0 µs average, 893 µs maximum over 6,948 calls) and never caused `MLN_RENDER_RESULT_SIZE_PENDING`, but after each target change the renderer reported `needs_repaint` and the map published another render update, so with a static camera the map rendered about 880 frames per second and never stopped. With one render texture the map stops rendering after the style and tiles load. We chose D3b: MapLibre renders into one private `MTLTexture`, and each frame is copied with an `MTLBlitCommandEncoder` into a free IOSurface buffer. The copy took 0.40 ms per frame at 3200x2000 including the wait for completion. The full measurement is in design.md (D3).

The constant re-rendering after `set_target` may be worth reporting to MapLibre Native FFI. If it is fixed upstream, D3 would save the copy.

### Rendering is paced by the display

The map thread renders the next frame only after Flutter has taken the latest one (amendment to D4). Without this, during camera changes the map rendered about 1,200 frames per second, of which Flutter displayed about 120. The map is therefore at most one frame ahead of the display.

### `textureFrameAvailable:` needs the platform thread

The engine source asserts the platform thread in `Shell::OnPlatformViewMarkTextureFrameAvailable`, so the bridge dispatches `textureFrameAvailable:` to the main queue. We did not run this with a debug engine that has the assertions enabled. Details are in design.md (D4).

### Colors

Map colors match Flutter's within 1/255 per channel on macOS without setting a color space on the IOSurface (`benchmarks.md`, Color check). On the iPhone they match exactly: rendered to an image with `RepaintBoundary.toImage` (`packages/test_harness/integration_test/color_measurement.dart`), the map's fill and background and the Flutter swatches of the same colors had identical RGB values. The same measurement on the Pixel 4a (5G) (2026-10-16) also gave identical values (fill 230, 179, 26; background 51, 102, 204).

### Frame rate on the iPhone over dense areas

Over central London the iPhone 15 Pro Max displays 107.5 to 108.4 map frames per second on average during the continuous pan, with rendering ahead (design D19), which meets the 60 fps target (`benchmarks.md`, Frame rate during a continuous pan). Without it, the map waited for Flutter to take each frame before rendering the next, the GPU idled between frames, and iOS kept the GPU in its minimum performance state: `render_update` took about 17 ms and the median second had 40 frames (`benchmarks.md` at commit `c40d6aa`, iPhone variants). Rendering ahead keeps the GPU busy, so it runs at higher clocks; this costs more power, and some rendered frames are replaced before Flutter displays them (see below). Over a 5-minute pan with rendering ahead, the frame rate didn't decrease and the thermal state stayed nominal (`benchmarks.md`, 5-minute pan).

A render thread (design D2, alternative) did not help: the FFI waits for the GPU inside `render_update`, so it can only remove the map thread's work between frames, 0.1 ms. Rendering directly into the display buffers saves the copy (1.5 ms per frame on the iPhone); maps do this by default since 2026-10-11 (`copyFree`, design D20). On the Mac it made `render_update` about 0.7 ms longer, more than the 0.5 ms copy, and gave no consistent gain (`benchmarks.md`, Copy-free and with copy); `copyFree: false` keeps the copy. On the iPhone a copy-free frame costs about one refresh interval, so more rendered frames are replaced before Flutter displays them (7–9% against 3–5%); we accepted this, because counting those frames copy-free still spends less render time per displayed frame than the copy, and a 5-minute run showed no thermal difference.

### Maps sleep while the application is hidden

iOS doesn't allow GPU work in the background, and it freezes a suspended app only while the app's dirty shared memory is under about 76 MB and its dirty private memory is at least twice its shared memory; Metal resources and IOSurfaces count as shared. With one full-screen map, the app's dirty shared memory in the background was 81.5 MB on the iPhone 13 before the sleep existed. So the plugin puts the maps to sleep when the app enters the background, and wakes them before it enters the foreground (design D290 of the sleep-maps-when-hidden change; see Sleep in `architecture.md`). A sleeping map has no render session, no display buffers and no Flutter textures. Before the sleep, the maps paused rendering in the background instead (design D13): the pause waited for a render in progress (at most 8.9 ms measured), and over 23 transitions on the iPhone no frame was rendered in the background, with no Metal API validation errors. The sleep closes the same render gate. An app launched in the background, for example while the device is locked, receives no did-enter-background notification, so the plugin also puts the maps to sleep at registration if the app is in the background.

On the iPhone 13 with one full-screen map, the sleep reduced the app's dirty shared memory 12 s into the background from 81.5 MB to 32.7–33.7 MB, under the freezer's limit, but its dirty private memory was only 1.07 to 1.67 times its shared memory, not the 2 times the freezer requires (`benchmarks.md`, Memory in the background). Of the remaining shared memory, 24 MB were IOSurfaces of the screen's size, which aren't the map's display buffers (those were freed), and 5.4 MB belonged to the GPU driver. Whether an app passes the second check depends on its own private memory.

On macOS the maps of an engine sleep while the app is hidden or the engine's window is minimized, and on Android while the engine's Flutter activity is stopped. On macOS, Flutter's texture cache keeps up to 3 of a sleeping map's 4 display buffers while the map sleeps, and some of them for a while after the wake (2 were alive 2.4 s after a wake): on iOS the plugin makes Flutter flush the cache by destroying an empty texture, and on macOS nothing flushes it (design D292). At the benchmarks' window size of 3200x2000 physical pixels, a buffer has about 26 MB. After a wake, the map attaches a new session and the renderer loads its tiles again from MapLibre's caches: the widget shows no map frame until the first frame after the wake with the map's tiles and overlays loaded, or for at most 2 s, and labels fade in (design D303 of the full-frame-after-wake change).

### Maps sleep while hidden in the application

A map also sleeps while it is hidden in its shown application: under an opaque route, or in a child of an `IndexedStack` that the stack doesn't show (design D297 of the light-sleep-when-covered change; see Sleep in `architecture.md`). It keeps the frame that Flutter displays, one display buffer, and releases its render session and its other buffers. When the map is shown again, for example as the route above it pops, Flutter displays the kept frame until the first frame after the wake with the map's tiles and overlays loaded, or for at most 2 s, and labels fade in then. The kept frame shows the camera from before the sleep, so a camera set while the map was hidden appears after it. A map under a dialog, or under another route that isn't opaque, doesn't sleep, and neither does a map that is scrolled out of view or clipped. If the application is hidden while a map is hidden in it, the map releases the kept frame too; when the application is shown again while the map is still hidden, it stays asleep with no frame, and it shows no map frame until the first frame after the wake. On the Pixel, covering a full-screen map lowered the app's Graphics memory by 23.4 MB; on the iPhone 13, 1 of the map's 4 display buffers stayed alive (`benchmarks.md`, Memory of a map hidden in the application).

### Replaced display buffers stayed alive after resizes

Every resize allocates a new set of three display buffers. Until the fixes in design D18, the replaced buffers stayed alive until the map was disposed: on the iPhone the footprint went from 292 MiB to 696 MiB after 300 resizes, and a test run that started with the phone locked was terminated for using too much memory. Two causes were in the plugin and are fixed: the map thread had no autorelease pool, and the plugin wrapped its buffers through its own `CVMetalTextureCache`. The third is Flutter's Darwin texture cache, which keeps the buffers it has displayed until it has been idle for 1 s; the plugin works around it by telling Flutter once more that a frame is available 1.1 s after the last resize. After the fixes, the footprint is 246 MiB 2.5 s after the last of 300 resizes. During a burst of resizes Flutter's cache still holds the replaced buffers (the footprint reached 457 MiB during the 300 resizes). Details and a proposed Flutter fix: `docs/flutter-texture-cache-followup.md`.

### Memory warnings release little (iOS)

On a memory warning the plugin calls `mln_render_session_reduce_memory_use()` (design D14). Measured on the iPhone with the map full screen after visiting zoom levels 10 to 16 over San Francisco with the OpenFreeMap Liberty style (`packages/test_harness/integration_test/memory_measurement.dart`, 2026-10-10): the footprint was 236 MiB before the map was created and 396 MiB before the reduction, and 388 MiB 2 s and 389 MiB 7 s after it, so the reduction released about 8 MiB of the 160 MiB the map added. In MapLibre's source, the reduction clears the renderer's tile cache and unused images; the Metal context's `reduceMemoryUsage()` is empty. A map that sleeps has no renderer, so a memory warning releases nothing for it.

The same measurement with copy-free maps (2026-10-11, debug builds, 2 runs per mode, alternating): copy-free, 391.6 MiB before the reduction (both runs) and 381.0–381.2 MiB 7 s after it; with the copy, 399.5–399.8 MiB before and 394.6–396.3 MiB after. A copy-free map has no private render texture (13.8 MiB at 1290x2796), and it used about 8 MiB less before the reduction and about 14 MiB less after it. The footprint before the map was created was 242.6–249.0 MiB in all runs.

### Alignment during camera changes (Stage 3)

The `flutter_map` layer (`MapLibreTextureLayer`, flutter-map-layer change) aligns the map with the overlays at rest within 0.1 logical px. During camera changes its compensating transform, built from the camera of the last displayed frame that Dart knew about, halved the error, but the map stayed one Flutter frame of movement off the overlays: 8.33 px at p50 during a pan at 1,000 px/s, on the Mac and on the iPhone. In about 79% of frames (77.6–87.2% over all pan phases and runs) Flutter displayed a newer map frame than the one the transform was built for. A screen capture confirmed the computed error. The transform also uncovered strips at the viewport edges, 16 px wide at 1,000 px/s. Results are in `benchmarks.md` at commit `c40d6aa`; the decision is in the change's design (Results and decision), and the options are in `docs/camera-alignment-options.md`. We accepted this behavior for Stage 3 (2026-10-11). Since the camera-prediction-default change the transform was no longer the layer's default (Camera prediction, below), and on 2026-10-12 we removed it (remove-camera-transform change), because it was the only part of the layer that needed the camera of the frame Flutter displays, which Android can't report exactly.

### Camera prediction (camera-prediction change)

`MapigradeLayer`'s `alignment` parameter selects how the layer aligns the map with the overlays during camera changes: `LayerAlignment.prediction(lead: n)` sets the camera extrapolated n display refresh intervals ahead from its recent velocity; `LayerAlignment.none` sets the current camera (the public-api change renamed `MapLibreTextureLayer` and `CameraAlignment` to these names). The layer draws the map without a transform in both cases. The default is prediction with a lead of 1 (camera-prediction-default change). With a lead of 1, the map uncovers no strips at the edges and, in pans at 1,000 px/s, lags the overlays by 4.2–5.5 px on average on the Mac and 7.9 px on the iPhone (p50 0 or 8.33 px on the Mac, 8.33 px on the iPhone). It runs ahead of them by 7–8 px after an abrupt stop and by 22–25 px after an abrupt reversal. In a manual check on both devices it felt better than the transform, and the overlays floated only while a fling decelerated. We decided on 2026-10-11 to make a lead of 1 the default. Results are in `benchmarks.md` at commit `c40d6aa`, the decision in the camera-prediction change's design.

### Android frame rate

On the Pixel 4a (5G), during the continuous pan over central London at the display's 60 Hz, Dart chose 51.9 to 52.6 map frames per second, with `render_update` at about 7.8 ms (2026-10-22), and 54 in one run with the mln-rs-based FFI (2026-11-27) (`benchmarks.md`, Frame rate during a continuous pan). The display's refresh interval limits the rate at which the map renders, not the map thread. Android reports no display time, so the benchmark counts the frames that Dart chose; Dart doesn't choose every rendered frame (see Known limitations).

### Android renderers

Flutter 3.47.5 tried Impeller's Vulkan backend on the Pixel 4a (5G) (Adreno 620) and then used Impeller with OpenGL ES. MapLibre renders with OpenGL ES through EGL on every device (design D51). The Vulkan preset of the FFI wasn't compared.

### Android: swap interval 0 avoids a deadlock

With the default swap interval, `eglSwapBuffers` on the map thread waited for a free buffer while the main thread waited for the map thread in dispose, and the app stopped responding (on the emulator). Flutter's `ImageReader` acquires images on the main thread, so a buffer is freed only while the main thread runs. The surface target sets swap interval 0 on each window surface, so that a new frame replaces a queued frame that Flutter hasn't acquired, and the map thread paces itself by the display refresh interval (design D53).

### Android: `@Native` lookup needs a build hook

On Android, `@Native` couldn't find the plugin's functions by process lookup after `System.loadLibrary`, even after the library was opened again with `RTLD_GLOBAL`. The package's build hook names the library as a code asset with link mode `DynamicLoadingSystem` (design D56, `packaging.md`). After the hook was added, `flutter build` skipped its build-hooks step as up to date until `flutter clean`.

### Android emulator

The arm64 emulator (API 37) renders OpenGL ES in software (SwANGLE), so `render_update` takes about 0.4 s there, and the integration test "rapid camera updates do not build up a backlog" fails on it. The test passes on the Pixel 4a (5G). We record frame rates only from devices.

### Alignment on Android (manual check)

On 2026-10-16 we checked alignment by hand on the test harness's `flutter_map` page on the Pixel 4a (5G), whose display runs at 60 Hz (its only mode), in a release build. We compared the three settings (`none`, prediction with a lead of 1 and with a lead of 2), and prediction with a lead of 1, the default, was the best of them. With a lead of 1, the overlays floated over the map during every pan: slow and fast, horizontal and vertical. The polyline moved against the map by about half the width of the "o" in the "City of London" label. Alignment wasn't measured on Android (design D59).

On macOS and iOS at 120 Hz, the overlays floated only while a fling decelerated (see Camera prediction). At 60 Hz a refresh interval is twice as long, so a lead of 1 extrapolates twice as far, and the map frame and the Flutter frame that displays it are further apart. The layer-children-alignment change draws `MapigradeLayer` children at the camera of the displayed map frame on macOS and iOS, and the android-layer-children-alignment change does so on Android. On 2026-10-17, on the same page with the overlays as children, they stayed exactly on the map; with them as siblings they floated as before (`camera-alignment-options.md`, Manual check on Android).

### Children aligned with the displayed map frame (layer-children-alignment change)

`MapigradeLayer(children:)` draws its children above the map at the `flutter_map` camera of the map frame it displays, on macOS and iOS. Each map has four display slots with one Flutter texture each, and Dart chooses the frame each Flutter frame displays. In the alignment benchmark with children, no Flutter frame had an error over 1 logical px, on the Mac and on the iPhone, in steady pans, flings, abrupt stops and reversals; the frame rate didn't change. In a manual check on both devices on 2026-10-17 the overlays stayed exactly on the map. Map and children trail the gesture together, by about one Flutter frame of movement with the default lead of 1 (8.33 px at p50 at 1,000 px/s) and by two with no alignment. Results are in `benchmarks.md`, the comparison with no alignment in `benchmarks.md` at commit `c40d6aa`, and the decision in `docs/camera-alignment-options.md`.

### Archived builds strip the exported functions (iOS)

On 2026-10-18, an app installed from TestFlight reported `LayerCreateException`: "the native library of flutter_mapigrade is not available in this process". The archived executable had two global symbols left, and `map_texture_create` was in the app's dSYM but not in the executable. Xcode strips all symbols from the executable when it archives, and `STRIP_STYLE = non-global` on the `Runner` target keeps the exported functions (`packaging.md`). The iOS release build check of the vertical slice (`packaging.md`, 2026-10-10) found the functions exported, so that build wasn't archived and wasn't stripped. The ios-texture-vertical-slice design (D5) named `STRIP_STYLE` as the setting to check.

## Known limitations

- arm64 only on iOS and macOS: the slices of the FFI's xcframework that the package uses are arm64, so the iOS simulator works only on Apple-silicon Macs. The macOS example sets `ARCHS = arm64`, and the iOS example excludes `x86_64` from simulator builds.
- Android: the plugin packages its libraries for `arm64-v8a`, `armeabi-v7a` and `x86_64`, the ABIs of the FFI's runtime AAR. The `armeabi-v7a` and `x86_64` builds haven't run on a device or emulator yet. On a device with none of the three ABIs, such as a 32-bit `x86` device, the plugin logs a warning that names the device's ABIs and calls no native code, the app starts, `MapigradeLayer.isSupported` is false, and a `MapigradeLayer` reports a `MapigradeCreateException` (unsupported-architectures change). `packages/test_harness/integration_test/unsupported_test.dart` checks this on an arm64 device with an APK built without the library; a 32-bit device was not tested.
- iOS 15.0 or later, the FFI's iOS deployment target. Android 10 (API 29) or later, the minimum for Flutter's image texture (`ImageTextureEntry.pushImage` and the engine's image path).
- Swift Package Manager only: the plugin has no podspec.
- No map on web: apps built for web build with the package, compiled to JavaScript or to WebAssembly, `Mapigrade.isSupported` and `MapigradeLayer.isSupported` are false, and a placed layer or map reports a `MapigradeCreateException` (web-build-compatibility change). Linux and Windows apps take the same path as on a platform without the native library, but we haven't built or run one.
- On iOS and macOS the app must set `STRIP_STYLE = non-global` for the `Runner` target's Release and Profile configurations. Without it, archived builds have no `map_texture_*` symbols in the executable, and the layer reports a `MapigradeCreateException` (see Archived builds strip the exported functions).
- On macOS, Flutter doesn't report that an engine detaches the plugin, so the maps that Dart in a destroyed engine created and didn't dispose keep their threads and memory until the process ends. On Android and iOS the plugin releases them when the engine detaches it (multiple-flutter-engines change, design D157 and D158).
- Memory reduction applies to every map in the process, whichever engine created it: a memory warning reaches every map on iOS and Android. On iOS, entering the background puts every map to sleep. On Android and macOS, sleep applies to the maps of one engine.
- The map's sprite and glyph density is fixed when the map is created (`mln_map_options.scale_factor`). After a device pixel ratio change the map renders at the new ratio, but MapLibre logs a warning and keeps sprites at the original density. A map recreated at the new ratio would fix this.
- We did not test moving the window between displays with different pixel ratios, because only one display was available. Resizing was tested by resizing the map widget on every frame for 10 s in an integration test, and by dragging the example window's edge for about 10 s by hand; after the drag the map filled the window at the correct scale.
- Overlays placed after `MapigradeLayer` (siblings) keep the earlier behavior during camera changes: with the default alignment the map trails them in steady pans by up to about one Flutter frame of movement (4.2–7.9 logical px on average at 1,000 px/s), runs ahead of them briefly after an abrupt stop (7–8 px) or reversal (22–25 px), and they appear to float while a fling decelerates (see Camera prediction). Overlays placed in the layer's `children` stay on the map.
- The layer's children, like the map, trail the gesture by about one Flutter frame of movement with the default lead of 1 (two with no alignment). A child that reads the camera to decide what to do, or that changes the camera, reads the camera of the displayed frame, which is one to two frames old; place such widgets after the layer.
- Camera prediction was measured only on 120 Hz displays. At 60 Hz a lead of 1 refresh interval is twice as long, and how far the map lags at that rate isn't known.
- On Android the overlays placed after the layer float over the map during every pan with the default alignment (Pixel 4a (5G), 60 Hz; see Alignment on Android). The alignment there was checked only by hand, because Android reports no display time.
- The alignment during camera changes was checked against the screen only on the Mac and only with the transform (screen capture), which has since been removed. For camera prediction only the computed error exists.
- With camera prediction, the best lead in the synthetic benchmark differed by device (1 on the Mac, 2 on the iPhone), and on the iPhone the benchmark's best lead felt worse in a manual check than a lead of 1. The cause is unknown.
- The service call that renders a frame waits on the map thread until the GPU completes, as `render_update` did before maplibre-native-ffi#760, so a frame's CPU encoding and GPU work can't overlap with the next frame's. On the iPhone, rendering ahead keeps the frame rate at about 100 fps over central London despite this (see Frame rate on the iPhone over dense areas).
- On iOS the system runs the map thread mostly on the efficiency cores, because no per-frame allocation happens since the port to #760. On the iPhone 15 Pro Max a frame takes about 0.3 ms longer to render than with the FFI before #760, and the displayed map frame rate is 2% to 3% lower; on the iPhone 13 it is at most 2% lower, with faster renders (design D188 of the adopt-ffi-core-executor change, `maplibre-pr-760-port-findings.md`). Neither a QoS class nor a time-constraint thread policy places the thread on the performance cores; an audio work interval does, and isn't used, because the map isn't audio.
- After a map wakes, the widget shows no map frame, or the frame it kept if it was hidden in its shown application, until the new render session has rendered a frame with the map's tiles and overlays loaded, or for at most 2 s, and labels fade in, because the renderer loads its tiles again (see Maps sleep while the application is hidden, and Maps sleep while hidden in the application). A map whose window other windows cover on macOS doesn't sleep.
- The iOS GPU's clock depends on how busy it is, and the paced map settled in its minimum performance state. Rendering ahead only applies while a frame costs more than a refresh interval; a map whose frames cost slightly less than that is paced and may run at low clocks.
- During a burst of resizes, Flutter's texture cache keeps the replaced display buffers until the resizing stops (see Replaced display buffers stayed alive after resizes). A continuous resize that lasts long, such as dragging a desktop window edge, holds memory for as long as it lasts.
- On Android, frame reports have no display time (`FrameCamera.displayTime` is null), and a frame counts as displayed when Dart chooses it, because Flutter gives the plugin no call when it takes an image. The display-time and released-buffer integration tests and the timing probe are skipped or exit on Android.
- On Android, a frame becomes finished only when its GPU work has completed: `ImageReader.acquireNextImage` waits on the frame's GPU fence, about 11 ms after the swap. During a pan, frames therefore finish 10 to 16 ms after a vsync. When a frame finishes in the last 1 to 2 ms before the next vsync and nothing else changed, its finished-frame report reaches Dart after Flutter has started the next Flutter frame, which then has no build, and the map can replace the frame before the build after it. On the Pixel, Dart chose 52.7 to 53.2 map frames per second while the map rendered 58, about 9% of the rendered frames were never displayed, and the longest displayed map frame interval was 45 to 47 ms; the pan showed no stutter in a manual check (`benchmarks.md` at commit `c40d6aa`, "Choice of the newest finished frame"; `camera-alignment-options.md`).
- On Android, Flutter doesn't report when it has finished with an image, so a display slot is freed when Dart has chosen three later frames (design D133 of the android-layer-children-alignment change). No tearing was seen on the Pixel; a device whose GPU lags further behind could show it.
- On Android, the map's HTTP requests follow the app's network security configuration, which blocks cleartext HTTP by default: an `http://` URL loads only if the app allows cleartext traffic to its host, and otherwise the layer reports a load failure. The FFI sends Android HTTP requests through `HttpURLConnection` since release 0.202610.3 (maplibre/maplibre-native-ffi#1184), and the mln-rs-based FFI of the pinned commit does too: `resource_test.dart`, which checks this, passed on the Pixel on 2026-11-27. The test harness allows cleartext traffic to `127.0.0.1` only (design D215 of the update-ffi-0-202610-3 change).
- On Android, `copyFree: false` has no effect: every map renders directly into the buffers of its `ImageReader`, which Flutter displays.
- On Android, the plugin's own frame path has no CPU readback by design, which we did not trace. When Impeller uses OpenGL ES, Flutter may copy the `HardwareBuffer` on the GPU while it samples it.
- `MapigradeLayer` takes only the center, zoom and bearing of the `flutter_map` camera, and `flutter_map` handles its gestures and animations: it has no pitch.
- A style with a `terrain` property draws 3D terrain (since the FFI of commit `b8074e8`). Polylines, which the map draws as style layers, lie on it, and markers, `MapigradeFrame`'s conversions and the coordinates of taps use the ground that the displayed frame draws, terrain included, through the map's projection of the frame's view (terrain-markers change, designs D260 to D265). A marker that lies on the map (`MarkerAlignment.map`) lies flat at the drawn ground's height and doesn't follow the slope. The map doesn't support the globe. Markers aren't hidden behind terrain or buildings; a marker is hidden only behind the camera, beyond the drawn ground, or off screen.
- On macOS, since the FFI of commit `b8074e8`, a layer whose paint uses `feature-state` can keep the colors of the previous style after the map loads another style with the same layer IDs, while the other layers are drawn with the new style's paint. The integration test "state is kept when switching from a dark to a light style" fails on macOS for this reason; it passed with commit `4371ff6` and passes on the iOS simulator (`upstream-fixes/mln-rs-stale-data-driven-paint-after-style-load.md`).
- `MapigradeMap` draws no map on web, as the layer doesn't: `Mapigrade.isSupported` is false, and the map reports a `MapigradeCreateException` and builds its children. A web backend would change two synchronous APIs, `MapigradeTap.coordinate` and `MapigradeFrame.unproject` (design D246).
- `MapigradeMap` keeps every marker's child mounted, including hidden markers. On the Mac and the iPhones, 1,000 markers added about 1 ms to the build time of a Flutter frame (`benchmarks.md`, "`MapigradeMap`"); many more markers may need a builder that builds only the markers near the viewport, which the package doesn't have.

## What the Android slice can reuse

- `src/core/` as is: the map thread, command queue, camera coalescing, buffer state, pacing, events and the C ABI, and from the iOS slice the pause gate (`render_gate.h`, `SetAllPaused`), the memory reduction command (`ReduceAllMemoryUse`) and the platform scope hook (`RunInPlatformScope`, which can be empty on Android). The Android bridge drives pause and memory reduction from its own lifecycle callbacks.
- The Dart API (`lib/src/texture/`) and the test hooks (`lib/src/testing.dart`, imported as `package:flutter_mapigrade/src/testing.dart`) as is.
- The integration tests, including the lifecycle tests (pause, dispose while paused, memory reduction) and the released-buffer test, which needs an Android implementation of `map_texture_released_buffers_alive_for_testing`.
- The measurement procedure (`packages/test_harness/lib/benchmark.dart`, including the 5-minute mode) and the memory and color measurements in `packages/test_harness/integration_test/`.
- `MaybeNotifyAfterResize()` is a workaround for Flutter's Darwin embedders; check whether Android's `SurfaceProducer` path needs it before keeping it there.
