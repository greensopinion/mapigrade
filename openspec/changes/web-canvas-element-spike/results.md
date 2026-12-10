# Results

The spike's code was on branch `experiment-web-page-thread-spike`, in `web_spike/`. We never committed it and deleted the branch on 2026-12-10; the add-web-map change moved its benchmark and alignment scripts into `packages/test_harness/tool/web/`. It uses the FFI and Flutter builds of the page-thread spike (`web-page-thread-spike`, results.md). Raw result lines are in `results/`. Screenshots aren't in git; the user keeps them locally in `docs-local/web-spikes/web-canvas-element-spike/`.

## Canvas element path (tasks 1.1 and 1.2)

- The driver's `present: "canvas"` creates an `HTMLCanvasElement` at the map's size times the pixel ratio, with its CSS size at the logical size, and attaches the render session to it with the `callerGraphicsThread` driver. `frame()` returns the view and marker positions of the newest rendered frame, with no bitmap.
- The app (`present=canvas`, the default) registers the element with `ui_web.platformViewRegistry`, shows it with `HtmlElementView`, and draws the markers in a `CustomPaint` above it. `present=bitmap` keeps the page-thread spike's path.
- The check page (`driver_check.html?present=canvas`) showed the map in Chrome with each backend (`canvas-check-webgpu.png`, `canvas-check-webgl.png`), and the app showed the map and markers with CanvasKit and skwasm (`app-canvaskit-canvas.png`, `app-skwasm-canvas.png`).

## Frame path in Safari and Firefox (task 2.1)

| Browser | Backend | Frames display | Screenshot |
| --- | --- | --- | --- |
| Safari 27.2 | WebGPU | yes, with the page-thread spike's mln-rs defect: 3D buildings drawn as gray noise in parts of the map | `safari-canvas-webgpu.png` |
| Safari 27.2 | WebGL2 | yes | `safari-canvas-webgl.png` |
| Firefox 162 | WebGPU | yes | `firefox-canvas-webgpu.png` |
| Firefox 162 | WebGL2 | yes | `firefox-canvas-webgl.png` |

## Alignment measurement (tasks 3.1 and 3.2)

- With `align=1`, the style gets a GeoJSON circle layer with the 100 marker points as magenta dots (radius 3), and Flutter draws a green ring (radius 9, stroke 3) around each point. At rest each ring is centered on its dot.
- `tool/record_pan.sh` waits for the benchmark's "measured pan" line and records the main display (the built-in display) for 10 s with ffmpeg (`avfoundation`, `bgr0` pixels, scaled to logical resolution, lossless H.264 RGB), at 60 frames per second. `tool/align.py` finds the dots and rings in each recorded frame and reports the frame's median ring-to-dot distance. `tool/align_chrome.sh` and `tool/align_browser.sh` run one pan and its recording in Chrome, Safari or Firefox.
- The first version took the largest distance per frame. In Chrome, 15 of 524 frames were over 1 px, each from a single ring while the frame's other rings were at 0.1 to 0.4 px: rings cut by the map's edge or by another ring. The script and D448 now use the median, which leaves those out.
- With `stale=1`, Flutter draws each frame's markers at the previous map frame's positions. The script then reported a median offset of 4.17 px in every frame: one map frame of the 500 px/s pan at 120 fps. The measurement detects a lag of one frame.

## Runs (tasks 4.1 to 4.3)

Each run is the pan of the page-thread spike's D444 with 100 markers and a 1440x860 map at pixel ratio 2 on the Mac's built-in display (120 Hz), in canvas element mode. The columns are those of the page-thread spike's results; there is no `transferToImageBitmap` or `createImageFromImageBitmap` time. Safari limits `requestAnimationFrame` to 60 Hz on this display, so its Missed column, counted at 120 Hz, has no meaning; compare its Flutter fps with 60.

