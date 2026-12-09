## Context

See proposal.md for the motivation.

What the browser offers:

- mln-rs builds for `wasm32-unknown-unknown` without shared memory, so a page needs no COOP/COEP headers. The library starts its own Web Workers for tile parsing and layout. The runtime, map and render session run on the thread that loads the module: a Web Worker in the mln-rs demo (`examples/web`), or the page thread.
- The browser render targets are `MLN_RENDER_TARGET_KIND_WEB_CANVAS`, which takes an `OffscreenCanvas` or an `HTMLCanvasElement`, and a wrapped WebGL2 context. `MLN_RENDER_TARGET_KIND_WEB_GPU_BORROWED_TEXTURES` is declared, but no build has the device wrap it needs.
- Each build has one backend, WebGPU or WebGL2 (FFI presets `web-wasm32-webgpu` and `web-wasm32-webgl`).
- The FFI's TypeScript binding has a browser entry (`bindings/typescript/src/browser.ts`). It loads its own wasm-bindgen package, built from the FFI checkout (`bindings/typescript/web`) and so with the mln-rs commit that the FFI pins. The binding isn't published.
- Flutter web has no `Texture` widget. CanvasKit and skwasm both create a `ui.Image` synchronously from an `ImageBitmap` (`ui_web.createImageFromImageBitmap`), and take ownership of the bitmap. CanvasKit uploads it to its WebGL context when it draws the image.

What mapigrade needs from web, from the exploration:

- The full `MapigradeMap`. Breaking the API is acceptable.
- Markers and children drawn at the camera of the displayed map frame, as on native.
- Several controller calls are synchronous today: `selectNewest`, `handleGesture`, `tickGesture`, the marker positions per frame, and `MapigradeFrame.project` and `unproject`. With terrain or on a globe, the last two need the map's lookups, not only Dart.

## Goals / Non-Goals

**Goals:**
- Measure whether a map on the page thread meets the threshold in D444, in each desktop browser and each Flutter web renderer.
- Find out whether the `ImageBitmap` frame path works in each browser and backend, with correct colors.
- Report mobile results if they're easy to get.

**Non-Goals:**
- A Web Worker variant. We build it only if the page thread fails (D440).
- Gestures, overlays, feature queries, feature state, display slots, sleep, attribution.
- Choosing how mapigrade's web implementation replaces the C++ core (Dart over `js_interop`, a TypeScript module, or a Rust crate that links the C library). The later change decides that.
- Packaging and distribution of the browser package.

## Decisions

### D440: run the map on the page thread, and try a Web Worker only if that fails

The spike runs the runtime, map and render session on the page thread. Tile parsing and layout stay in the library's Web Workers.

On the page thread every synchronous call stays synchronous, and Dart and the map need no message protocol. MapLibre GL JS uses the same split. A Web Worker frees the page thread of the map's per-frame work, but it adds a message to every frame and input, and makes the terrain and globe conversions asynchronous or needs their data sent with each frame. That benefit only matters if the page thread's cost makes Flutter miss frames, so we measure that first.

Alternative: spike both and compare. Rejected: if the page thread passes, the worker result can't change the decision.

### D441: pass each map frame to Flutter as an `ImageBitmap`

The session renders into an `OffscreenCanvas` that the page thread creates (`MLN_RENDER_TARGET_KIND_WEB_CANVAS`). After each render, the driver calls `transferToImageBitmap()`, and Dart makes a `ui.Image` with `ui_web.createImageFromImageBitmap` and draws it with `RawImage`. The frame and the camera it was rendered with reach Dart together, so markers are drawn at the frame's camera, as the native display slots allow.

Alternative: an `HtmlElementView` that shows the canvas. Rejected: the browser composites the canvas apart from Flutter's frame, so markers can't be drawn at the displayed frame's camera, and each platform view splits Flutter's output into more canvases.

### D442: render the map in Flutter's begin-frame callback

