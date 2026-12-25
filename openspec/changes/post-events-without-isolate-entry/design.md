# Design

## Context

The native core sends every event through `MapTexture::Deliver` (`src/core/map_texture.cpp`). `Deliver` holds `callback_mutex_` while it allocates the `map_texture_event`, fills it and calls `callback_`. `Dispose` takes the same mutex to clear `callback_`, so that no event follows a dispose. `callback_` is the native function of a `NativeCallable.listener` that `createMapTextureController` creates (`lib/src/texture/map_texture_controller_ffi.dart`). Dart frees each event with `map_texture_event_free` in `_onEvent`.

Threads that call `Deliver`:

- the map thread: frame-ready, settle, transition, query and request results, overlay failures, render errors;
- MapLibre runtime threads, through the runtime event callback: notch events, loading failures;
- the platform thread: `SelectNewest` on a surface target (Android) sends `MAP_TEXTURE_EVENT_FRAME_DISPLAYED`; `Dispose` takes the mutex.

The Dart VM runs a listener call from a thread outside the isolate group in `HandleAsyncFfiCallback` (`runtime/vm/runtime_entry.cc`). It creates a temporary isolate (`IsolateGroup::EnterTemporaryIsolate` → `Isolate::InitIsolate` → `Thread::EnterIsolate`), copies the arguments into a message and shuts the isolate down. `Thread::EnterIsolate` calls `IsolateGroup::IncreaseMutatorCount`, which waits while the group has its maximum number of active mutators, and the safepoint checks of the isolate start wait for a pending safepoint operation. In the ANR report, Thread-1835 waited in `IncreaseMutatorCount` while it held `callback_mutex_`. A `compute` isolate ran Dart code and two GC workers were marking. The main thread waited for the mutex in `SelectNewest` → `Emit`.

`Dart_PostCObject` copies a `Dart_CObject` into a message and adds it to the port's queue. It enters no isolate and needs no mutator slot. Dart exposes it as `NativeApi.postCObject` (`dart:ffi`), a pointer to a native function, so the native core can call it without linking the Dart SDK's `dart_api_dl`.

## Goals / Non-Goals

**Goals:**

- Sending an event never waits for Dart code, the garbage collector or an isolate start.
- `SelectNewest` and `Dispose` on the platform thread never wait for a thread that sends an event.
- Keep the guarantee that no event of a map reaches Dart after dispose returns, and keep the order of events.
- Dart code that uses `MapTextureController.frames` and `displayedFrame` observes the same reports on Android as before.

**Non-Goals:**

- Changing which events exist or what they contain.
- Web, which has no native core.
- Other calls from Dart that wait for the map thread, such as the testing hooks that wait for a probe.

## Decisions

### D578: Post events to a native port with `NativeApi.postCObject`

Each `_FfiMapTextureController` creates a `RawReceivePort` and passes its `sendPort.nativePort` and `NativeApi.postCObject` to `map_texture_create`, which replaces the event callback parameter with these two. `Deliver` posts a `Dart_CObject` of type `kInt64` whose value is the address of the `map_texture_event`. The port's handler runs on the isolate's event loop, as the listener's did, reads the event and frees it with `map_texture_event_free`, as `_onEvent` does now. Messages of one port reach Dart in the order in which they were posted, so the order of events doesn't change.

The core declares the parts of `Dart_CObject` that it uses (the type enumeration and the `int64` member of the value union) in `map_texture_api.h`, with a comment that names `dart_native_api.h` as their source. These are part of the stable Dart native API.

When `Dart_PostCObject` returns false, the port is closed, for example after its isolate shut down. `Deliver` then frees the event itself. A listener call after its isolate shut down ends the process with `FATAL("Callback invoked after it has been deleted.")`, so this also removes that failure for a map that its engine's isolate didn't dispose.

On the Pixel at `main` (0c2f8d6), the test of task 1.1 reproduced the wait. With seven background isolates that allocate for 20 s, the longest `selectNewest` took 159 ms: the 120 ms `kActiveMutatorPreemptionTimeout` of `IncreaseMutatorCount`, after which the waiting thread takes over the slot of the UI thread in native code, plus the start and stop of the temporary isolate. In the 20 s, Dart made 295 calls and Flutter drew 171 frames. On macOS the same test showed no wait (longest call 3.9 ms), because a buffer target's `SelectNewest` sends no event. With eight background isolates, the UI isolate itself got no slot until they ended.

