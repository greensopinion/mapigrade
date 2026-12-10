# Results of the add-web-map change

## Frame rate during a continuous pan (task 4.3)

The test harness's `WEB_BENCHMARK` page (`tool/web/run_*.sh`) on the reference Mac: a MacBook Pro with an M2 Max, its built-in display at 120 Hz, the browser window at 1512x917 logical pixels with a pixel ratio of 2. The camera moves east over central London and Essex by 500 logical pixels per second, one jump per Flutter frame, for 30 s after a warm-up pan over the same path, with 100 markers. "Missed" counts Flutter frame intervals longer than 1.5 refresh intervals. "Render ms" is the mean time of a map render on the page thread.

### Chrome

2026-12-10:

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Flutter interval ms p50/p95/p99 | Map fps | Map interval ms p50/p95/p99 | Render ms | Build/raster ms p95 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Chrome 158 | canvaskit |  | empty | 120.0 | 1 | 8.3/10.1/10.3 |||| |
| Chrome 158 | canvaskit | webgpu | pitch0 | 120.0 | 0 | 8.3/10.3/10.4 | 120.0 | 8.3/10.7/11.8 | 0.5 | 0.8/0.3 |
| Chrome 158 | canvaskit | webgpu | pitch60 | 115.4 | 121 | 8.3/10.3/17.6 | 115.4 | 8.1/14.4/20.4 | 2.0 | 0.9/0.3 |
| Chrome 158 | canvaskit | webgpu | terrain | 120.0 | 1 | 8.3/9.9/10.3 | 120.0 | 8.3/10.4/11.5 | 0.5 | 0.8/0.3 |
| Chrome 158 | canvaskit | webgpu | globe | 120.0 | 1 | 8.3/9.9/10.3 | 120.0 | 8.3/10.0/10.8 | 0.4 | 0.9/0.3 |
| Chrome 158 | canvaskit | webgl | pitch0 | 120.0 | 0 | 8.3/9.7/10.3 | 120.0 | 8.3/9.9/10.8 | 0.5 | 0.8/0.3 |
| Chrome 158 | canvaskit | webgl | pitch60 | 105.9 | 421 | 8.3/16.7/17.2 | 105.9 | 8.6/14.7/17.1 | 1.4 | 0.9/0.3 |
| Chrome 158 | canvaskit | webgl | terrain | 120.0 | 1 | 8.3/9.6/10.3 | 120.0 | 8.3/10.0/10.9 | 0.5 | 0.8/0.3 |
| Chrome 158 | canvaskit | webgl | globe | 120.0 | 1 | 8.3/9.7/10.3 | 120.0 | 8.3/9.9/10.8 | 0.4 | 0.9/0.3 |
| Chrome 158 | skwasm |  | empty | 120.0 | 1 | 8.3/10.1/10.4 |||| |
| Chrome 158 | skwasm | webgpu | pitch0 | 120.0 | 1 | 8.3/10.1/10.3 | 120.0 | 8.3/10.4/12.6 | 0.5 | 0.4/0.3 |
| Chrome 158 | skwasm | webgpu | pitch60 | 117.9 | 55 | 8.3/9.5/16.5 | 117.9 | 8.1/14.5/19.3 | 1.8 | 0.5/0.3 |
| Chrome 158 | skwasm | webgpu | terrain | 120.0 | 1 | 8.3/9.1/9.3 | 120.0 | 8.3/9.6/11.1 | 0.5 | 0.4/0.2 |
| Chrome 158 | skwasm | webgpu | globe | 120.0 | 0 | 8.3/9.0/9.3 | 120.0 | 8.3/9.4/11.9 | 0.4 | 0.4/0.3 |
| Chrome 158 | skwasm | webgl | pitch0 | 120.0 | 1 | 8.3/9.1/9.3 | 120.0 | 8.3/9.3/10.2 | 0.5 | 0.4/0.3 |
| Chrome 158 | skwasm | webgl | pitch60 | 105.5 | 433 | 8.3/16.7/17.1 | 105.5 | 8.7/14.5/16.9 | 1.4 | 0.5/0.3 |
| Chrome 158 | skwasm | webgl | terrain | 120.0 | 1 | 8.3/9.9/10.3 | 120.0 | 8.3/10.1/11.3 | 0.5 | 0.4/0.2 |
| Chrome 158 | skwasm | webgl | globe | 120.0 | 1 | 8.3/10.0/10.3 | 120.0 | 8.3/10.1/10.7 | 0.4 | 0.5/0.3 |
| Chrome 158 | skwasm (isolated) |  | empty | 120.0 | 1 | 8.3/9.9/10.3 |||| |
| Chrome 158 | skwasm (isolated) | webgpu | pitch0 | 120.0 | 1 | 8.3/10.2/10.3 | 120.0 | 8.3/10.6/12.8 | 0.5 | 0.4/3.7 |
| Chrome 158 | skwasm (isolated) | webgpu | pitch60 | 117.4 | 67 | 8.3/10.3/16.7 | 117.4 | 8.1/14.8/20.5 | 1.9 | 0.7/12.1 |
| Chrome 158 | skwasm (isolated) | webgpu | terrain | 120.0 | 0 | 8.3/10.3/10.3 | 120.0 | 8.3/10.4/11.7 | 0.5 | 0.4/3.8 |
| Chrome 158 | skwasm (isolated) | webgpu | globe | 120.0 | 1 | 8.3/10.2/10.3 | 120.0 | 8.3/10.3/13.2 | 0.4 | 0.4/3.0 |
| Chrome 158 | skwasm (isolated) | webgl | pitch0 | 120.0 | 1 | 8.3/10.2/10.3 | 120.0 | 8.3/10.3/11.6 | 0.5 | 0.4/3.4 |
| Chrome 158 | skwasm (isolated) | webgl | pitch60 | 103.9 | 484 | 8.3/16.7/18.0 | 103.9 | 8.9/14.7/16.8 | 1.4 | 0.5/7.9 |
| Chrome 158 | skwasm (isolated) | webgl | terrain | 120.0 | 1 | 8.3/10.2/10.3 | 120.0 | 8.3/10.3/11.4 | 0.5 | 0.4/3.6 |
| Chrome 158 | skwasm (isolated) | webgl | globe | 120.0 | 0 | 8.3/10.1/10.3 | 120.0 | 8.3/10.4/13.4 | 0.4 | 0.5/2.9 |