### Chrome 158 (task 4.1)

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Chrome 158 | canvaskit | | empty | 120.0 | | 9.9 | | | | | | | | |
| Chrome 158 | canvaskit | webgpu | pitch0 | 119.9 | 1 | 9.8 | 119.7 | 1197/1197 | 1 | 1.9/2.6 | 294 | 0.4 | 0.8/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | pitch60 | 120.0 | 1 | 9.7 | 103.6 | 1036/1036 | 1 | 4.8/7.9 | 593 | 0.4 | 0.9/0.4 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | terrain | 120.0 | 1 | 9.5 | 119.8 | 1154/1198 | 1 | 1.6/2.8 | 269 | 0.5 | 0.8/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgpu | globe | 119.9 | 1 | 9.6 | 119.8 | 1198/1198 | 1 | 1.3/1.9 | 226 | 0.4 | 0.6/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | pitch0 | 119.9 | 1 | 9.4 | 119.7 | 1197/1197 | 1 | 1.9/2.5 | 292 | 0.4 | 0.8/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | pitch60 | 112.1 | 79 | 16.4 | 108.0 | 1080/1080 | 1 | 3.6/5.9 | 481 | 0.4 | 0.8/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | terrain | 119.9 | 1 | 9.7 | 119.7 | 1153/1197 | 1 | 1.6/2.7 | 268 | 0.4 | 0.8/0.3 | 0 (0 ms) |
| Chrome 158 | canvaskit | webgl | globe | 120.1 | 0 | 9.6 | 120.0 | 1200/1200 | 1 | 1.2/1.8 | 213 | 0.4 | 0.6/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | | empty | 120.0 | | 10.0 | | | | | | | | |
| Chrome 158 | skwasm | webgpu | pitch0 | 120.0 | 1 | 9.5 | 119.9 | 1199/1199 | 1 | 1.9/2.4 | 292 | 0.4 | 0.4/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | webgpu | pitch60 | 119.9 | 1 | 9.7 | 108.6 | 1086/1086 | 1 | 4.7/7.8 | 617 | 0.4 | 0.5/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgpu | terrain | 119.9 | 1 | 9.5 | 119.8 | 1154/1198 | 1 | 1.6/2.7 | 265 | 0.5 | 0.4/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | webgpu | globe | 119.9 | 1 | 9.5 | 119.8 | 1198/1198 | 1 | 1.3/1.8 | 220 | 0.4 | 0.4/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | pitch0 | 119.9 | 1 | 9.8 | 119.8 | 1198/1198 | 1 | 2.0/2.5 | 295 | 0.4 | 0.4/0.4 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | pitch60 | 102.2 | 178 | 16.8 | 101.2 | 1012/1012 | 1 | 3.5/5.9 | 437 | 0.4 | 0.4/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | terrain | 119.9 | 1 | 9.7 | 119.8 | 1154/1198 | 1 | 1.5/2.4 | 260 | 0.4 | 0.4/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm | webgl | globe | 120.1 | 0 | 9.4 | 120.0 | 1200/1200 | 1 | 1.2/1.7 | 214 | 0.4 | 0.4/0.3 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | | empty | 120.0 | | 9.9 | | | | | | | | |
| Chrome 158 | skwasm (isolated) | webgpu | pitch0 | 119.9 | 1 | 9.5 | 119.8 | 1198/1198 | 1 | 1.9/2.4 | 290 | 0.4 | 0.4/3.3 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgpu | pitch60 | 120.0 | 1 | 9.9 | 110.2 | 1102/1102 | 1 | 4.9/7.5 | 633 | 0.4 | 0.4/8.3 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgpu | terrain | 119.9 | 1 | 9.6 | 119.7 | 1152/1197 | 1 | 1.6/2.7 | 265 | 0.5 | 0.4/3.5 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgpu | globe | 119.9 | 1 | 9.7 | 119.8 | 1198/1198 | 1 | 1.4/1.8 | 226 | 0.4 | 0.4/2.6 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | pitch0 | 120.0 | 1 | 8.9 | 119.9 | 1199/1199 | 1 | 1.9/2.4 | 287 | 0.4 | 0.4/3.2 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | pitch60 | 83.9 | 358 | 16.8 | 82.4 | 824/824 | 1 | 5.3/6.9 | 458 | 0.4 | 0.4/7.8 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | terrain | 120.0 | 1 | 8.8 | 119.9 | 1154/1199 | 1 | 1.5/2.5 | 256 | 0.4 | 0.3/3.3 | 0 (0 ms) |
| Chrome 158 | skwasm (isolated) | webgl | globe | 120.0 | 1 | 9.0 | 119.9 | 1199/1199 | 1 | 1.2/1.7 | 211 | 0.4 | 0.3/2.5 | 0 (0 ms) |

