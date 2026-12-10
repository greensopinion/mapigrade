## Context

See proposal.md for the motivation, and the results of `web-page-thread-spike` and `web-canvas-element-spike` for the measurements this design relies on.

Current state:

- `MapTextureController` is the interface between the widgets and a map. Its implementation (`map_texture_controller_ffi.dart`) calls the C++ core (`src/core`) through `dart:ffi`. A conditional import selects `map_texture_controller_web.dart` on web, whose functions throw, and `nativeLibraryAvailable` is false there, so `Mapigrade.isSupported` is false.
- The C++ core runs each map on its own thread, renders into display slots, keeps marker positions per frame (`frame_ground`), runs the FFI's gesture recognizer and camera transitions, and keeps the state of overlays and feature state. `MapTextureView` shows a slot's `Texture` and chooses the newest finished frame in each Flutter frame.
- The FFI's browser build (presets `web-wasm32-webgpu` and `web-wasm32-webgl`) is a wasm-bindgen package: `maplibre_native_ffi.js` with its wasm module, a text shaper module, tile Web Workers that it starts from its own snippets, and its notice files in `licenses/`. The FFI's TypeScript binding (`bindings/typescript/src/browser.ts`) wraps it with the same handle types as on Node. The binding's npm package is private, and the FFI's releases contain no browser build.
- Spike results that set the constraints: rendering into an `OffscreenCanvas` and passing `ImageBitmap`s fails in Safari (CanvasKit's upload) and Firefox (`transferToImageBitmap` on the page thread). A canvas element of the map's own, shown with `HtmlElementView`, passes in all three browsers. Markers drawn by Flutter at the camera of the newest frame rendered before Flutter's frame callback stay aligned, except with skwasm on a Web Worker. Safari's WebGPU rendering has an mln-rs defect (3D buildings as gray noise), and Chrome's WebGL2 at pitch 60 misses the display rate.

Constraints:

- Browsers don't let a page set `User-Agent` on `fetch` requests in every browser, and a request with custom headers to another origin needs a CORS preflight. mln-rs's web transport sends the host's headers, and doesn't follow redirects for such requests.
- The browser's HTTP cache holds the map's downloads on web; mln-rs has no cache database there.
- A platform view on Flutter web receives the pointer events over it unless its element has `pointer-events: none`.

## Goals / Non-Goals

**Goals:**
- `MapigradeMap` with style, camera, gestures, markers and children on desktop Chrome, Safari and Firefox, with the same Dart API as on the other platforms.
- The browser modules ship in the published package, and only web builds bundle them.

**Non-Goals:**
- Polylines, style overlays, feature queries, feature state, style properties and attribution on web (change 2). On web, the controller methods for them throw `UnsupportedError` until then.
- `MapigradeLayer`, the demo and CI on web (change 3).
- A map on a Web Worker; multiple Flutter views on one page; mobile browsers as a target.
- Browser modules with a release pin, before the FFI publishes a browser build.

## Decisions

### D451: implement `MapTextureController` for web in Dart over `js_interop`

A web implementation of `MapTextureController` replaces the throwing functions of `map_texture_controller_web.dart`. It calls the FFI's TypeScript binding through `js_interop` extension types, as the spike's driver did, and ports the parts of the C++ core that web needs: the frame record with its camera and sequence number, marker positions per frame on the drawn ground, the camera owner with commands, limits and transition events, the gesture recognizer's input and ticks, events, and sleep. The display slots, the map thread, the command queue and the render targets of the C++ core have no counterpart: on web the map renders on the page thread, which Dart also runs on.

The widgets keep using `MapTextureController`, so `MapigradeMap`, its camera controller, gestures and markers need no web-specific code except the view (D454).

Alternative: a TypeScript module that holds the logic, called with a few coarse calls. Rejected: it adds a second codebase and npm-based tests, and the logic would duplicate Dart's types.

### D452: ship the browser modules in the package, from the hosted build

`scripts/build_hosted_ffi.sh` also builds the two browser presets with the FFI's own task (`//bindings/typescript:build web-wasm32-<backend>`), bundles `browser.ts` with `deno bundle`, which the binding already declares as a tool, into one ES module `binding.js`, and publishes per backend an asset `maplibre-native-ffi-web-<backend>.tar.gz` with the wasm-bindgen package, the bundle and `licenses/`. `SHA256SUMS` covers them.

A new script, `scripts/fetch_web_ffi.sh`, which `pin_ffi.sh` also runs, downloads the two assets of the pinned hosted build, checks their checksums, and unpacks them into `packages/mapigrade/assets/web/<backend>/`. Git ignores that directory; the package's `.pubignore` doesn't, so `flutter pub publish` includes it. Flutter bundles an asset directory's files without its subdirectories, and the module's `snippets/` directories have names with hashes that its JavaScript imports by relative path. So the script writes one asset entry with `platforms: [web]` per directory of `assets/web/` into a marked block of `pubspec.yaml`, which is committed with the pin; only web builds bundle them. Flutter ignores a listed asset directory that doesn't exist, so a checkout without the modules still builds. With a release pin, the script removes the directory and empties the block, and the web implementation reports the map as unsupported. The script also writes `lib/src/texture/web/browser_modules.dart`, a constant that states whether the package has browser modules, because the asset manifest can't be read synchronously for `Mapigrade.isSupported`.

Alternative: the application hosts the modules and passes their URL. Rejected by the user: every application would need setup.

### D453: choose the backend when the first map is created

`Mapigrade.isSupported` is true on web when the package has browser modules and the browser has `navigator.gpu` or WebGL2. When the first map is created, the web implementation asks `navigator.gpu.requestAdapter()`; it loads the WebGPU modules when an adapter comes back and the browser isn't Safari, and the WebGL2 modules otherwise. The page keeps that choice and its loaded module for every later map. Each map has its own runtime: the binding sets header rules per runtime, and `MapigradeMap.httpHeaders` is per map. A failure to load the module or to create the runtime is reported as a `MapigradeCreateException`.

Safari is told apart by its user agent, the only way the page can detect it. The exception for Safari goes when mln-rs's WebGPU defect there is fixed.

### D454: show the map in its own canvas element, and choose the newest rendered frame in each Flutter frame

The web implementation creates an `HTMLCanvasElement` per map at the map's size times the pixel ratio, with its CSS size at the logical size and `pointer-events: none`, so that Flutter's gesture recognizers receive the input over it. It attaches the map's render session to it with the `callerGraphicsThread` driver. `MapTextureView` builds an `HtmlElementView` of that element on web, in place of a `Texture`.

The session services its driver work when the binding's wake asks for it, between Flutter frames, and demands a frame when the map needs one. Each rendered frame is recorded with its camera, sequence number, viewport and marker positions. `selectNewest` returns the newest frame rendered so far: by the event loop's order, the browser shows it together with the Flutter frame being built (`web-canvas-element-spike`, D447), so children and markers drawn at its camera line up with the map. `textureIds` is empty on web.

With skwasm on a Web Worker, which Flutter uses on a cross-origin isolated page, Flutter's frame reaches the screen one rendering update after the canvas, and children and markers are one frame behind the map while the camera moves. The user chose to document this rather than work around it.

### D455: map web's process settings and HTTP options onto the browser

- `Mapigrade.maximumCacheSizeBytes` keeps its value and validation on web but has no effect there: the browser's HTTP cache holds the map's downloads.
- The default `User-Agent` is not sent on web; the browser sets `User-Agent`.
- Header rules are sent as on the other platforms. The documentation states that the server of another origin must allow the headers in its CORS preflight, and that such a request doesn't follow redirects.
- `asset://` URLs resolve to the URL of the Flutter asset in the web build. The browser build fails `asset://` requests, and its resource transform sees only network requests, so the web implementation resolves them in Dart: it fetches a style URL itself and rewrites the `asset://` URLs in the style JSON's sources, glyphs and sprite before it passes the style to the map. An `asset://` URL inside a TileJSON document isn't rewritten.
- A map sleeps while the page is hidden (`AppLifecycleState.hidden` on web) and while it is hidden in the application: it stops demanding and rendering frames and keeps its render session and canvas, which the browser keeps showing. Releasing the session isn't needed on web, where the browser manages the canvas's memory.

### D456: list the browser build's notices on web

`mapigrade` registers a web plugin class whose registration adds the license entries, as `MapigradeNotices` does on the other platforms. On web, the entries are the notice files in `assets/web/licenses/`, read from the asset bundle when the registry is read. The two backends' notice files differ: WebGPU's `rust.md` lists more crates. A web build contains both backends, so the fetch script writes into `assets/web/licenses/` each notice file that only one backend has or that both have with the same bytes, and the merge of the two versions of a notice file that differs, with `scripts/merge_notices.py` as for the presets of a native platform family (D278 of the hosted-ffi-builds change). It fails when the versions don't merge.

### D457: test the web implementation in Chrome

Unit tests of the web implementation run with `flutter test --platform chrome`. The test harness builds for web, and its integration tests run with `flutter drive -d chrome` on the Mac, as the other platforms' integration tests run. The frame-rate benchmark of the test harness runs in Chrome, Safari and Firefox with the spike's runner scripts moved into `packages/test_harness/tool/web/`. CI runs on web in change 3.

### D467: zoom on every scroll, take the trackpad pinch from the browser's wheel events, and Safari's rotation from its gesture events

Flutter web reports a trackpad's two-finger scroll as scroll events and a trackpad pinch as scale events, not as the pan-zoom events of macOS, so a pinch has no rotation. Flutter web guesses from the deltas whether a scroll comes from a trackpad, and in Firefox reports every scroll as a mouse wheel. On the reference Mac, a two-finger scroll zoomed in all three browsers. On web, the gesture adapter sends every scroll as a wheel zoom, as MapLibre GL JS does, so that a scroll does the same in every browser; a drag pans. It sends a scale event as a continuous zoom delta. Safari reports a pinch's scale and rotation to the page as `gesturestart`, `gesturechange` and `gestureend` events, which Flutter doesn't read. The adapter listens to them on the window; when the map is hit at the gesture's position, it takes the gesture, keeps Safari from zooming the page, sends zoom and bearing deltas, and ignores scale events until the gesture ends. Chrome and Firefox report no rotation, so there a pinch doesn't turn the map.

On the Mac, a Ctrl-click is the browser's context-menu click. The adapter also listens to `contextmenu` on the window and prevents the menu where the map is hit, so that a right-button drag or a Ctrl-drag turns the map without a menu. Flutter's `BrowserContextMenu.disableContextMenu` would turn the menu off on the whole page.

Firefox on macOS sends no `pointerdown` for a Ctrl-click: the press arrives as a `pointermove` with a button down, which Flutter web treats as a hover, and then as `mousedown`. Where the map is hit, the adapter dispatches the missing `pointerdown` from that `mousedown`, so that a Ctrl-drag turns the map in Firefox too.

## Risks / Trade-offs

- [Flutter bundles `platforms: [web]` assets of a dependency into mobile builds after all] → A task builds the example for iOS and Android and checks that the app contains no wasm file.
- [The wasm module is about 6 MB, and the first map waits for it] → The module loads once per page; the documentation states the size. Compression by the application's server reduces the download.
- [A web server serves `.wasm` without the `application/wasm` type, and the browser can't compile it while it downloads] → The binding falls back to compiling after the download; the documentation names the type.
- [mln-rs's web build changes faster than its native build] → The hosted build pins the FFI and mln-rs commits as for the other platforms.
- [Browsers limit the number of WebGL contexts per page, and each map has one besides CanvasKit's] → The documentation states the limit; more than a few maps on one page isn't a goal.
- [Safari's WebGPU defect affects users of other WebKit browsers] → Every browser on iOS and iPadOS is WebKit, and those report Safari's user agent token; they get WebGL2.

## Migration Plan

Applications that checked `Mapigrade.isSupported` on web keep working: it's true only when the map can be created. Applications that built for web without a map now get a map with a hosted pin of `mapigrade`. No rollback beyond reverting the change is needed.
