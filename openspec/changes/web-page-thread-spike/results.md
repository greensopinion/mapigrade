# Results

The spike's code was on branch `experiment-web-page-thread-spike`, in `web_spike/` and in `packages/mapigrade/example/lib/spike_reference.dart`. We never committed it and deleted the branch on 2026-12-10; the add-web-map change moved its benchmark and alignment scripts into `packages/test_harness/tool/web/`. Screenshots aren't in git; the user keeps them locally in `docs-local/web-spikes/web-page-thread-spike/`.

## Builds

- FFI commit `6d1a5ed7b1a1cdea314f51c2b8b668135084dadd` (the commit that mapigrade pins), with mln-rs commit `5674e95a877c88234be1ec1cc364b2b510774e25`.
- The TypeScript binding's browser modules, built with `mise -E web run //bindings/typescript:build web-wasm32-webgpu` and `web-wasm32-webgl` and Homebrew's LLVM: about 6.2 MB of wasm each before compression, plus a 1.3 MB shaper module that loads only for styles with `font-faces`. Each build took 3 to 4 minutes on the Mac.
- Flutter 3.47.9: `flutter build web` (CanvasKit) and `flutter build web --wasm` (skwasm).

## Deviations from the design

- The Mac's built-in display had its default scaling (1512x982 points), so the map was 1440x860 logical pixels at pixel ratio 2 (2880x1720 physical pixels), not 1600x1000.
- The app draws each frame's `ui.Image` with a `CustomPainter`, which also draws the markers, not with `RawImage`. The image comes from `ui_web.createImageFromImageBitmap`, as D441 says.
- Markers are placed with an `mln_map_projection` of each frame's view (`pixelsForLatLngs`), as the native `FrameGround` does, not with the frame's matrix.
- D442 doesn't hold as designed: the driver demands a frame in Flutter's begin-frame callback, but the session renders it in its driver work after the runtime's next task, between Flutter frames. The driver services that work when `driverWorkWake` calls it, keeps the frame, and Flutter displays it in the next frame. A map frame therefore shows the camera of the previous Flutter frame, as on native (see the lag column).

## Frame path (tasks 2.1 to 2.4)

| Browser | Backend | Frames display | Notes |
| --- | --- | --- | --- |
| Chrome 158 | WebGPU | yes | plain page (`check-webgpu.png`), Flutter app with CanvasKit and skwasm (`app-*-webgpu.png`) |
| Chrome 158 | WebGL2 | yes | `check-webgl.png` |
| Safari 27.2 | WebGPU | yes, with defects | 3D buildings drawn as gray noise in parts of the map (`safari-check-webgpu.png`). The same defect appears when the session presents to a visible canvas without `ImageBitmap`s (`safari-direct-webgpu.png`), so it is in mln-rs's WebGPU rendering in Safari, not in the frame path. |
| Safari 27.2 | WebGL2 | yes | `safari-check-webgl.png` |
| Firefox 162 | WebGPU | yes | `firefox-check-webgpu.png` |
| Firefox 162 | WebGL2 | yes | `firefox-check-webgl.png` |

Comparison with the native Mac app (`spike_reference.dart`, `MapigradeMap` on Metal) at the same style, camera and size, 30 s after the start, Chrome with WebGPU and CanvasKit (`native-*.jpg`, `web-*.jpg`):

| Scenario | Pixels that differ by more than 2% | RMSE |
| --- | --- | --- |
| pitch 0 | 605 of 4,953,600 | 0.77% |
| pitch 60 | 607 | 0.69% |
| terrain | 617 | 0.75% |
| globe | 52,077 (1.05%) | 2.5% |

- Colors and orientation match. Alpha passes through: outside the globe the web frame is transparent, so the page's background shows there; the native window shows black there. The globe row counts both backgrounds as the same color.
- The globe's remaining differences are labels: the web build draws Tifinagh names, such as Algiers's, that the native build leaves out, and doesn't draw Tripoli.

## Cross-origin isolation (task 3.3)

`tool/serve.py` served the skwasm build on port 8081 without COOP/COEP headers and on port 8082 with `Cross-Origin-Opener-Policy: same-origin` and `Cross-Origin-Embedder-Policy: require-corp`. In Chrome, `crossOriginIsolated` was `false` in every run on 8080 and 8081 and `true` in every run on 8082 (the `crossOriginIsolated` field of each result line). Only on 8082 did Flutter's `FrameTiming` raster time include a Web Worker's time, so skwasm ran multi-threaded only with the headers. The tile styles and the FFI modules loaded with `require-corp`, because the tile servers send CORS headers and the modules are same-origin.

