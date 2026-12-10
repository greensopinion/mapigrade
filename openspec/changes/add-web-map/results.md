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

## Marker alignment (task 4.4)

`tool/web/align.sh` on the reference Mac: the `WEB_BENCHMARK` page with `align=1` pans at pitch 0 with WebGPU for 10 s, the map draws a magenta dot and Flutter a green ring at each of 100 coordinates, and `align.py` measures the median dot-to-ring distance of each frame of a recording of the display at logical resolution (1 logical pixel is 2 physical pixels). At 500 logical pixels per second and 120 Hz, one frame is 4.2 logical pixels.

| Browser | Renderer | Frames | Median offset per frame, logical px p50/p95/max | Frames over 1 px |
| --- | --- | --- | --- | --- |
| Chrome 158 | CanvasKit | 510 | 0.22/0.27/0.34 | 0 |
| Chrome 158 | skwasm | 520 | 0.22/0.27/0.32 | 0 |
| Chrome 158 | skwasm, cross-origin isolated | 519 | 3.85/4.32/4.47 | 519 |

2026-12-10. Without cross-origin isolation, markers are within 0.35 logical pixels of the map in every frame, which meets "Markers aligned in a browser". On the cross-origin isolated page, skwasm draws on a Web Worker, and markers are one frame behind the map, as D454 expects.
