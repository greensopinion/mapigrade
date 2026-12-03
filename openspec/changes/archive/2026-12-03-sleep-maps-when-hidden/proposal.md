## Why

iOS terminates a backgrounded app with a map instead of freezing it. iOS freezes a suspended app only while its dirty shared memory is under a cap (about 76 MB on an iPhone 13 Pro) and its dirty private memory is at least twice the shared memory (`vm_map_freeze`), and Metal resources and IOSurfaces count as shared memory (maplibre/mln-rs#1275). A mapigrade map keeps its render session (about 74 MB of GPU memory in flutter-maplibre's measurement) and its four display buffers (about 12 MB each at full screen on an iPhone 13) while the app is in the background, so the app fails both checks, and the user sees it restart after switching to another app. flutter-maplibre fixed the same defect (flutter-maplibre#713) by releasing each map's render session while the app is in the background (#711) and by flushing Flutter's texture cache (#712).

## What Changes

- A map sleeps while its application is hidden: on iOS while the application is in the background, on Android while the Flutter activity is stopped, and on macOS while the application is hidden or the map's window is minimized. A sleeping map releases its render session and its display buffers. On iOS and macOS it also unregisters its Flutter textures, and on iOS it makes Flutter release the buffers that its texture cache keeps.
- When the application is shown again, the map wakes: it attaches a new render session, allocates display buffers, and renders a frame with the most recent camera. The map keeps its style, sources, overlays, feature state and camera while it sleeps. The renderer rebuilds its tiles from the cache, so the widget shows no map frame for a short time after the wake, and labels fade in.
- On macOS, maps now stop rendering while the application is hidden or the window is minimized. Before this change, macOS maps had no lifecycle handling.
- On Android, the session is no longer kept on a 1x1 pbuffer surface while the activity is stopped.
- A memory warning while a map sleeps has nothing to release.
- On iOS and macOS, the Flutter texture IDs of a map change when it wakes. `MapTextureController.textureIds` returns the current IDs.
- A test hook measures the dirty shared and private memory of the process on iOS the way `vm_map_freeze` counts it, and the change records the memory and the duration of the wake before and after the change on the reference devices.

Non-goals:

- Pausing or releasing a map whose widget is hidden while the application is shown, for example behind another route or in an inactive tab.
- Keeping the last displayed frame, or a snapshot of it, visible while a map sleeps or wakes.
- Suppressing the label fade after a wake.
- Sleeping on window occlusion on macOS.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`: the requirement "No rendering while the application is in the background" becomes "Maps sleep while the application is hidden", which covers macOS and requires the release of the render session, the display buffers and the texture registrations; the requirement "Memory warnings release cached renderer resources" drops the release after the return to the foreground; the requirement "Surface replacement and removal on Android" no longer keeps the loaded tiles across an activity stop.

## Impact

- `packages/mapigrade/src/core`: sleep and wake of a map on its thread, per engine; the C ABI gains sleep and wake functions and the memory census test hook.
- `packages/mapigrade/darwin`: the iOS lifecycle observers put maps to sleep instead of pausing them; new macOS observers for hide and minimize; the Metal target releases and recreates its buffers and texture registrations, and on iOS flushes Flutter's texture cache.
- `packages/mapigrade/android`: the activity stop puts the plugin's engine's maps to sleep; the pbuffer parking is removed.
- `packages/mapigrade/lib`: `MapTextureController.textureIds` reads the current IDs.
- `packages/test_harness`: integration tests for sleep and wake, and the memory measurement.
- `docs/limitations.md`, `docs/architecture.md`, `docs/benchmarks.md`, and `packages/mapigrade/CHANGELOG.md`.
- The public API of `mapigrade` and `flutter_mapigrade` doesn't change.
