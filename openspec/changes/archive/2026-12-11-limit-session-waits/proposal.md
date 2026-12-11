## Why

An app with mapigrade 0.2.2-beta.1 had a background ANR (report 762974a2): the main thread waited without a limit in `FinishReleases`, called from `DisposeEngineMaps` while the activity was destroyed, because the map thread waited without a limit in `ServiceUntil` for a `set_target` that did not complete. mapigrade 1.0.0 still has both waits. `ee67061` removed one known cause of a `set_target` that doesn't complete, a reader closed during the replacement, but no wait limits the effect of another cause. Such a map also stops rendering, and its map thread calls `mln_render_session_service_driver_work` about 1000 times per second until the process ends.

## What Changes

- Every wait of the map thread for a render session completion (attach, detach, barrier, rendered-feature queries, target replacement) ends after 5 s. Each caller then handles the completion that hasn't run as it already does when a service call fails: a target replacement or a detach abandons the session, a query completes with an error, a barrier is skipped.
- An attach whose completion hasn't run counts as failed: the map thread abandons the session and reports a render error. Before, the map kept a session that wasn't attached.
- After a map is disposed, the map thread stops waiting for every render session completion except a detach.
- When an engine detaches the plugin, the platform thread waits at most 1 s for the maps of that engine to stop. The release thread finishes the release of the maps that haven't stopped, as it does for a map that Dart disposes. This reverses part of the "Multiple Flutter engines" requirement, which says the detach doesn't return before every texture registration of the engine is released.
- This reverses the first point of design D322 of the android-target-cleanup change, which kept the `ServiceUntil` wait unlimited.

No public Dart API, C ABI function or struct layout changes. The native tests get a setter for the 5 s limit.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-texture`:
  - "Multiple Flutter engines": the detach waits at most 1 s for the engine's maps to stop.
  - "Failed render target replacement": a replacement that hasn't completed after 5 s is handled as one that didn't complete.
  - A new requirement, "Render session work that doesn't complete", limits every wait for a render session completion, and ends the waits of a disposed map.

## Impact

- `packages/mapigrade/src/core/map_texture.cpp` and `map_texture.h`: `ServiceUntil`, `AttachSession`, a testing setter for the limit, and `FinishReleases`' contract comment.
- `packages/mapigrade/src/core/map_texture_api.cpp`: `DisposeEngineMaps`. The change applies on Android, iOS and macOS, which all call it or `ServiceUntil`.
- `packages/mapigrade/test/native/map_texture_tests.mm`: an option of `FakeSurfaceTarget` that accepts a replacement and never runs its completion, and tests for the limit, the dispose and `DisposeEngineMaps`.
- `docs/architecture.md`: the statement that the main thread waits for the map thread when an engine detaches the plugin.
- `packages/mapigrade/CHANGELOG.md`: a fix entry for 1.0.1.
- A map whose session work doesn't complete abandons a session each time. On Android an abandoned session keeps its OpenGL objects until the process ends.