- With WebGPU, Flutter displays at 120 fps and the map at 104 to 120 fps in every scenario and renderer.
- With WebGL2 at pitch 60, Flutter drops to 112 (CanvasKit), 102 (skwasm) and 84 fps (isolated skwasm), as CanvasKit did with bitmaps in the page-thread spike. The configuration passes because WebGPU passes in the same browser and renderer.
- Without the `ImageBitmap`, the map's page-thread time hardly changes in Chrome: `transferToImageBitmap` took under 0.1 ms there.

### Safari 27.2 (task 4.1)

Safari ran the `--wasm` build as JavaScript with CanvasKit, as in the page-thread spike, so its three runs of the matrix are three runs of CanvasKit. The table shows the third; in the other two, map frames are within 1 fps of it.

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Safari 27.2 | canvaskit | | empty | 60.0 | | 17.5 | | | | | | | | |
| Safari 27.2 | canvaskit | webgpu | pitch0 | 60.0 | 599 | 17.8 | 59.9 | 599/599 | 1 | 1.7/2.6 | 145 | 0.5 | 1.1/0.3 | n/a |
| Safari 27.2 | canvaskit | webgpu | pitch60 | 60.0 | 598 | 17.9 | 59.8 | 598/598 | 1 | 4.2/7.1 | 314 | 0.5 | 1.1/0.2 | n/a |
| Safari 27.2 | canvaskit | webgpu | terrain | 60.1 | 600 | 17.8 | 60.0 | 557/600 | 1 | 1.4/2.8 | 134 | 0.6 | 1.2/0.2 | n/a |
| Safari 27.2 | canvaskit | webgpu | globe | 60.0 | 599 | 17.9 | 59.9 | 599/599 | 1 | 1.3/2.9 | 131 | 0.5 | 0.9/0.3 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch0 | 60.0 | 599 | 17.9 | 59.9 | 599/599 | 1 | 1.8/2.5 | 148 | 0.5 | 1.1/0.2 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch60 | 60.0 | 599 | 17.3 | 59.9 | 599/599 | 1 | 4.7/6.5 | 335 | 0.5 | 1.1/0.3 | n/a |
| Safari 27.2 | canvaskit | webgl | terrain | 60.0 | 599 | 17.5 | 59.8 | 554/598 | 1 | 1.7/2.8 | 148 | 0.6 | 1.1/0.3 | n/a |
| Safari 27.2 | canvaskit | webgl | globe | 60.0 | 599 | 17.9 | 59.9 | 599/599 | 1 | 1.2/2.7 | 127 | 0.5 | 1.7/0.4 | n/a |

- Every configuration passes: Flutter at 60 fps, the map at 59.1 to 60 fps, with both backends, at the full 1440x860 size. With bitmaps the map reached 20 to 24 fps.
- Flutter's raster takes 0.2 to 1 ms at the 95th percentile, down from 25 to 33 ms with bitmaps.

### Firefox 162 (task 4.1)

Firefox also ran the `--wasm` build as CanvasKit. The table shows the run on port 8082, which was cross-origin isolated and has finer timer steps; in the other two, map frames are within 3 fps of it.

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Firefox 162 | canvaskit | | empty | 120.0 | | 10.0 | | | | | | | | |
| Firefox 162 | canvaskit | webgpu | pitch0 | 120.0 | 1 | 9.9 | 119.8 | 1198/1198 | 1 | 2.0/3.0 | 334 | 0.6 | 0.9/0.2 | n/a |
| Firefox 162 | canvaskit | webgpu | pitch60 | 120.1 | 0 | 9.8 | 101.0 | 1010/1010 | 1 | 4.9/8.1 | 615 | 0.5 | 0.8/0.2 | n/a |
| Firefox 162 | canvaskit | webgpu | terrain | 119.5 | 3 | 9.3 | 119.0 | 1145/1190 | 1 | 1.6/3.1 | 301 | 0.6 | 0.9/0.2 | n/a |
| Firefox 162 | canvaskit | webgpu | globe | 119.7 | 5 | 9.0 | 119.2 | 1192/1192 | 1 | 1.3/2.1 | 248 | 0.6 | 0.7/0.2 | n/a |
| Firefox 162 | canvaskit | webgl | pitch0 | 120.1 | 1 | 8.8 | 118.0 | 1180/1180 | 1 | 1.7/2.5 | 293 | 0.6 | 0.9/0.2 | n/a |
| Firefox 162 | canvaskit | webgl | pitch60 | 119.6 | 6 | 9.0 | 94.4 | 944/944 | 1 | 5.0/7.5 | 562 | 0.6 | 1.0/0.3 | n/a |
| Firefox 162 | canvaskit | webgl | terrain | 120.0 | 1 | 9.0 | 119.6 | 1152/1196 | 1 | 1.6/2.9 | 296 | 0.6 | 0.9/0.2 | n/a |
| Firefox 162 | canvaskit | webgl | globe | 120.1 | 1 | 9.0 | 119.9 | 1199/1199 | 1 | 1.2/1.8 | 234 | 0.6 | 0.7/0.2 | n/a |

