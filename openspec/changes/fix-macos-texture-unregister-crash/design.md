# Design

## Context

See `proposal.md` for the motivation. All statements about Flutter are from the source of 3.47.9.

**The race in Flutter's macOS engine**

1. When Flutter draws a texture whose frame is new, the raster thread calls `-[FlutterExternalTexture populateTexture:]`. That method calls mapigrade's `copyPixelBuffer`, makes a Metal texture, stores its pointer in the object's own `_textures` vector, and returns a raw pointer to that vector.
2. `EmbedderExternalTextureMetal::ResolveTexture` then reads `texture->textures[0]` through the raw pointer, and nothing keeps the object alive at that point.
3. `-[FlutterTextureRegistrar unregisterTexture:]` on the main thread removes the object from its dictionary at once. If the raster thread is in step 1 or 2, the object is freed before the read in step 2.

The engine posts its own unregistration to the raster thread, so the engine's side is ordered. Only the registrar's dictionary isn't.

**Evidence (2026-12-14, MacBook display)**

| Run on macOS | 1.0.2 | FFI 0.202612.3 |
|---|---|---|
| Full integration tests | not run | crashed in 2 of 2 |
| 100 sleeps per run, each when the map reported idle | crashed in 0 of 4 | crashed in 2 of 4 |
| 300 sleeps per run, 0 to 16 ms after a frame | crashed in 0 of 3 | crashed in 0 of 3 |
| As above, with `copyPixelBuffer` 3 ms slower, and the sleep right after Flutter built the frame | crashed in 2 of 2 | not run |

Every crash was on the raster thread. The ones whose stacks we read were in `wrapRGBATexture:aiksContext:`, called by `ResolveTexture`.

**What the code does (1.0.2)**

- `WillSleep()` and `Unregister()` in `MapTextureMetal.mm` call `unregisterTexture:` on the main thread, while Flutter can be drawing.
- `WillWake()` registers the same `MLTFlutterTexture` objects again. On macOS the texture id is the address of that object, so the id is the same as before the sleep.
- Dart reads the texture ids from the native core at each use.

**iOS** isn't affected, according to the engine's source: `unregisterTexture:` only posts a task to the raster thread, which owns the registry that keeps the texture object alive. A read and the release of the object therefore run one after the other on that thread, and `FlutterDarwinExternalTextureMetal` keeps a reference to the Metal texture during the read.

## Goals / Non-Goals

**Goals:**

- No read of a freed texture because of an unregistration by mapigrade.
- The order of events makes the release safe, not a delay that is long enough in most cases.
- A test that crashes reliably without the fix.

**Non-Goals:**

- A fix in Flutter. We draft the issue (D531).
- The unsynchronized dictionary of the registrar itself (see Risks).
- A change on iOS, Android or web.
- The publication of the patch release, which `docs/releasing.md` covers.

## Decisions

### D527: Close a texture before it is unregistered

`MLTFlutterTexture` gets a mutex, a `closed` flag, and the run loop of the thread that last called `copyPixelBuffer`. `copyPixelBuffer` first locks the mutex, returns null if the texture is closed, and otherwise records `CFRunLoopGetCurrent()`. Closing sets the flag under the same mutex and returns the recorded run loop.

When `copyPixelBuffer` returns null, `populateTexture:` returns `NO` and the engine doesn't read the vector. After the close, the only reads that can still use it are those that had passed the check before, and they run on the recorded thread.

If no run loop is recorded, Flutter never read the texture, and mapigrade unregisters it at once.

### D528: Unregister after the raster thread has left the read

After the close, mapigrade queues a block on the recorded run loop with `CFRunLoopPerformBlock(loop, kCFRunLoopDefaultMode, …)` and wakes the loop. Flutter's raster thread runs its tasks from a timer of this run loop in the default mode, so the block can't run inside a task: when it runs, every read that had started has returned. The block then dispatches the unregistration to the main queue, where the engine requires it.

The main thread waits for nothing. mapigrade queues one block per run loop for all textures of a call, and the blocks retain the registry and the textures.

If the engine shuts down first, its raster thread's run loop ends and the block never runs. The engine's textures are released with it, and the block with the run loop.

Alternatives:

- *A fixed delay before the unregistration*, as the flush of the texture cache on iOS uses: simpler, but it is safe only if every read ends within the delay, and it keeps the display buffers longer.
- *Wait on the main thread for the raster thread*: the engine's main thread waits for the raster thread during a window resize, so this can deadlock.
- *Retain the engine's texture object* through `getTextureWithID:`: that is a private method of the registrar.
- *Keep the textures registered while the map sleeps*: the engine then keeps the last display buffer, and a dispose still has the race.

### D529: A wake registers new texture objects on macOS

A map can wake before its earlier textures are unregistered. The same object would have the same id, and the late unregistration would remove the new registration. `WillWake()` therefore makes a new `MLTFlutterTexture` for each slot that isn't registered. The slot that a covered map keeps stays open and keeps its object. Because the block of D528 retains the earlier object until its unregistration, a new object can't get the same address, and so the same id, before then.

### D530: A test hook slows down the read

A hook in the native core's test hooks makes `copyPixelBuffer` wait for a given time before it returns, so that a sleep or a dispose occurs during the read. Another hook returns the number of texture registrations that mapigrade hasn't released. The tests sleep and dispose maps with a delay of 3 ms, and check the number of registrations at the end.

The sleep test and the dispose test also run on iOS, where the fix isn't needed. They confirm what the source shows, and fail if a later Flutter version gives iOS the same race.

Without the delay the crash needs a coincidence of microseconds, so a test without it would pass most of the time with the defect.

### D531: Report the race to Flutter

`flutter-issue.md` in this change contains the draft: the three steps of the race, the crash stack, and a sample without mapigrade. We search for an existing issue first. Nothing is posted before the user approves the text.

## Risks / Trade-offs

- [The run loop of the raster thread is a detail of the engine. If a later Flutter version runs raster tasks another way, the block might not run, and registrations would accumulate.] → The test of the number of registrations fails then. CI runs it on macOS.
- [The raster thread looks up textures in the registrar's dictionary while the main thread changes it. A registration or unregistration of any plugin can conflict with a lookup.] → mapigrade can't prevent this, and no crash that we have seen was in the lookup. The Flutter issue describes it.
- [A map's last display buffer stays alive until the block has run.] → That is the end of the raster thread's current task, normally within one frame.
- [The same native code is changed by `adopt-ffi-0-202612-3`.] → That branch is rebased after the merge. The changed functions there differ from the ones here, except that both are in one file.

## Migration Plan

1. Merge to `main`, and publish a patch release of 1.0.x as `docs/releasing.md` describes.
2. Rebase `adopt-ffi-0-202612-3`, and run its macOS tests again.

To undo the change, revert its commit: it changes no stored data and no API.