## Runs (tasks 4.1 to 4.4)

Each run is the pan of D444 for 10 s after the warm-up, with 100 markers, a 1440x860 map at pixel ratio 2 on the Mac's built-in display (120 Hz), unless a row says otherwise. Columns:

- Flutter fps and Interval p95: the rate and the 95th-percentile interval of Flutter's begin-frame callbacks. Missed: intervals longer than 1.5 display intervals, counted at the `hz` the run was given (120 for every Mac run).
- Map fps: map frames that Flutter drew per second. Full frames: those that MapLibre drew with every resource.
- Lag: the Flutter frames between the camera that Dart set and the frame that showed it, median.
- Render: the page-thread time of the driver service that rendered a frame. Between-frame services: the page-thread time of all driver services outside Flutter's frames, per second; it includes the renders.
- Markers: the page-thread time of the 100 markers' positions per frame. Build/raster: Flutter's `FrameTiming`. Long tasks: Chromium's long-task entries; Safari reports none.

The raw lines are in `results/chrome-results.txt` and `results/safari-results.txt`, and `web_spike/tool/table.py` makes these tables from them.

### Chrome 158 (task 4.1)

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Chrome 158 | canvaskit | | empty | 120.1 | | 9.1 | | | | | | | | |
| Chrome 158 | canvaskit | webgpu | pitch0 | 119.9 | 1 | 9.0 | 119.8 | 1198/1198 | 1 | 2.0/2.6 | 303 | 0.4 | 0.8/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | pitch60 | 120.0 | 1 | 9.1 | 105.7 | 1057/1057 | 1 | 5.0/7.9 | 619 | 0.4 | 0.8/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | terrain | 119.9 | 1 | 9.0 | 119.8 | 1154/1198 | 1 | 1.6/2.9 | 273 | 0.4 | 0.7/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | globe | 120.0 | 1 | 9.0 | 119.9 | 1199/1199 | 601 | 1.4/1.9 | 228 | 0.4 | 0.5/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | pitch0 | 120.0 | 1 | 8.9 | 119.9 | 1199/1199 | 1 | 2.1/2.6 | 311 | 0.4 | 0.8/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | pitch60 | 84.9 | 352 | 17.1 | 83.9 | 839/839 | 1 | 3.1/5.6 | 333 | 0.4 | 0.7/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | terrain | 120.1 | 0 | 9.0 | 120.0 | 1155/1200 | 1 | 1.6/2.7 | 273 | 0.5 | 0.7/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | globe | 119.9 | 2 | 9.0 | 119.7 | 1197/1197 | 600 | 1.2/1.8 | 207 | 0.4 | 0.5/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | | empty | 120.0 | | 9.1 | | | | | | | | |
| Chrome 158 | skwasm | webgpu | pitch0 | 119.1 | 2 | 8.9 | 119.0 | 1190/1190 | 1 | 2.0/2.6 | 299 | 0.4 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgpu | pitch60 | 120.0 | 0 | 9.1 | 109.7 | 1097/1097 | 1 | 4.8/7.6 | 626 | 0.4 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgpu | terrain | 119.9 | 1 | 9.1 | 119.7 | 1153/1197 | 1 | 1.8/3.1 | 300 | 0.5 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgpu | globe | 119.9 | 1 | 9.0 | 119.8 | 1198/1198 | 601 | 1.5/2.0 | 245 | 0.4 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | pitch0 | 120.0 | 1 | 9.0 | 119.9 | 1199/1199 | 1 | 2.0/2.6 | 307 | 0.4 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | pitch60 | 118.0 | 18 | 9.1 | 110.0 | 1100/1100 | 1 | 5.0/6.8 | 601 | 0.4 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | terrain | 120.0 | 0 | 9.1 | 119.9 | 1155/1199 | 1 | 1.7/2.7 | 279 | 0.5 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | globe | 120.0 | 1 | 9.1 | 119.9 | 1199/1199 | 601 | 1.2/1.7 | 208 | 0.4 | 0.3/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | | empty | 120.0 | | 9.3 | | | | | | | | |
| Chrome 158 | skwasm (isolated) | webgpu | pitch0 | 120.0 | 1 | 8.9 | 119.9 | 1199/1199 | 1 | 2.0/2.6 | 303 | 0.4 | 0.3/3.4 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgpu | pitch60 | 119.9 | 1 | 9.1 | 111.3 | 1113/1113 | 1 | 5.0/7.5 | 648 | 0.4 | 0.4/8.3 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgpu | terrain | 120.0 | 0 | 9.0 | 119.9 | 1155/1199 | 1 | 1.6/2.8 | 273 | 0.5 | 0.3/3.5 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgpu | globe | 120.0 | 0 | 9.1 | 119.9 | 1199/1199 | 601 | 1.3/1.8 | 220 | 0.4 | 0.3/2.5 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | pitch0 | 120.0 | 1 | 9.6 | 119.8 | 1198/1198 | 1 | 2.0/2.6 | 309 | 0.4 | 0.4/3.4 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | pitch60 | 120.0 | 1 | 9.6 | 115.1 | 1151/1151 | 1 | 5.0/6.6 | 629 | 0.4 | 0.4/7.4 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | terrain | 120.0 | 1 | 9.8 | 119.8 | 1153/1198 | 1 | 1.6/2.8 | 273 | 0.5 | 0.3/3.6 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | globe | 119.9 | 1 | 9.8 | 119.8 | 1198/1198 | 601 | 1.2/1.8 | 214 | 0.4 | 0.3/2.5 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | pitch60 | 83.5 | 363 | 17.6 | 81.5 | 815/815 | 1 | 3.6/5.9 | 356 | 0.4 | 0.8/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | pitch60 | 82.0 | 376 | 17.7 | 81.3 | 813/813 | 1 | 3.5/6.0 | 353 | 0.4 | 0.7/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | globe | 120.0 | 0 | 9.7 | 119.9 | 1199/1199 | 1 | 1.4/1.9 | 234 | 0.4 | 0.6/0.4 | 0 (0 ms) |

