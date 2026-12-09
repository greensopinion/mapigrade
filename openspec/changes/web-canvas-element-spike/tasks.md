## 1. Canvas element path

- [x] 1.1 Add the canvas element mode to the driver (D446): an `HTMLCanvasElement` at the map's size times the pixel ratio, attached with the `callerGraphicsThread` driver, with each frame's view and marker positions stored and no `ImageBitmap`. Verify on the check page in Chrome that the map displays with each backend.
- [x] 1.2 Show the element in the app with `HtmlElementView` and draw the markers above it at the last rendered frame's positions (D447), with `present=canvas` and `present=bitmap`. Verify in Chrome with CanvasKit and skwasm that the map and markers display in both modes.

## 2. Frame path in each browser

- [x] 2.1 Check the canvas element mode in Safari and Firefox with each backend, and record whether frames display. Verify by a screenshot of each combination.

## 3. Alignment measurement

- [x] 3.1 Add the map's own markers (a GeoJSON circle layer at the same 100 points) and draw Flutter's markers as rings around them (D448). Verify on a screenshot that each ring is centered on its circle with the map at rest.
- [x] 3.2 Write the script that records the map's screen area during the measured pan with ffmpeg and reports the largest ring-to-circle distance per recorded frame. Verify it on a Chrome run, and verify that it reports a non-zero distance when Flutter draws the previous map frame's markers (`stale=1`).

## 4. Runs

- [x] 4.1 Run every scenario in Chrome, Safari and Firefox on the Mac's built-in display in canvas element mode, for each Flutter renderer and backend, and record the results in tables in this change. Verify that each table has a row for each run.
- [x] 4.2 Record the alignment of each browser, renderer and backend at pitch 0 and on the globe, in runs separate from 4.1. Verify that the table has a row for each run.
- [x] 4.3 If the app loads over the LAN on the iPhone 13 in Safari, run the scenarios there and record the results; otherwise record why they were skipped.

## 5. Result

- [x] 5.1 Apply the threshold of D449 to the results and record whether the canvas element passes, naming the configurations that fail and why. Verify that the user has reviewed the result.
- [x] 5.2 Record the next step: the change that adds web to mapigrade with the map in a canvas element, a Web Worker spike, or another option. Verify that the user has agreed to it.