Every configuration meets the scenario "Continuous pan in a browser" with both backends: the map's frame rate is at least 104 fps, and Flutter's median frame interval is 8.3 ms, the display's 120 Hz. At pitch 60, frames that take longer than one refresh interval lower both rates to 104 to 118 fps, more with WebGL2 than with WebGPU. With terrain, a render takes 0.5 ms, as at pitch 0 and less than at pitch 60 without terrain. A screenshot of the terrain run shows the map pitched with terrain, with fewer labels than at pitch 60 without terrain; we didn't find out why the render is faster.

### Safari

2026-12-10:

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Flutter interval ms p50/p95/p99 | Map fps | Map interval ms p50/p95/p99 | Render ms | Build/raster ms p95 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Safari 27.2 | canvaskit |  | empty | 60.0 | 1800 | 17.0/18.0/19.0 |||| |
| Safari 27.2 | canvaskit | webgpu | pitch0 | 60.0 | 1798 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/22.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgpu | pitch60 | 59.7 | 1732 | 17.0/19.0/26.0 | 59.7 | 17.0/23.0/27.0 | 1.3 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgpu | terrain | 60.0 | 1798 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/22.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgpu | globe | 60.0 | 1796 | 17.0/18.0/18.0 | 59.9 | 17.0/19.0/20.0 | 0.5 | 2.0/1.0 |
| Safari 27.2 | canvaskit | webgl | pitch0 | 60.0 | 1797 | 17.0/18.0/18.0 | 60.0 | 17.0/20.0/22.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgl | pitch60 | 60.0 | 1798 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/21.0 | 1.2 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgl | terrain | 60.0 | 1799 | 17.0/18.0/18.0 | 60.0 | 17.0/20.0/22.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgl | globe | 60.0 | 1799 | 17.0/18.0/18.0 | 60.0 | 17.0/20.0/22.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit |  | empty | 60.0 | 1800 | 17.0/18.0/19.0 |||| |
| Safari 27.2 | canvaskit | webgpu | pitch0 | 60.0 | 1795 | 17.0/18.0/18.0 | 60.0 | 17.0/20.0/23.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgpu | pitch60 | 59.6 | 1721 | 17.0/19.0/26.0 | 59.4 | 17.0/24.0/27.0 | 1.3 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgpu | terrain | 60.0 | 1797 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/21.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgpu | globe | 60.0 | 1796 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/20.0 | 0.5 | 2.0/1.0 |
| Safari 27.2 | canvaskit | webgl | pitch0 | 60.0 | 1798 | 17.0/18.0/18.0 | 60.0 | 17.0/20.0/21.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgl | pitch60 | 60.0 | 1798 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/21.0 | 1.2 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgl | terrain | 60.0 | 1797 | 17.0/18.0/18.0 | 60.0 | 17.0/20.0/21.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit | webgl | globe | 60.0 | 1799 | 17.0/18.0/18.0 | 60.0 | 17.0/19.0/21.0 | 0.5 | 1.0/1.0 |
| Safari 27.2 | canvaskit (isolated) |  | empty | 60.1 | 1800 | 16.7/17.9/18.6 |||| |
| Safari 27.2 | canvaskit (isolated) | webgpu | pitch0 | 60.0 | 1799 | 16.7/17.9/18.2 | 60.0 | 16.6/19.5/22.2 | 0.4 | 1.3/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgpu | pitch60 | 59.6 | 1728 | 16.7/18.9/24.5 | 59.6 | 16.5/22.7/27.2 | 1.3 | 1.1/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgpu | terrain | 60.0 | 1799 | 16.7/17.9/18.2 | 60.0 | 16.6/19.5/22.7 | 0.5 | 1.2/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgpu | globe | 59.9 | 1788 | 16.7/17.9/18.2 | 59.8 | 16.6/18.7/20.1 | 0.5 | 1.4/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgl | pitch0 | 60.0 | 1799 | 16.7/17.9/18.2 | 60.0 | 16.6/19.7/20.9 | 0.5 | 1.1/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgl | pitch60 | 60.0 | 1798 | 16.7/17.8/18.2 | 60.0 | 16.6/19.2/20.5 | 1.2 | 1.0/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgl | terrain | 60.0 | 1798 | 16.7/17.9/18.2 | 60.0 | 16.6/19.9/21.7 | 0.5 | 1.0/0.2 |
| Safari 27.2 | canvaskit (isolated) | webgl | globe | 60.0 | 1798 | 16.7/17.9/18.1 | 60.0 | 16.6/19.6/21.0 | 0.5 | 1.3/0.2 |