After the change, the longest call took 11 ms on the Pixel, 32 ms on the CI x86_64 emulator and 88 ms on the CI macOS runner, whose few CPUs the seven isolates keep busy. The test therefore fails on a call of 100 ms or longer, and only on Android: a choice that waits for an event takes at least the 120 ms timeout, and only an Android choice sent an event.

Alternatives considered:

- Keep the listener and call it outside `callback_mutex_`, from a queue that one thread per map drains. The platform thread then doesn't wait, but the draining thread still waits in the VM, events of one map wait behind each other for seconds, and `Dispose` needs another way to make sure that no event follows it.
- Link `dart_api_dl` and initialize it with `NativeApi.initializeApiDLData`. This works, but adds vendored Dart SDK sources to the Android, Darwin and native-test builds, for one function that `NativeApi.postCObject` provides.
- Post the event's fields as a `kArray` of values, so that Dart frees nothing. This avoids native memory in queued messages, but needs a second encoding of every event field next to `map_texture_event`.

### D579: Dispose posts an end message, and Dart closes the port when it arrives

`Dispose` keeps taking `callback_mutex_`. Under it, it posts a `kNull` message and sets the port to `ILLEGAL_PORT`, so that `Deliver` posts nothing after it. `Dart_PostCObject` doesn't block, so holding the mutex across it is safe. Dart keeps the receive port open after `dispose` and closes it when the `kNull` message arrives. Events that were posted before the dispose arrive first: the handler frees them and, because `_disposed` is set, doesn't report them. So no event reaches Dart's streams after dispose returns, and no queued event leaks. When `map_texture_create` fails, Dart closes the port at once, because no map posts to it.

Alternative considered: close the port in `dispose`. A closed port drops its queued messages, and with them the native events that only Dart frees.

### D580: Dart reports the frame that it chooses on Android

`MapTexture::SelectNewest` on a surface target no longer calls `Emit(MAP_TEXTURE_EVENT_FRAME_DISPLAYED, ...)`. It still records the presentation in `frame_stats_`. `map_texture_frame` gets an `int32_t displayed` field: 1 when choosing the frame counts as its display, which is the case for a surface target, else 0. When `displayed` is 1, `_FfiMapTextureController.selectNewest` sends the frame, with no display time, to the map's event port. When the message arrives, the handler sets `displayedFrame` and adds the frame to `frames`, as `_onEvent` did for the event, so the report arrives after the Flutter frame and after the events sent before it, as the event did. This removes the only event that the platform thread sent.

At first `selectNewest` set `displayedFrame` and added the frame to `frames` itself. `frames` is an asynchronous broadcast stream, so its listeners ran in a microtask right after the build that chose the frame. On the Pixel, "Pan with polylines" in `polyline_layer_test.dart` then failed each time: the frame that removes the widget tree at the end of a test rebuilt `MapTextureLayer`, which chose a new frame, and the layer's `frames` listener scheduled another frame before Flutter checked that no frame callback remains. The event had arrived after that check.

Alternative considered: Dart decides from `Platform.isAndroid`. The field keeps the decision with the render target, which knows whether choosing a frame displays it.

### D581: Native tests receive events through a fake post function

`test/native/map_texture_tests.mm` passes a test function in place of `NativeApi.postCObject`. It reads the event address from the `kInt64` message, hands the event to the existing `OnEvent`, and records `kNull` messages, so that tests can check that `Dispose` posts the end message last. The tests exercise the same `Deliver` code as the app.

## Risks / Trade-offs

- [The handler runs later than the listener did] → Both deliver a message to the isolate's event loop, so the time at which Dart sees an event doesn't change.
- [The `Dart_CObject` declaration in the core differs from the VM's] → It mirrors the stable `dart_native_api.h` layout, and the integration tests receive every event type through it on each platform.
- [Events queued when an isolate shuts down leak] → The VM drops the queued messages of a closed port, so the native events in them aren't freed. This happens only for the events queued at the shutdown of an isolate with a map. Before this change, a listener call at that time ended the process.
- [Android reports `frames` from Dart, not from native] → The report has the same fields and no display time, as before. The Android integration tests of `frames` cover it.
