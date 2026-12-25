# Proposal

## Why

An Android app with mapigrade 1.0.1 reported an ANR. The main thread waited for `callback_mutex_` in `MapTexture::Deliver`: `SelectNewest` sends `MAP_TEXTURE_EVENT_FRAME_DISPLAYED` while Dart builds a frame. Another thread held the mutex while it called the event callback, a `NativeCallable.listener`. For a call from a thread outside the isolate group, the listener trampoline creates a temporary isolate. That thread waited in `IsolateGroup::IncreaseMutatorCount` for an active-mutator slot while a background isolate ran Dart code and the garbage collector was marking. Any thread that sends an event can wait like this, and the main thread waits for it whenever it sends an event or disposes a map.

## What Changes

- The native core sends events to Dart with `Dart_PostCObject` to a native port of a per-map `RawReceivePort`, instead of calling a `NativeCallable.listener`. Posting a message enters no isolate, so it doesn't wait for Dart code, the garbage collector or mutator slots.
- `SelectNewest` no longer sends `MAP_TEXTURE_EVENT_FRAME_DISPLAYED` on Android. Dart reports the chosen frame through `frames` and `displayedFrame` from the frame that the choice returns. Dart code that uses mapigrade observes the same reports as before.
- `map_texture_create` takes the event port and `NativeApi.postCObject` in place of the event callback. The C API is internal to the package, so this is not a breaking change for package users.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: a new requirement that sending an event to Dart doesn't wait for Dart, and that the calls Dart makes on the platform thread, choosing a frame and dispose, don't wait for a thread that sends an event.

## Impact

- `packages/mapigrade/src/core/`: `map_texture.{h,cpp}` (`Deliver`, `SelectNewest`, `Dispose`), `map_texture_api.{h,cpp}` (`map_texture_create`, `map_texture_frame`).
- `packages/mapigrade/lib/src/texture/map_texture_controller_ffi.dart` and `bindings.dart`: the receive port, `selectNewest`, `dispose`.
- `packages/mapigrade/test/native/map_texture_tests.mm`: tests receive events through a fake post function in place of the callback.
- macOS, iOS and Android all use the shared core, so the change affects all three. Web has no native core and doesn't change.
- CHANGELOG: an entry for the fixed ANR.
