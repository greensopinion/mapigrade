## Context

See proposal.md for the motivation, and `web-page-thread-spike` (design.md and results.md) for the app, the driver, the scenarios and the threshold that this spike reuses.

What the page-thread spike found that this design depends on:

- The driver services the render session with `RenderDriverKind.callerGraphicsThread` on the page thread. Map frames render in driver work between Flutter frames, after the runtime's tasks, not inside Flutter's begin-frame callback.
- The web canvas target (`kind: "webCanvas"`) takes an `HTMLCanvasElement` when the library runs on the page thread. The check page's direct mode (`?direct=1`) already presents into one, with the `coreWorker` driver.
- Chrome, Safari and Firefox ran the `--wasm` build as JavaScript with CanvasKit, except Chrome, which ran skwasm. skwasm draws on a Web Worker only when the page is cross-origin isolated.

In the HTML event loop, a task that draws into a canvas element and a `requestAnimationFrame` callback that draws Flutter's canvas both change what the browser shows at its next rendering update. A map frame rendered in a task before Flutter's animation frame callback is therefore shown together with the Flutter frame drawn in that callback.

## Goals / Non-Goals

**Goals:**
- Measure whether a map presented in its own canvas element meets the threshold of the page-thread spike's D444, in each desktop browser and Flutter web renderer.
- Measure how far Flutter's markers are from the map's own markers on screen while the map pans.

**Non-Goals:**
- A Web Worker variant. It is the next step only if the canvas element fails in Firefox.
- Gestures, `MapigradeMap` widgets, sleep, attribution, and how mapigrade's web implementation is structured.
- More than one map on a page.

## Decisions

### D446: present the map in an `HTMLCanvasElement` shown with `HtmlElementView`

The driver creates an `HTMLCanvasElement` sized to the map's logical size times the pixel ratio, and attaches the render session to it with the `callerGraphicsThread` driver, as in the page-thread spike. Dart registers a view factory (`ui_web.platformViewRegistry`) that returns the element, and shows it with `HtmlElementView`. Flutter draws the markers in a `CustomPaint` above the view. No `ImageBitmap` is made, so neither `transferToImageBitmap` nor `createImageFromImageBitmap` runs.

The app keeps the `ImageBitmap` path of the page-thread spike behind a query parameter (`present=bitmap`, default `present=canvas`), so both paths run from the same build.

Alternative: the `coreWorker` driver, which the check page's direct mode uses. Rejected: the spike measures the page thread's time per frame with the same driver as the page-thread spike, so the results compare.

### D447: draw the markers at the camera of the last map frame rendered before Flutter's frame

When a map frame renders, the driver stores its view and the markers' positions at it, as in the page-thread spike. In Flutter's begin-frame callback, Dart takes the positions of the last frame rendered so far and paints the markers with them. By the event loop order in Context, that map frame is the one the browser shows with this Flutter frame.

A map frame that renders after Flutter's begin-frame callback but before the browser's next rendering update would show without Flutter's markers moving to it. The page can't observe when the rendering update happens, so it can't count such frames apart from frames rendered in later tasks. With skwasm on a Web Worker, Flutter's canvas may also reach the screen a rendering update after the begin-frame callback. D448 measures both on screen.

Alternative: render the map only inside Flutter's begin-frame callback. Rejected: the page-thread spike found that a render needs the runtime's tasks to run first, so most frames can't render inside the callback (D442 of that spike didn't hold).

### D448: measure marker alignment on a screen recording

The style gets a GeoJSON source with the same 100 points as Flutter's markers, drawn by the map as magenta dots. Flutter draws its markers as green rings around the same points. During the measured pan, ffmpeg records the map's screen area (`avfoundation`) at the display's rate. A script finds the centers of the dots and the rings in each recorded frame, pairs each ring with the nearest dot, and takes the frame's median ring-to-dot distance, in logical pixels. A frame shown with stale markers moves every ring by the same distance, so the median shows it; a single ring cut by the map's edge or by another ring changes only its own distance, and the median leaves it out.

The markers count as aligned in a configuration if no recorded frame has a median distance over 1 logical pixel, as for native in `layer-children-alignment`. The result reports the distribution where it doesn't hold.

Alternative: compare positions in JavaScript only. Rejected: the page can't read what the browser composited, and the case D447 can't count (Flutter's canvas a rendering update late) only shows on screen.

### D449: the threshold and the configurations

The scenarios, configurations and measurements are those of the page-thread spike's D444, with the same pass rule, except that the driver's time per map frame has no `transferToImageBitmap` or `createImageFromImageBitmap` part. The canvas element passes if it meets D444's threshold and the markers are aligned (D448) in every desktop browser.

### D450: keep the code on the page-thread spike's branch

The changes go on the branch `experiment-web-page-thread-spike`, in its worktree `mapigrade-web-page-thread-spike`, so both paths share one driver and one app. The branch isn't merged. The results are recorded in this change.

## Risks / Trade-offs

- [The map's canvas element shows a frame before Flutter's markers move to it, because a map frame renders after Flutter's begin-frame callback in the same animation frame] → D448 measures it on screen.
- [skwasm on a Web Worker shows Flutter's frame a rendering update after the map's] → D448 measures it. If only skwasm with isolation misaligns, the result names that configuration.
- [Flutter's canvases over a platform view cost frame time, because CanvasKit draws the markers into an extra canvas above the element] → The runs measure Flutter's frame rate and raster time with the markers above the view.
- [The screen recording runs below the display rate or adds load that changes the frame rates] → Record alignment in separate runs from the frame-rate runs, and report the recording's frame rate.
- [A browser limits WebGPU or WebGL2 contexts on a page with CanvasKit's own WebGL context] → Both paths of the page-thread spike already ran two contexts on one page; check the frame path first in each browser (task 2).