Dart calls the driver from a `SchedulerBinding` frame callback: apply the camera, run the runtime's pending work, render, and take the `ImageBitmap`. The build of the same Flutter frame draws it. The map frame is then displayed in the same animation frame it was rendered in, with no wait for a frame-ready event.

Alternative: render in the driver's own `requestAnimationFrame` callback and pass frames to Dart as events, as the native frame-ready path does. Rejected for the spike: it adds up to one frame of latency, and its order relative to Flutter's callback isn't defined.

### D443: call the FFI through its TypeScript binding

A small JavaScript driver on the page thread uses the binding's browser entry. Dart calls the driver through `js_interop` with a few coarse calls (create, load style, set camera, render a frame, dispose). The driver code is the same for both backends; the build of the package decides the backend.

Alternative: Dart calls the C exports directly, with structs written into the module's memory. Rejected for the spike: it costs more to write, and the call layer's time is small next to the render. The later change chooses the call path (see Non-Goals).

### D444: measurements and the pass threshold

Scenarios, matching `packages/test_harness/lib/map_benchmark.dart`: OpenFreeMap Liberty over central London, the same warm-up, then a commanded pan at 500 logical px/s for 10 s:

1. pitch 0
2. pitch 60
3. pitch 60 with Mapterhorn's terrain
4. a globe: Liberty with `projection` `globe`, at zoom 3

Each scenario also draws 100 markers at the frame's camera.

Configurations: Chrome, Safari and Firefox on the Mac's built-in display, in a window with a 1600x1000 logical-pixel map at pixel ratio 2, as in `docs/benchmarks.md`. Each browser runs CanvasKit (`flutter build web`) and skwasm (`flutter build web --wasm`), and skwasm also with COOP/COEP headers, where it draws on a Web Worker. Each runs the WebGPU build where the browser has WebGPU, and the WebGL2 build.

Measured per run:

- the display rate: the `requestAnimationFrame` rate of an empty Flutter page in the same browser and configuration
- Flutter frames per second and missed frames
- displayed map frames per second: distinct map frames that Flutter drew
- the page thread's time per map frame in the driver, split into runtime work, render, and `transferToImageBitmap`
- page-thread long tasks (`PerformanceObserver`, type `longtask`) where the browser reports them
- Flutter's build and raster times where Flutter web reports them

The page thread passes if, in every desktop browser and Flutter renderer, in each scenario, displayed map frames reach at least 30 fps, and Flutter displays at the display rate. 60 fps of displayed map frames is the target. A configuration that fails only with one backend passes if the other backend passes in that browser. Mobile results are reported, not required.

### D445: keep the spike's code on an experiment branch

The app and the driver live on a branch `experiment-web-page-thread-spike`, in their own worktree. The branch isn't merged. The results and the decision are recorded in this change.

## Risks / Trade-offs

- [A browser can't take an `ImageBitmap` from a WebGPU `OffscreenCanvas`, or drops frames from it] → Check this first in each browser (task 2). Use the WebGL2 build there.
- [The `ImageBitmap` frames show wrong colors or are flipped, because `createImageFromImageBitmap` expects premultiplied alpha] → Compare a still frame of each scenario with a native Mac screenshot of the same view.
- [Safari or Firefox limit `requestAnimationFrame` below the display rate] → The display rate is measured per browser with an empty page (D444), so the limit doesn't count as a failure of the map.
- [The local FFI browser build is broken, as the local Android FFI build was] → Build the package before writing the app (task 1). If it fails, build the mln-rs C library's browser package (`mise run c-web:build`) and call it from the driver with its own bindings.
- [The binding's browser module expects to run on a Web Worker] → Its documentation says it never blocks the thread that loads it, so the page thread works. A failure here is a finding for D440.
- [The spike's result depends on the FFI commit, and mln-rs's web code changes quickly] → Record the FFI and mln-rs commits with the results.