Every configuration meets the scenario "Continuous pan in a browser" with both backends: the map's frame rate is at least 59 fps. Safari runs `requestAnimationFrame` at 60 Hz on the 120 Hz display, so Flutter's median frame interval is 16.7 ms and "Missed" counts every frame. Flutter's loader enables skwasm only in Blink browsers by default (`wasmAllowList`), so on the skwasm ports Safari loaded the CanvasKit build; the third group of rows is the cross-origin isolated port, where Safari reports timings at a finer resolution.

### Firefox

2026-12-10:

| Browser | Renderer | Backend | Scenario | Flutter fps | Missed | Flutter interval ms p50/p95/p99 | Map fps | Map interval ms p50/p95/p99 | Render ms | Build/raster ms p95 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Firefox 162 | canvaskit |  | empty | 120.0 | 1 | 8.3/9.3/10.1 |||| |
| Firefox 162 | canvaskit | webgpu | pitch0 | 119.9 | 7 | 8.3/8.4/10.0 | 119.8 | 8.0/10.0/12.0 | 0.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgpu | pitch60 | 117.0 | 78 | 8.3/9.1/16.7 | 116.9 | 8.0/12.0/18.0 | 1.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgpu | terrain | 119.9 | 3 | 8.3/8.4/10.0 | 119.9 | 8.0/10.0/11.0 | 0.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgpu | globe | 119.9 | 3 | 8.3/8.4/9.9 | 119.8 | 8.0/10.0/11.0 | 0.4 | 2.0/1.0 |
| Firefox 162 | canvaskit | webgl | pitch0 | 120.0 | 2 | 8.3/8.4/10.1 | 119.9 | 8.0/10.0/11.0 | 0.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgl | pitch60 | 116.3 | 111 | 8.3/9.4/16.7 | 116.0 | 8.0/12.0/14.0 | 1.3 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgl | terrain | 120.0 | 2 | 8.3/8.4/9.9 | 119.9 | 8.0/10.0/11.0 | 0.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgl | globe | 120.0 | 2 | 8.3/8.4/9.8 | 119.9 | 8.0/10.0/11.0 | 0.3 | 2.0/1.0 |
| Firefox 162 | canvaskit |  | empty | 120.0 | 0 | 8.3/9.5/10.2 |||| |
| Firefox 162 | canvaskit | webgpu | pitch0 | 119.9 | 2 | 8.3/8.4/9.9 | 119.9 | 8.0/10.0/11.0 | 0.4 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgpu | pitch60 | 117.0 | 81 | 8.3/8.7/16.7 | 116.9 | 8.0/12.0/18.0 | 1.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgpu | terrain | 119.9 | 3 | 8.3/8.4/10.0 | 119.9 | 8.0/10.0/11.0 | 0.5 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgpu | globe | 119.9 | 4 | 8.3/8.4/10.0 | 119.9 | 8.0/9.0/11.0 | 0.3 | 2.0/1.0 |
| Firefox 162 | canvaskit | webgl | pitch0 | 120.0 | 2 | 8.3/8.4/9.6 | 119.9 | 8.0/9.0/10.0 | 0.4 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgl | pitch60 | 116.7 | 100 | 8.3/9.4/16.7 | 116.4 | 8.0/12.0/14.0 | 1.2 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgl | terrain | 119.9 | 2 | 8.3/8.4/9.9 | 119.9 | 8.0/10.0/11.0 | 0.4 | 1.0/1.0 |
| Firefox 162 | canvaskit | webgl | globe | 119.9 | 3 | 8.3/8.4/9.9 | 119.9 | 8.0/9.0/11.0 | 0.3 | 1.0/1.0 |
| Firefox 162 | canvaskit (isolated) |  | empty | 120.0 | 1 | 8.3/9.5/10.2 |||| |
| Firefox 162 | canvaskit (isolated) | webgpu | pitch0 | 119.9 | 2 | 8.3/8.4/9.9 | 119.9 | 8.3/9.4/11.4 | 0.4 | 0.8/0.2 |
| Firefox 162 | canvaskit (isolated) | webgpu | pitch60 | 116.9 | 84 | 8.3/8.6/16.7 | 116.8 | 8.2/11.8/18.8 | 1.5 | 0.9/0.2 |
| Firefox 162 | canvaskit (isolated) | webgpu | terrain | 119.9 | 4 | 8.3/8.4/9.8 | 119.9 | 8.3/9.7/10.8 | 0.5 | 0.9/0.2 |
| Firefox 162 | canvaskit (isolated) | webgpu | globe | 120.0 | 3 | 8.3/8.4/9.9 | 119.9 | 8.3/9.4/10.3 | 0.4 | 1.1/0.3 |
| Firefox 162 | canvaskit (isolated) | webgl | pitch0 | 119.9 | 3 | 8.3/8.4/9.8 | 119.9 | 8.3/9.2/10.3 | 0.4 | 0.8/0.2 |
| Firefox 162 | canvaskit (isolated) | webgl | pitch60 | 115.5 | 138 | 8.3/9.8/16.7 | 115.2 | 8.3/12.6/14.5 | 1.3 | 0.9/0.2 |
| Firefox 162 | canvaskit (isolated) | webgl | terrain | 120.0 | 2 | 8.3/8.4/9.8 | 119.9 | 8.3/9.5/10.6 | 0.4 | 0.7/0.1 |
| Firefox 162 | canvaskit (isolated) | webgl | globe | 120.0 | 2 | 8.3/8.4/9.9 | 119.9 | 8.3/9.1/10.5 | 0.3 | 0.9/0.2 |

