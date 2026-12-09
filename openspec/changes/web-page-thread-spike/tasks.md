## 1. Setup

- [x] 1.1 Create the branch `experiment-web-page-thread-spike` from main in its own worktree (D445), and verify that `git worktree list` shows it.
- [x] 1.2 Build the FFI TypeScript binding's browser package (`bindings/typescript/web`) with the WebGPU and the WebGL2 backends, from the FFI commit that mapigrade pins, and verify that each build has `maplibre_native_ffi.js` and its wasm module. Record the FFI and mln-rs commits.
- [x] 1.3 Create a Flutter web app in the worktree that serves both builds of the package as web assets, and verify that `flutter build web` and `flutter build web --wasm` succeed.

## 2. Frame path

- [x] 2.1 Write the JavaScript driver (D443): load the module on the page thread, create a runtime and a map, attach a render session to an `OffscreenCanvas` (`MLN_RENDER_TARGET_KIND_WEB_CANVAS`), load a style URL, set the camera, and render a frame into an `ImageBitmap`. Verify it on a plain HTML page by drawing the bitmap into a 2D canvas, in Chrome with each backend.
- [x] 2.2 Call the driver from Dart through `js_interop` and draw each frame with `ui_web.createImageFromImageBitmap` and `RawImage`, rendering from a `SchedulerBinding` frame callback (D441, D442). Verify that the app shows central London in Chrome with CanvasKit and with skwasm.
- [x] 2.3 Check the frame path in Safari and Firefox with each backend that the browser has, and record for each browser and backend whether frames display. Verify by a screenshot of each working combination.
- [x] 2.4 Compare a still frame of each scenario of D444 with a native Mac screenshot of the same view and camera, and record color, alpha and orientation differences. Verify that the two screenshots are kept with the results.

## 3. Benchmark

- [x] 3.1 Port the warm-up and the commanded pan of `map_benchmark.dart` to the app, with the four scenarios and 100 markers drawn at the frame's camera (D444). Verify that each scenario runs to its end in Chrome and prints its results.
- [x] 3.2 Add the measurements of D444: display rate from an empty page, Flutter frames per second and missed frames, displayed map frames per second, the driver's page-thread time per map frame by part, long tasks, and Flutter's build and raster times where reported. Verify that one Chrome run prints each value.
- [x] 3.3 Serve the app with and without COOP/COEP headers, and verify with `crossOriginIsolated` in the browser console that skwasm runs multi-threaded only with them.

## 4. Runs

- [x] 4.1 Run every scenario in Chrome on the Mac's built-in display, for each Flutter renderer and backend, and record the results in a table in this change. Verify that the table has a row for each run.
- [x] 4.2 Do the same in Safari, and verify the table rows.
- [x] 4.3 Do the same in Firefox, and verify the table rows.
- [x] 4.4 If the app loads over the LAN on the iPhone 13 in Safari and the Pixel 4a in Chrome, run the scenarios there and record the results; otherwise record why they were skipped.

## 5. Result

- [x] 5.1 Apply the threshold of D444 to the results, record whether the page thread passes, and name the configurations that fail and the driver's time by part in them. Verify that the user has reviewed the result.
- [x] 5.2 Record the next step: the change that adds web to mapigrade with the map on the page thread, or a spike that runs the map in a Web Worker. Verify that the user has agreed to it.