- Every configuration passes: Flutter at 119 to 120 fps, the map at 92 to 120 fps. With bitmaps the map reached 22 to 31 fps, and Flutter 45 to 94 fps.
- The map's page-thread time is 234 to 615 ms per second, down from 413 to 873 ms with bitmaps.

### Alignment (task 4.2)

Pitch 0 and the globe, each browser, renderer and backend, on port 8080 (CanvasKit), 8081 (skwasm) and 8082 (isolated skwasm) in Chrome, and port 8080 in Safari and Firefox, whose other ports ran the same CanvasKit build. The recording ran in the same runs, so the frame rates differ a little from the tables above. The first isolated skwasm run with WebGPU at pitch 0 recorded no frames with three pairs; the table shows its rerun.

| Browser | Renderer | Backend | Scenario | Flutter fps | Map fps | Frames measured | Pairs per frame | Median offset px p50/p95/max | Frames over 1 px |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Chrome 158 | canvaskit | webgpu | pitch0 | 119.8 | 119.6 | 478 | 14.2 | 0.13/0.18/0.21 | 0 |
| Chrome 158 | canvaskit | webgpu | globe | 120.1 | 120 | 594 | 21.6 | 0.14/0.19/0.25 | 0 |
| Chrome 158 | canvaskit | webgl | pitch0 | 120.1 | 120 | 500 | 14.0 | 0.13/0.19/0.21 | 0 |
| Chrome 158 | canvaskit | webgl | globe | 120 | 119.9 | 597 | 21.6 | 0.14/0.19/0.22 | 0 |
| Chrome 158 | skwasm | webgpu | pitch0 | 119.8 | 119.7 | 501 | 14.1 | 0.13/0.19/0.24 | 0 |
| Chrome 158 | skwasm | webgpu | globe | 120.0 | 119.9 | 584 | 21.6 | 0.15/0.20/0.23 | 0 |
| Chrome 158 | skwasm | webgl | pitch0 | 120.1 | 120.0 | 512 | 14.1 | 0.13/0.18/0.21 | 0 |
| Chrome 158 | skwasm | webgl | globe | 119.9 | 119.8 | 597 | 21.6 | 0.14/0.18/0.21 | 0 |
| Chrome 158 | skwasm (isolated) | webgpu | pitch0 | 120.1 | 120.0 | 497 | 14.1 | 4.16/4.71/5.05 | 497 |
| Chrome 158 | skwasm (isolated) | webgpu | globe | 120.0 | 119.9 | 593 | 21.6 | 3.14/3.86/4.18 | 563 |
| Chrome 158 | skwasm (isolated) | webgl | pitch0 | 120.0 | 119.9 | 512 | 14.1 | 4.18/4.49/4.73 | 512 |
| Chrome 158 | skwasm (isolated) | webgl | globe | 119.9 | 119.8 | 592 | 21.6 | 3.15/3.94/4.64 | 561 |
| Safari 27.2 | canvaskit | webgpu | pitch0 | 60 | 59.9 | 512 | 14.1 | 0.14/0.19/0.21 | 0 |
| Safari 27.2 | canvaskit | webgpu | globe | 60 | 59.9 | 600 | 21.6 | 0.15/0.18/0.22 | 0 |
| Safari 27.2 | canvaskit | webgl | pitch0 | 60 | 59.9 | 497 | 14.1 | 0.14/0.18/0.21 | 0 |
| Safari 27.2 | canvaskit | webgl | globe | 60 | 59.9 | 600 | 21.6 | 0.14/0.19/0.23 | 0 |
| Firefox 162 | canvaskit | webgpu | pitch0 | 119.7 | 115.6 | 511 | 13.7 | 0.14/0.19/0.24 | 0 |
| Firefox 162 | canvaskit | webgpu | globe | 119.8 | 118.1 | 594 | 21.1 | 0.15/0.19/0.24 | 0 |
| Firefox 162 | canvaskit | webgl | pitch0 | 119.2 | 116.6 | 514 | 13.7 | 0.14/0.19/0.21 | 0 |
| Firefox 162 | canvaskit | webgl | globe | 119.9 | 118.9 | 599 | 21.1 | 0.15/0.19/0.23 | 0 |