Every configuration meets the scenario "Continuous pan in a browser" with both backends: the map's frame rate is at least 115 fps, and Flutter's median frame interval is 8.3 ms. As in Safari, Firefox loaded the CanvasKit build on the skwasm ports. Firefox reports timings outside a cross-origin isolated page in whole milliseconds.

## Marker alignment (task 4.4)

`tool/web/align.sh` on the reference Mac: the `WEB_BENCHMARK` page with `align=1` pans at pitch 0 with WebGPU for 10 s, the map draws a magenta dot and Flutter a green ring at each of 100 coordinates, and `align.py` measures the median dot-to-ring distance of each frame of a recording of the display at logical resolution (1 logical pixel is 2 physical pixels). At 500 logical pixels per second and 120 Hz, one frame is 4.2 logical pixels.

| Browser | Renderer | Frames | Median offset per frame, logical px p50/p95/max | Frames over 1 px |
| --- | --- | --- | --- | --- |
| Chrome 158 | CanvasKit | 510 | 0.22/0.27/0.34 | 0 |
| Chrome 158 | skwasm | 520 | 0.22/0.27/0.32 | 0 |
| Chrome 158 | skwasm, cross-origin isolated | 519 | 3.85/4.32/4.47 | 519 |
| Safari 27.2 | CanvasKit | 511 | 0.23/0.31/0.33 | 0 |
| Firefox 162 | CanvasKit | 518 | 0.21/0.28/0.33 | 0 |

