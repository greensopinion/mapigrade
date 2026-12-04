## Why

A map keeps its render session and all its display buffers while the application shows another page over it, or shows another tab of an `IndexedStack`. For a full-screen map on the iPhone 13 that is four buffers of 11.85 MB and the session's GPU memory. Since sleep-maps-when-hidden, a map sleeps when the application is hidden; this change also lets a map sleep while the application is shown and the map is hidden in it.

## What Changes

- A map that is hidden while its application is shown sleeps: it releases its render session and every display buffer except the buffer of the frame that Flutter displays, and keeps that buffer's Flutter texture registration. When the map is shown again, Flutter displays that frame until the first frame after the wake. That frame can show a camera older than the camera Dart set while the map slept, and labels fade in after the wake.
- When the application is hidden while such a map sleeps, the map releases the kept buffer too, as a map in a hidden application does now. When the application is shown again and the map is still hidden, the map stays asleep with no buffer.
- `MapigradeMap` and the `flutter_map` layer report their map as hidden while Flutter disables tickers for them, e.g. under an opaque route, and while `Visibility.of` reports them invisible, e.g. in a tab of an `IndexedStack` that is not shown. Neither has an option to turn this off.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement for maps hidden in a shown application; "Maps sleep while the application is hidden" no longer wakes a map that is hidden in the application; "Display slots" keeps the displayed frame of such a map.
- `map-widget`: `MapigradeMap` reports its map as hidden while it is hidden in the application.
- `map-layer`: the layer reports its map as hidden while it is hidden in the application.

## Impact

- Native core (`src/core`): a per-map hidden state, combined with the application and engine sleep; a sleep that keeps the displayed slot.
- Metal target: unregister and release the slots except the displayed one; the iOS texture cache flush.
- Android target and `MapSurface.kt`: keep the image Flutter displays, close the others, and discard the reader's free buffers.
- C ABI and Dart bindings: a call that sets whether a map is hidden.
- `MapigradeMap` (mapigrade) and the layer (flutter_mapigrade): the triggers.
- Integration tests, `docs/architecture.md`, `docs/limitations.md`, both CHANGELOGs.