- The markers are aligned in Chrome with CanvasKit and with skwasm without isolation, in Safari and in Firefox: the median offset is at most 0.25 px in every recorded frame.
- With skwasm on a Web Worker (cross-origin isolated), the markers are one frame behind the map in every recorded frame: 3.1 to 4.2 px at the median, which is one frame of the pan at 120 fps (4.17 px) and less on the globe, where the markers move less. Flutter's skwasm output reaches the screen one rendering update after the map's canvas.

### iPhone 13 (task 4.3)

iPhone 13, iOS 18.7, Safari 27.2 (CanvasKit), over the LAN, a 380x640 map at pixel ratio 3, WebGL2 only (WebGPU has no adapter there), with `hz=60`.

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Interval p95 ms | Map fps | Full frames | Lag (frames) | Render ms p50/p95 | Between-frame services ms/s | Markers ms | Build/raster ms p95 | Long tasks |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Safari 27.2 | canvaskit | webgl | pitch0 | 46.3 | 219 | 47.0 | 22.8 | 73/228 | 1 | 12.0/34.0 | 605 | 9.0 | 5.0/1.0 | n/a |
| Safari 27.2 | canvaskit | webgl | pitch60 | 26.0 | 156 | 88.0 | 12.5 | 7/125 | 1 | 30.0/73.0 | 706 | 11.0 | 7.0/2.0 | n/a |
| Safari 27.2 | canvaskit | webgl | terrain | 30.1 | 169 | 75.0 | 14.8 | 20/148 | 1 | 24.0/59.0 | 699 | 12.0 | 6.0/2.0 | n/a |
| Safari 27.2 | canvaskit | webgl | globe | 32.3 | 162 | 79.0 | 16.1 | 45/161 | 1 | 41.0/66.0 | 767 | 10.0 | 3.0/1.0 | n/a |

- No configuration passes: the map at 12 to 23 fps, Flutter at 26 to 46 fps, close to the page-thread spike's bitmap results (15 to 24 map fps).
- The page thread limits it, as with bitmaps: the map takes 605 to 767 ms of each second. A render takes 12 to 41 ms at the median, and the 100 markers' positions take 9 to 12 ms per frame (0.4 ms on the Mac).

## Result (task 5.1)

The user reviewed this result on 2026-12-09.

| Browser | Map ≥ 30 fps | Flutter at the display rate | Markers aligned | Passes |
| --- | --- | --- | --- | --- |
| Chrome 158 | every configuration (82 to 120 fps) | every configuration with WebGPU; not WebGL2 at pitch 60 (84 to 112 fps) | yes, except skwasm on a Web Worker (one frame behind) | yes, except isolated skwasm |
| Safari 27.2 | every configuration (59 to 60 fps) | every configuration (60 fps) | yes | yes |
| Firefox 162 | every configuration (92 to 120 fps) | every configuration (119 to 120 fps) | yes | yes |

- The canvas element passes the threshold in all three desktop browsers, with both backends and in every scenario. It removes the two costs of the bitmap path: CanvasKit's upload in Safari and `transferToImageBitmap` in Firefox.
- Flutter's markers stay on the map's own markers (median offset at most 0.25 px), so the event loop order of D447 holds: a map frame rendered before Flutter's frame callback is shown with Flutter's frame.
- The exception is skwasm on a Web Worker, which only runs when the page is cross-origin isolated (COOP and COEP headers, which the app's host sets). There Flutter's frame reaches the screen one rendering update after the map's canvas, and the markers are one frame behind the map. The page-thread spike's bitmap path doesn't have this problem, because the map frame is part of Flutter's frame.
- On the iPhone 13 (not required), the page thread limits both paths: the render and the marker positions take most of each second.

## Next step (task 5.2)

The user agreed on 2026-12-09 to the change that adds web to mapigrade with the map on the page thread, presented in a canvas element of its own (`HtmlElementView`), with markers and children drawn by Flutter above it. With skwasm on a Web Worker (a cross-origin isolated page), the markers are one frame behind the map; the user chose to document this limitation rather than work around it.