The last three rows repeat CanvasKit with WebGL2 at pitch 60, and the globe with the fixed lag measurement (the first globe rows counted the pan's wrap past 180° as lag).

- Every configuration passes the map threshold: map frames 81 to 120 fps.
- Flutter displays at the display rate (120 fps) in every configuration but one: CanvasKit with WebGL2 at pitch 60, at 82 to 85 fps in three runs. Its page-thread time (333 to 356 ms/s) is about half that of WebGPU at pitch 60 (619 ms/s), which runs at 120 fps, so the page thread isn't what limits it. With skwasm, WebGL2 at pitch 60 runs at 118 to 120 fps.
- The map's page-thread time is 21% to 32% of each second at pitch 0, terrain and globe, and 60% to 65% at pitch 60 with WebGPU. No run had a long task.
- `transferToImageBitmap` and `createImageFromImageBitmap` take under 0.1 ms per frame. Flutter's raster takes under 0.5 ms at the 95th percentile, except with cross-origin isolated skwasm, where it includes the time to the skwasm Web Worker (2.5 to 8.3 ms).

### Safari 27.2 (task 4.2)

Safari ran the `--wasm` build as JavaScript with CanvasKit, on both skwasm servers, so its three runs of the matrix are three runs of CanvasKit. The table shows the third; the other two are within 2 fps of it. The last row is a 720x430 map (a quarter of the pixels). Safari limits `requestAnimationFrame` to 60 Hz on the 120 Hz display (the empty page), so its Missed column, counted at 120 Hz, has no meaning; compare its Flutter fps with 60. Safari's `performance.now()` has 1 ms steps.

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Safari 27.2 | canvaskit | | empty | 60.1 | | 18.0 | | | | | | | | |
| Safari 27.2 | canvaskit | webgpu | pitch0 | 37.9 | 293 | 41.4 | 23.6 | 236/236 | 1 | 2.0/3.3 | 194 | 0.6 | 0.9/24.9 | n/a |
| Safari 27.2 | canvaskit | webgpu | pitch60 | 38.3 | 336 | 43.7 | 21.5 | 215/215 | 1 | 5.3/8.2 | 270 | 0.6 | 0.9/25.2 | n/a |
| Safari 27.2 | canvaskit | webgpu | terrain | 37.3 | 288 | 41.5 | 23.8 | 202/238 | 1 | 1.8/3.4 | 183 | 0.6 | 0.9/25.2 | n/a |
| Safari 27.2 | canvaskit | webgpu | globe | 38.3 | 296 | 40.7 | 23.9 | 239/239 | 1 | 1.5/4.0 | 178 | 0.6 | 0.6/25.1 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch0 | 36.3 | 281 | 39.9 | 23.9 | 239/239 | 1 | 2.0/3.2 | 102 | 0.5 | 0.9/27.3 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch60 | 37.4 | 262 | 44.6 | 19.9 | 199/199 | 1 | 5.2/7.5 | 203 | 0.6 | 0.9/32.5 | n/a |
| Safari 27.2 | canvaskit | webgl | terrain | 36.5 | 297 | 39.4 | 23.9 | 202/239 | 1 | 1.7/3.5 | 86 | 0.6 | 0.9/27.6 | n/a |
| Safari 27.2 | canvaskit | webgl | globe | 36.5 | 274 | 39.5 | 24.0 | 240/240 | 1 | 1.4/3.8 | 86 | 0.6 | 0.7/27.7 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch0 | 60.0 | 0 | 18.0 | 59.2 | 570/592 | 1 | 1.0/2.0 | 149 | 1.0 | 1.0/8.0 | n/a |

- At 1440x860, no configuration passes: map frames 20 to 24 fps, Flutter 36 to 39 fps, with both backends and in every scenario.
- The page thread isn't what limits it: the map's page-thread time is 9% to 28% of each second, lower than in Chrome. Flutter's raster takes 25 to 33 ms at the 95th percentile.
- At a quarter of the pixels, Flutter displays 60 fps and the map 59 fps, and the raster takes 8 ms. The cost grows with the frame's pixels: CanvasKit's upload of each `ImageBitmap` into its WebGL context in Safari. That is the frame path of D441, not the thread of D440, and a Web Worker wouldn't remove it.

### Firefox 162 (task 4.3)

Firefox, installed for the spike, ran the `--wasm` build as JavaScript with CanvasKit, as Safari did, so its three runs of the matrix are three runs of CanvasKit. Only the run on port 8082 was cross-origin isolated, and there `performance.now()` has 20 µs steps instead of 1 ms. The table shows that run; in the other two, map frames are within 2 fps of it and Flutter frames within 6 fps. Firefox displays at 120 Hz.

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Firefox 162 | canvaskit | | empty | 120.0 | | 10.0 | | | | | | | | |
| Firefox 162 | canvaskit | webgpu | pitch0 | 90.3 | 293 | 17.0 | 30.1 | 301/301 | 1 | 2.6/4.5 | 444 | 0.7 | 1.3/4.0 | n/a |
| Firefox 162 | canvaskit | webgpu | pitch60 | 81.5 | 366 | 17.4 | 27.2 | 272/272 | 1 | 6.0/9.9 | 565 | 0.7 | 1.1/3.5 | n/a |
| Firefox 162 | canvaskit | webgpu | terrain | 92.2 | 246 | 17.0 | 30.7 | 267/307 | 1 | 2.2/4.0 | 442 | 0.7 | 1.1/3.9 | n/a |
| Firefox 162 | canvaskit | webgpu | globe | 93.7 | 255 | 16.9 | 31.2 | 312/312 | 1 | 1.9/2.9 | 416 | 0.7 | 1.0/3.8 | n/a |
| Firefox 162 | canvaskit | webgl | pitch0 | 54.2 | 271 | 33.4 | 27.1 | 271/271 | 1 | 2.2/3.5 | 840 | 0.7 | 1.2/3.5 | n/a |
| Firefox 162 | canvaskit | webgl | pitch60 | 44.8 | 223 | 41.7 | 22.4 | 224/224 | 1 | 6.1/9.2 | 870 | 0.7 | 1.2/3.5 | n/a |
| Firefox 162 | canvaskit | webgl | terrain | 59.3 | 296 | 26.4 | 29.6 | 257/296 | 1 | 1.9/3.5 | 828 | 0.7 | 1.1/3.5 | n/a |
| Firefox 162 | canvaskit | webgl | globe | 58.4 | 292 | 32.1 | 29.2 | 292/292 | 1 | 1.5/2.2 | 833 | 0.7 | 1.0/3.5 | n/a |

- No configuration passes: map frames 22 to 31 fps, and Flutter 45 to 94 fps of 120.
- The page thread limits it, and the cost is the frame path. `transferToImageBitmap` takes 10 to 13 ms of page-thread time per map frame with WebGPU and 25 to 31 ms with WebGL2, against under 0.1 ms in Chrome; the render takes 2 to 6 ms. With WebGL2 the driver's services take 830 to 870 ms of each second.
- Unlike Safari's upload cost, this cost is on the page thread. A Web Worker that calls `transferToImageBitmap` would take it off the page thread, but the worker would then spend it, so it would limit the map's frame rate there: about 75 fps with WebGPU and about 30 fps with WebGL2, if the cost were the same in a worker.

The first attempts stalled after one configuration: `location.assign`, called through a `js_interop` binding of `location.assign`, didn't load the next page in Firefox, and Firefox stopped drawing its window while VS Code covered it. The runner (`tool/run_firefox.sh`) now navigates through the driver and brings Firefox to the front.

### Phones (task 4.4)

iPhone 13, iOS 18.7, Safari 27.2 (CanvasKit), over the LAN, with the map filling Safari's viewport in portrait at pixel ratio 3, and `hz=60`. WebGPU failed to start: mln-rs reported "No adapter found", so only WebGL2 ran. The raw lines are in `results/iphone-results.txt`.

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Safari 27.2 | canvaskit | | empty | 60.0 | | 17.0 | | | | | | | | |
| Safari 27.2 | canvaskit | webgl | pitch0 | 47.8 | 200 | 44.0 | 23.9 | 68/239 | 1 | 12.0/34.0 | 701 | 11.0 | 5.0/4.0 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch60 | 30.1 | 174 | 72.0 | 14.6 | 0/146 | 1 | 26.0/55.0 | 728 | 11.0 | 6.0/5.0 | n/a |
| Safari 27.2 | canvaskit | webgl | terrain | 34.7 | 187 | 66.0 | 17.1 | 27/171 | 1 | 20.0/54.0 | 708 | 11.0 | 6.0/6.0 | n/a |
| Safari 27.2 | canvaskit | webgl | globe | 36.2 | 137 | 70.0 | 18.1 | 46/181 | 1 | 28.0/59.0 | 780 | 10.0 | 2.0/4.0 | n/a |

- No scenario passes the map threshold: map frames 15 to 24 fps, Flutter 30 to 48 fps. Mobile results don't count toward the threshold (D444).
- Here the page thread limits it. The map's page-thread time is 701 to 780 ms per second, and a render takes 12 to 28 ms at the median. The markers' positions take 10 to 11 ms per frame, against 0.4 ms in Chrome on the Mac. Flutter's raster takes 4 to 6 ms at the 95th percentile, so the upload cost that limits Safari on the Mac is lower here, at this smaller map.
- Most map frames on the phone were partial: tiles hadn't loaded during the pan.

The Pixel 4a wasn't connected, so Chrome on Android didn't run.

## Result (task 5.1)

The user reviewed this result on 2026-12-09.

| Browser | Map ≥ 30 fps | Flutter at the display rate | Passes |
| --- | --- | --- | --- |
| Chrome 158 | every configuration (81 to 120 fps) | every configuration but CanvasKit with WebGL2 at pitch 60 (82 to 85 fps) | yes: at pitch 60 with WebGL2, skwasm and CanvasKit with WebGPU pass |
| Safari 27.2 | no configuration (20 to 24 fps) | no configuration (36 to 39 fps of 60) | no |
| Firefox 162 | WebGPU at pitch 0, terrain and globe in some runs (28 to 31 fps); not pitch 60 or WebGL2 (22 to 30 fps) | no configuration (45 to 94 fps of 120) | no |

- Chrome passes, so the page thread passes in Chrome. The map's page-thread time is 21% to 65% of each second, with no long tasks.
- Safari fails in every configuration at 1440x860, with both backends. The page thread isn't what limits it: the map's page-thread time is 9% to 28% of each second. Flutter's raster takes 25 to 33 ms at the 95th percentile, and a map of a quarter of the pixels passes (59 map fps, 60 Flutter fps). The cost is CanvasKit's upload of each `ImageBitmap` (D441), and a map in a Web Worker would pay it too.
- Firefox fails in every configuration, with both backends. There the page thread limits it, because `transferToImageBitmap` takes 10 to 13 ms (WebGPU) and 25 to 31 ms (WebGL2) of page-thread time per map frame. This is the only result in which a Web Worker would help on the desktop: it would keep Flutter at the display rate, though the map's frame rate would still be limited by that cost in the worker.
- In the configuration that fails in Chrome (CanvasKit, WebGL2, pitch 60), the driver's time per map frame is a 3.1 ms render at the median and 0.4 ms for the markers, with 333 to 356 ms of page-thread time per second.
- On the iPhone 13 (not required), the page thread limits it: 701 to 780 ms of each second, with renders of 12 to 28 ms at the median and markers at 10 ms per frame.

## Next step (task 5.2)

The user agreed on 2026-12-09 to a spike that presents the map in a canvas element of its own (`HtmlElementView`), with no `ImageBitmap`, before the change that adds web to mapigrade. It removes both costs that fail the threshold: CanvasKit's upload in Safari and `transferToImageBitmap` in Firefox. The spike checks whether it passes the threshold of D444 in Chrome, Safari and Firefox, and whether Flutter can draw overlays at the camera of the displayed map frame. If it fails, a Web Worker spike is the next step for Firefox only, because a Web Worker doesn't remove Safari's upload cost.