2026-12-10. Without cross-origin isolation, markers are within 0.35 logical pixels (0.7 physical pixels) of the map in every frame in all three browsers, which meets "Markers aligned in a browser". Safari and Firefox ran at port 8080, the CanvasKit build that they also load on the skwasm ports. Safari runs at 60 Hz, so one of its frames is 8.3 logical pixels of the pan. On the cross-origin isolated page, skwasm draws on a Web Worker, and markers are one frame behind the map, as D454 expects.

## `MapigradeLayer` alignment (add-web-layer-and-demo task 1.2)

`tool/web/align.sh` with `layer=none` (lead 0) and `layer=predict1` (lead 1): `MapigradeLayer` in a `FlutterMap`, the rings in a `MarkerLayer` after the layer, the camera moved through `MapController` on every Flutter frame, otherwise as above. The offset is between the map and the rings, which `flutter_map` draws at the live camera.

| Browser | Renderer | Lead | Frames | Median offset per frame, logical px p50/p95/max | Frames over 1 px |
| --- | --- | --- | --- | --- | --- |
| Chrome 158 | CanvasKit | 0 | 517 | 3.85/4.23/4.38 | 517 |
| Chrome 158 | CanvasKit | 1 | 519 | 0.30/0.92/1.25 | 14 |
| Safari 27.2 | CanvasKit | 0 | 521 | 9.41/9.71/10.02 | 521 |
| Safari 27.2 | CanvasKit | 1 | 522 | 0.48/1.04/1.52 | 35 |
| Firefox 162 | CanvasKit | 0 | 517 | 3.84/4.11/4.42 | 517 |
| Firefox 162 | CanvasKit | 1 | 513 | 0.28/0.93/3.82 | 13 |

2026-12-10, after the layer took the refresh interval on web from the intervals between Flutter frames. With lead 0, the map is one frame behind the live camera in every browser: 4.2 logical pixels at 120 Hz in Chrome and Firefox, 8.3 at 60 Hz in Safari. Lead 1 has the smaller median offset in every browser, so it stays the default on web.
