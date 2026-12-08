# Limitations and licenses

Measured results are in `benchmarks.md`, and the design is in `architecture.md`. Findings of earlier designs, and the app sizes measured with them, are in this file at commit `107026c`.

## Limitations

### Platforms and builds

- No map on web: apps built for web build with the package, compiled to JavaScript or to WebAssembly, but `Mapigrade.isSupported` and `MapigradeLayer.isSupported` are false, and a placed layer or map reports a `MapigradeCreateException`. Linux and Windows apps take the same path as on a platform without the native library, but we haven't built or run one.
- macOS 14.3 or later, and iOS 15.0 or later.
- Android 10 (API 29) or later, the minimum for Flutter's image texture. Apps build from API 24; below API 29, `isSupported` is false.
- Android libraries are packaged for `arm64-v8a`, `armeabi-v7a` and `x86_64`. On a device with none of these ABIs, the app starts and `isSupported` is false.
- An Android release APK contains the libraries of all three ABIs: the test harness's was 98.5 MB with FFI release 0.202612.2 (2026-12-05). To package fewer, set the app's `abiFilters` and the Gradle property `disable-abi-filtering=true`, without which the Flutter Gradle plugin replaces `abiFilters` with all three ABIs.
- iOS simulator on Apple-silicon Macs only: the FFI's xcframework has an arm64 simulator slice only. `flutter run` and `flutter test` work; `flutter build ios --simulator`, which builds `x86_64` too, fails.
- Swift Package Manager only: the plugin has no podspec.

### Not tested

- Android ran on one GPU, the Adreno 620 of the Pixel 4a (5G), and on emulators. The `armeabi-v7a` build hasn't run on a device.
- Moving a window between displays with different pixel ratios. After such a change the map is resized and its render session attached again at the new ratio.

### Map features

- `MapigradeLayer` has no pitch: it takes only the center, zoom and bearing of the `flutter_map` camera.
- The map doesn't support the globe.
- Markers aren't hidden behind terrain or buildings. A marker that lies on the map (`MarkerAlignment.map`) lies flat at the drawn ground's height and doesn't follow the slope.
- `MapigradeMap` keeps every marker's child mounted, including hidden markers. 1,000 markers added about 1 ms to the build time of a Flutter frame on the Mac and the iPhones; many more may need a builder for the markers near the viewport, which the package doesn't have.
- On Android, the app's network security configuration applies to the map's HTTP requests and blocks cleartext HTTP by default. An `http://` URL loads only if the app allows cleartext traffic to its host; otherwise the map reports a load failure.

### Overlay alignment in `MapigradeLayer`

- Overlays placed after the layer (siblings) float over the map during camera changes. On 120 Hz displays with the default alignment, the map trails them by 4.2–7.9 logical px on average in pans at 1,000 px/s, and runs ahead of them by 7–8 px after an abrupt stop and 22–25 px after an abrupt reversal. On the Pixel (60 Hz) they float during every pan. Overlays in the layer's `children` stay on the map.
- The layer's children and the map together trail the gesture, by up to about one Flutter frame of movement at the median in pans with the default alignment. A child that reads or changes the camera reads the camera of the displayed frame, which is one to two frames old; place such widgets after the layer.
- Camera prediction's error for siblings is computed; it wasn't checked against the screen. The best lead in the benchmark was 1 on the Mac and 2 on the iPhone, where a lead of 2 felt worse than 1 in a manual check. The cause is unknown.

### Sleep and memory

