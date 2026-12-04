## Context

See proposal.md for the motivation. Since sleep-maps-when-hidden (designs D289 to D296), `MapTexture::SetAsleep(bool)` closes the render gate, queues a sleep command and calls the target's `WillSleep()` on the platform thread. The map thread's `ApplySleep()` detaches the session and releases all display buffers. `map_texture_api.cpp` decides whether a map sleeps from two reasons: all maps asleep (test hook) or the map's engine asleep (application hidden, activity stopped, window minimized).

Flutter keeps a route that an opaque route covers in the tree and builds it, but doesn't paint it, and disables its tickers (`Overlay` wraps it in `TickerMode(enabled: false)`). A covered map keeps choosing frames, because `readyFrames` calls `setState`. `IndexedStack` doesn't disable tickers; it sets the scope that `Visibility.of` reads.

## Goals / Non-Goals

**Goals:**
- Release a hidden map's session and all display buffers except the displayed one, while the application is shown.
- Show the old frame, not an empty map area, while a hidden map wakes.

**Non-Goals:**
- Hiding the label fade-in after a wake.
- A delay before a hidden map sleeps, and an option that turns the sleep off.
- Waking a hidden map when Dart changes its camera.
- Detecting a map that is scrolled out of view or clipped.

## Decisions

### D297: One sleep state from three reasons

`map_texture_api.cpp` keeps a per-map hidden flag, set from Dart through a new C ABI call `map_texture_set_hidden(handle, hidden)`. A map's state is derived:

```
engine or all asleep  -> asleep, keep nothing        (as now)
else hidden           -> asleep, keep displayed slot
else                  -> awake
```

`MapTexture::SetAsleep(bool)` becomes `SetSleep(SleepKind)` with `kAwake`, `kKeepDisplayed` and `kKeepNothing`. A change from `kKeepDisplayed` to `kKeepNothing` releases the kept slot; a change from `kKeepNothing` to `kKeepDisplayed` (application shown, map still hidden) keeps the map asleep with no buffer, because there is no frame to keep. Alternative: a second, independent sleep in Dart that disposes and recreates the controller. Rejected: it loses the map's state and loads the style again.

### D298: Keep the displayed slot on Metal

`WillSleep(kKeepDisplayed, slot)` unregisters the texture ids of the slots other than the one Dart chose last, and keeps that slot registered; on iOS it then schedules the texture cache flush. `ApplySleep` releases every buffer, and keeps the chosen slot's buffer as the fallback that a resize already uses: `MapTexture::Present` returns the fallback for a slot that holds no chosen frame, until Dart chooses a frame of the current set. `WillWake()` registers the released slots with new ids; the wake prepares a new set of four buffers and keeps the fallback, as after a resize, so a size change during the sleep needs nothing more. Dart's choices are refused from the sleep request until the wake, so that the kept frame stays the one Dart displays. Alternatives: keep the chosen buffer in the new set's ring and prepare only three buffers, which needs a ring with a buffer of the old size after a resize; copy the displayed frame into a separate texture, which allocates a buffer at the moment the map should release memory.

### D299: Keep the displayed image on Android

`WillSleep(kKeepDisplayed)` runs the target task that destroys the window surface, closes every image except the one Flutter displays, releases the readers (`releaseReaders` already keeps a reader open while one of its images is open), and calls `ImageReader.discardFreeBuffers()` on the kept image's reader, so that the reader frees the buffers it allocated for the closed images. `WillWake()` creates a new reader, as now; the old reader is closed when Flutter releases the kept image after the first frame after the wake. `discardFreeBuffers()` needs API 28; the plugin needs API 29 at runtime. Alternative: only replace the reader on wake. Rejected: the reader would keep its buffers while the map sleeps.

### D300: Triggers in MapTextureView

`MapTextureView`, which both `MapigradeMap` and the layer display their map with, listens to `TickerMode.getValuesNotifier(context)` and depends on `Visibility.of(context)`, and calls `MapTextureController.setHidden` when the combination changes, including at its first build. A controller that Dart hides before its first frame sleeps with no buffer. The view doesn't set the map shown when it is disposed: a map whose view is removed is usually disposed with it. Alternatives: `ModalRoute.isCurrent`, which is false under a dialog that leaves the map visible; the `visibility_detector` package, which adds a dependency and reports after a delay.

### D301: No delay and no option

The map sleeps as soon as the trigger reports it hidden. A delay would only avoid the label fade-in and the work of a wake after a quick push and pop, and would add a timer and tests for it. With the kept frame the push and pop shows no empty map area. Nothing in the API turns the sleep off.

### D302: The kept frame can be stale

A camera that Dart sets while the map is hidden takes effect at the wake. Until the first frame after the wake, Flutter displays the kept frame with the old camera. The layer draws its children at the camera of the kept frame (requirement "Children aligned with the displayed map frame"), so they stay aligned with it.

## Risks / Trade-offs

- [The iOS cache flush could release the kept buffer, or keep released ones] → An integration test on the iPhone counts live display buffers and expects exactly 1 after 3 s.
- [`discardFreeBuffers()` may not free buffers that the EGL producer still holds] → The window surface is destroyed before the call; a measurement on the Pixel compares `dumpsys meminfo` of a covered map before and after the change.
- [macOS keeps the released buffers in Flutter's texture cache] → Accepted, as for the application sleep (design D292).
- [A map under a page that the user pops often pays a wake each time: ~25 ms on the iPhone 13 and ~90 ms on the Pixel on the map thread] → Accepted; the platform thread only registers textures.
