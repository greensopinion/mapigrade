## Context

See proposal.md for the motivation. `ApplyWake()` attaches a new render session (designs D289 to D296 of sleep-maps-when-hidden). The session's renderer starts with no tiles, and lays out each source again from MapLibre's caches and the map's GeoJSON. `HandleFrameResult()` publishes every rendered frame of a demand: on Android it queues the frame's image and emits `MAP_TEXTURE_EVENT_FRAME_READY`; on macOS and iOS it holds the slot's frame, or copies it, and emits the same event. A frame of a stale demand is rendered and released without being published.

Each `mln_render_frame_result` has a `mode`. In mln-rs, a frame is `MLN_RENDER_MODE_FULL` when the images are loaded and every tile that covers the camera in every source is complete, that is settled with no pending work. A tile whose load failed is settled, so a map whose requests fail, for example offline, still reaches a full frame. A tile whose request never completes is not settled. The core doesn't read `mode` today.

A demand renders when the map has an update (`MLN_FRAME_DEMAND_WAIT_FOR_UPDATE`), unless the previous frame asked for a repaint. A tile that finishes loading is an update, so a demand armed after a partial frame renders again when the next tile arrives. A request that never completes produces no update, and no later frame.

`queries_wait_for_frame_` is set by a sleep and cleared by the next rendered frame, so a feature query after a wake can read a partial frame.

On the Android emulator the first frame after a wake was partial in 10 of 10 traced runs, and the first full frame followed 0.2 to 5 s later under load.

## Goals / Non-Goals

**Goals:**
- The first frame Flutter displays after a wake is full, unless no full frame arrives within the timeout.
- The polyline wake test checks the first displayed frame after the wake, and doesn't depend on the device's speed.

**Non-Goals:**
- Holding partial frames outside the period after a wake, for example the first frames of a new map, frames during a pan, or frames after a style load. A pan shows tiles as they arrive, as it does now.
- Hiding the label fade-in after a wake.
- Changing what Flutter displays before the first frame after the wake: the kept frame of a map hidden in its shown application, and no map frame otherwise.

## Decisions

### D303: Hold partial frames after a wake until the first full frame

`ApplyWake()` sets `holding_partial_` and a deadline of 2 s after the wake. While `holding_partial_` is set, `HandleFrameResult()` doesn't publish a rendered frame whose `mode` is `MLN_RENDER_MODE_PARTIAL`. The first full frame is published as now and clears `holding_partial_`. A sleep before then clears it too, and the next wake sets it again.

The core reads `mode` from the frame result of its own demand. The alternative was `MLN_RUNTIME_EVENT_MAP_RENDER_FRAME_FINISHED`, which reports the same mode, but arrives as a runtime event that the map thread would have to match to a demand.

Applying the hold to every wake, not only to a map that was hidden in its shown application, keeps one rule. For a map in an application that was hidden, Flutter displays no map frame until the first frame after the wake; with the hold that period can be longer, but it ends with a full frame instead of the style's background.

### D304: Keep the newest partial frame and publish it at the deadline

A held partial frame isn't released. The core keeps the newest one in its slot, unpublished, and releases the previous one when a newer frame arrives. When the first full frame arrives, the core releases the kept partial frame and publishes the full one. At the deadline, if a partial frame is kept, the core publishes it, clears `holding_partial_`, and counts a wake timeout. If no frame has been rendered by then, it clears `holding_partial_`, and the first frame it renders is published.

`RunOnce()` bounds its wait by the deadline, as it already bounds it by `notify_after_resize_at_ns_`, so the map thread publishes at the deadline without an update from the map.

Alternatives: release every held partial frame and render again at the deadline. The demand armed after the last partial frame waits for an update that a request that never completes doesn't produce, so the core would have to replace an outstanding demand. Forcing a render after each partial frame instead renders continuously for up to 2 s after each wake.

The kept partial frame occupies one slot for at most 2 s after a wake. The other slots stay available for demands, so a camera change during the hold renders into another slot.

A published frame paces a buffer target's renders: the next frame renders after Dart has chosen it. A kept frame isn't chosen, and while tiles load MapLibre asks for another frame after each one, so without pacing the map thread rendered more than 700 frames during a hold of 2 s on the Mac. While it keeps a partial frame, a buffer target's render waits for the end of the refresh interval, as a surface target's render always does.

### D305: Queries after a wake wait for a published frame

After a wake, `queries_wait_for_frame_` is cleared when the core publishes a frame, instead of when it renders one. A query then reads the last frame the session rendered, which is the published full frame, or a later frame.

### D306: Stats and test hook

`map_texture_stats` gains `wake_partial_frames_held`, the partial frames that weren't published after wakes, and `wake_timeouts`, the wakes whose hold ended at the deadline. `MapTextureStats` gets both as `wakePartialFramesHeld` and `wakeTimeouts`.

`map_texture_set_wake_full_frame_timeout_for_testing(int64_t ms)` sets the timeout for every map; a negative value restores the default of 2 s. `package:mapigrade/testing.dart` exports `setWakeFullFrameTimeoutForTesting(Duration?)`. The polyline wake test sets 30 s, so that the first displayed frame after the wake is full however slow the device is; the timeout test uses the default.

The default of 2 s is longer than the wake to the first full frame on the reference devices, and short enough that a map with a request that never completes shows its camera soon after a wake.

## Risks / Trade-offs

- [After a wake in an application that was hidden, the map area stays empty until the first full frame, where it showed the style's background and the tiles loaded so far] → The period is at most 2 s. The CHANGELOG describes it.
- [A source whose tiles take longer than 2 s to load shows partial frames after the deadline, as now] → Accepted; the hold only removes the frames that a short layout produces.
- [A sleep and a wake during the hold] → The sleep clears the hold and releases the kept partial frame with the other slots; the wake sets a new deadline.
- [Holding a slot reduces the slots available for render-ahead during the hold] → One slot for at most 2 s after a wake.