- After a map wakes, it shows no map frame, or the frame it kept if it was hidden in its shown application, until a frame with its tiles and overlays has loaded, or for at most 2 s, and labels fade in. A kept frame shows the camera from before the sleep.
- A map doesn't sleep under a dialog or another route that isn't opaque, while scrolled out of view or clipped, or, on macOS, while other windows cover its window.
- iOS can't freeze a suspended app whose dirty shared memory is over about 76 MB, or whose dirty private memory is less than twice its shared memory, and can terminate it when it needs memory. With one sleeping full-screen map on the iPhone 13, shared memory was 32.7–33.7 MB, but private memory was only 1.07 to 1.67 times that. An app's own private memory decides whether it passes.
- On macOS, Flutter's texture cache keeps up to 3 of the 4 display buffers of a map that sleeps because its app is hidden or its window minimized.
- During a burst of resizes on macOS and iOS, Flutter's texture cache keeps the replaced display buffers until the resizing stops (`flutter-texture-cache-followup.md`).
- A memory warning reaches every map in the process, whichever engine created it, and on iOS so does entering the background. A memory warning releases little: about 8 MiB of the 160 MiB a map added on the iPhone (2026-10-10, before the mln-rs-based FFI).
- On macOS, Flutter doesn't report that an engine detaches the plugin, so maps that a destroyed engine created and didn't dispose keep their threads and memory until the process ends.

### Rendering performance

The measurements in this section are from October 2026, before the mln-rs-based FFI.

- The map thread waits for the GPU to complete each frame, so one frame's CPU encoding can't overlap with another's GPU work.
- iOS runs the map thread mostly on the efficiency cores, which lowered the displayed map frame rate by 2% to 3% on the iPhone 15 Pro Max and by at most 2% on the iPhone 13. Neither a QoS class nor a time-constraint thread policy changes this.
- The iOS GPU lowers its clock when it isn't busy. The map renders ahead only while a frame costs more than a refresh interval, so a map whose frames cost slightly less may run at low clocks.
- On Android, a frame's finished report can reach Dart too late for the next Flutter frame, and the map can then replace the frame before it is displayed. On the Pixel, Dart chose about 53 of the 58 map frames rendered per second.

### Android frame path

- Frame reports have no display time (`FrameCamera.displayTime` is null), so a frame counts as displayed when Dart chooses it.
- Flutter doesn't report when it has finished with an image, so a display slot is freed when Dart has chosen three later frames. No tearing was seen on the Pixel; a device whose GPU lags further behind could show it.
- `copyFree: false` has no effect: every map renders directly into the buffers that Flutter displays.
- The plugin's frame path has no CPU readback by design, which we didn't trace. When Impeller uses OpenGL ES, Flutter may copy the `HardwareBuffer` on the GPU.

## Licenses and third-party notices

Both packages are licensed under the BSD 3-Clause License (`packages/mapigrade/LICENSE` and `packages/flutter_mapigrade/LICENSE`, and an identical `LICENSE` at the repository root).

Apps built with the package show the notices of MapLibre Native FFI in Flutter's license registry, so `showLicensePage` lists them without code in the app. `scripts/copy_ffi_notices.sh` copies every notice file of the pinned FFI build into `packages/mapigrade/notices/`, and the package registers one entry per file:

- A file that the Apple and the Android presets have with the same content goes to `notices/common/`, which every app contains. Otherwise the Apple presets' copy goes to `notices/darwin/`, which only macOS and iOS apps contain, and the Android presets' copy to `notices/android/`, which only Android apps contain.
- A file is copied unchanged, except an HTML file, which is copied as its text in a `.txt` file.
- An entry is named after the component that the package knows the file covers, for example "MapLibre Native FFI Rust crates" for `rust.md`, or otherwise after the file's name without its extension.

Every app lists the FFI's license, mln-rs, the Rust standard library, and the Rust crates that its platform's library contains. On the license page, "MapLibre Native FFI" appears above the alphabetical list, and Markdown files are shown as text, including their markup.

No review has been done of whether each license is acceptable for a given app. The notices are shown; their acceptability is the app's decision.

Map data has its own license. OpenStreetMap data (ODbL), which OpenFreeMap tiles contain, requires visible attribution. An app must show it; `MapigradeController.attribution` lists the attribution that the style's sources require.
