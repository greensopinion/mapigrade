# Flutter issue

Status on 2026-12-14: **no new issue is needed, and nothing was posted.** [flutter/flutter#195730](https://github.com/flutter/flutter/issues/195730), "The raster thread uses freed memory when an external texture is unregistered while it is drawn", already reports this race. It was opened on 2026-10-31, is open, and has the labels P1 and `team-engine`. No pull request refers to it.

## What the issue contains

- The three steps of the race of `design.md`, from the source of 3.47.5.
- The same crash stack: `wrapRGBATexture:aiksContext:`, called by `ResolveTexture`, on `io.flutter.raster`.
- The unsynchronized dictionary of the registrar, which `design.md` lists under Risks.
- A sample without mapigrade. The author reports a crash in 6 of 6 runs on 3.47.5, and a Flutter contributor reproduced it on 3.47.9. We didn't run it.
- A contributor's plan for a fix: release the `FlutterExternalTexture` in a task on the raster thread, and guard the dictionary with a lock.

The planned fix and the one in this change don't conflict. With it, mapigrade could unregister its textures at once again, but only after the minimum Flutter version of mapigrade contains it.

## What we could add

The issue gives a wait of 500 ms as its workaround. Ours depends on the order of events instead. Draft of a comment, which the user decided on 2026-12-14 not to post:

> We hit this in a map plugin too (3.47.9, same stack), when a map is disposed or hidden while its last frame is drawn.
>
> In case it helps others until there's a fix, a workaround that doesn't need a delay: in `copyPixelBuffer`, remember `CFRunLoopGetCurrent()`. Before unregistering, make `copyPixelBuffer` return null from then on, then `CFRunLoopPerformBlock` on that run loop in the default mode (plus `CFRunLoopWakeUp`) and unregister on the main queue from that block. The raster thread runs its tasks from a timer of the run loop, so the block only runs after any read that had started. The `FlutterTexture` can't be registered again before that, because its address is the texture id, so register a new object instead.
>
> To reproduce it reliably, sleep 3 ms at the end of `copyPixelBuffer` and unregister during that time.
