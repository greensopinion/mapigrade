## 1. Hosted build and browser modules

- [x] 1.1 Extend `scripts/build_hosted_ffi.sh` to build the presets `web-wasm32-webgpu` and `web-wasm32-webgl` with the FFI's own task, bundle `bindings/typescript/src/browser.ts` with `deno bundle` into one ES module, and write `maplibre-native-ffi-web-<backend>.tar.gz` with the wasm-bindgen package, the bundle and `licenses/`, listed in `SHA256SUMS` (D452); verify with a local run of the script that both archives exist and their checksums match
- [x] 1.2 Make a hosted build with the browser archives, after the user approves its release, and pin it with `scripts/pin_ffi.sh`; verify that the release lists both browser archives
  - Released 2026-12-09 as the prerelease `maplibre-native-ffi-6d1a5ed-2` with 18 assets, both browser archives among them.
- [x] 1.3 Add `scripts/fetch_web_ffi.sh`: download the pinned build's browser archives, check them against `SHA256SUMS`, unpack them into `packages/mapigrade/assets/web/<backend>/`, merge the two backends' notice files into `assets/web/licenses/`, write the web-only asset entries into the pubspec, and remove `assets/web/` with a release pin; run it from `pin_ffi.sh`; verify the scenarios "Pin a hosted build", "Checksum mismatch", "Release pin", "Backends with different notices" and "Notices that don't merge"
  - Verified with `--from` and the local hosted build; the download path ran with 1.2: `pin_ffi.sh hosted maplibre-native-ffi-6d1a5ed-2` downloaded, checked and unpacked both browser archives.
- [x] 1.4 Add `assets/web/` to `.gitignore` but not to `.pubignore`, and add the marked block for the asset entries to `mapigrade`'s pubspec; verify with `flutter pub publish --dry-run` that the file list contains `assets/web/` and no `.so`, `.a`, `.dylib`, `.framework` or `.xcframework`, and that `git status` shows nothing under `assets/web/`
- [x] 1.5 Build the example app for iOS and Android with the hosted pin and check that neither app contains a `.wasm` file (scenario "Mobile build without browser modules")

## 2. Web controller

- [x] 2.1 Add `js_interop` extension types for the bundled binding's runtime, map, render session, gesture recognizer, projection and event calls that this change uses, and load the bundle with a dynamic `import()` of the asset URL; verify with a `flutter test --platform chrome` test that creates a runtime from the assets
- [x] 2.2 Implement backend choice and the per-page runtime (D453): `requestAdapter()`, Safari detected by user agent gets WebGL2, one module load per page, and load or start failures reported as `MapigradeCreateException`; verify the "Backends on web" scenarios with Chrome tests and a manual check in Safari
  - Chrome tests pass. 2026-12-09: the user checked the demo in Safari on the Mac: maps show at about 60 fps.
- [x] 2.3 Implement `Mapigrade.isSupported` on web (modules present and `navigator.gpu` or WebGL2) and `maximumCacheSizeBytes` with validation and no effect; verify with Chrome tests of the scenarios "Supported browser", "Unsupported platform" and "Limit on web"
- [x] 2.4 Implement the web `MapTextureController`: create and dispose the map, the canvas element at the physical size with `pointer-events: none`, the render session with the `callerGraphicsThread` driver serviced on the binding's wake, style loading, resize and pixel ratio, and error and style events; verify with Chrome tests of style load, style failure, resize and 50 creates and disposes without errors
- [x] 2.5 Port the frame record and frame choice (D454): record each rendered frame's identifier, camera, viewport, projection and sequence number, `selectNewest` returns the newest frame not yet chosen, `textureIds` is empty; verify with Chrome tests of "No new rendered frame on web", "Resize on web", "Camera updates faster than the map renders" and "No display time on web"
- [x] 2.6 Port the camera owner: camera commands, limits, transitions and their events, and the camera streams of `MapigradeCameraController`; verify by running the existing camera unit tests on `--platform chrome`
- [x] 2.7 Port the marker positions on the drawn ground per frame, terrain included, and the coordinate of a tap; verify with Chrome tests that compare a marker's position with the binding's projection of that frame within 0.1 logical pixels at pitch 0, 60 and with terrain
- [x] 2.8 Port the gesture recognizer's input and ticks, with the glide by friction with a half-life of 346 ms on web; verify by running the existing gesture unit tests on `--platform chrome`
- [x] 2.9 Implement header rules (sent with each request), no default `User-Agent`, and `asset://` URLs resolved to the web build's asset URLs (D455); verify with Chrome tests against a local server that answers the CORS preflight and records request headers
- [x] 2.10 Implement sleep on web: stop rendering while `AppLifecycleState.hidden` or hidden in the application, keep the session and canvas, apply queued commands on wake; verify the scenarios "Browser tab hidden" and "Map covered by a page on web" with Chrome tests
- [x] 2.11 Make the controller methods for polylines, style overlays, feature queries, feature state, style properties and attribution throw `UnsupportedError` on web; verify with a Chrome test of each
- [ ] 2.12 Take trackpad scroll and pinch from wheel events and Safari's pinch rotation from its gesture events (D467); verify with unit tests on the VM and in Chrome, and by hand in Chrome, Safari and Firefox on the Mac against the scenarios "Trackpad pinch in a browser", "Trackpad twist in Safari" and "Trackpad scroll in a browser"
  - Unit tests pass on the VM and in Chrome; a synthetic Ctrl-wheel pinch zooms the Style overlay showcase in headless Chrome. 2026-12-09: the user checked by hand that a pinch zooms and a two-finger scroll pans in Safari and Firefox. Open: the twist in Safari, and Chrome by hand.

## 3. Widget and notices

- [x] 3.1 Make `MapTextureView` build an `HtmlElementView` of the map's canvas element on web, with children and markers drawn at the chosen frame's camera; verify with a Chrome widget test that an overlay above the map receives taps and a drag outside it pans the map
- [x] 3.2 Register a web plugin class that adds the license entries from `assets/web/licenses/` when the registry is read (D456), and lists no FFI entry without modules; verify with a Chrome test of "License page on web" that also checks that no notice file is loaded before the registry is read

## 4. Test harness and measurements

- [x] 4.1 Build the test harness for web and run its integration tests with `flutter drive -d chrome` on the Mac (D457); verify that every integration test that covers a feature of this change passes, and that the others are skipped on web
  - 2026-12-09, headless Chrome 158 with ChromeDriver 158 on the Mac (`flutter drive -d web-server --browser-name=chrome --headless`, one file per call): all 14 integration test files pass. Tests skip on web when they use the native test hooks, run an HTTP server in the app, or read the map's pixels from a capture of the widget tree (`integration_test/web_skips.dart`), and so do the second-engine tests. Header rules and `asset://` URLs are covered by the Chrome unit tests of `mapigrade` instead.
  - The runs found defects that we fixed: on web `stats()` didn't throw after `dispose`, a disposed map left a Flutter frame callback scheduled, frames that replaced an unselected frame weren't counted as render-ahead frames, and the license page showed the HTML notice `rust-std.html` with its markup.
- [ ] 4.2 Move the spike's runner and alignment scripts into `packages/test_harness/tool/web/` and point them at the test harness's web release build; verify that one Chrome run writes a result
- [ ] 4.3 Run the frame-rate benchmark in Chrome, Safari and Firefox on the reference Mac at pitch 0, pitch 60, terrain and globe with both backends, and record the results in this change; verify each configuration against the "Continuous pan in a browser" scenario
- [ ] 4.4 Run the alignment measurement in Chrome, Safari and Firefox, with the page not cross-origin isolated, and in Chrome cross-origin isolated with skwasm; verify "Markers aligned in a browser" and record the skwasm result
- [ ] 4.5 Check mouse drag, wheel zoom, trackpad, box zoom, keyboard and taps by hand in Chrome, Safari and Firefox against the "Browser input" and "Desktop input" scenarios, and record the result

## 5. Documentation

- [x] 5.1 Document web in `packages/mapigrade/README.md`: supported browsers, the hosted-pin condition, the download size, the `application/wasm` type, CORS for header rules and no redirects, no default `User-Agent`, no effect of the cache size, the WebGL context limit, the features not yet on web, and the one-frame lag of children and markers on a cross-origin isolated page; verify by reading it against the proposal's What Changes
- [x] 5.2 Add CHANGELOG entries for web support, with **BREAKING** for `Mapigrade.isSupported` on web and the migration; verify against the changelog rules
- [x] 5.3 Document `scripts/fetch_web_ffi.sh` and the browser archives in `CONTRIBUTING.md` and `docs/releasing.md`; verify that a fresh clone can pin, fetch and build for web by following them
  - Written, also in `docs/ffi-builds.md`. 2026-12-09: a fresh clone of the branch ran `flutter pub get` and `scripts/fetch_web_ffi.sh`, which downloaded the browser archives from the release of 1.2, and built the demo with `flutter build web`.
