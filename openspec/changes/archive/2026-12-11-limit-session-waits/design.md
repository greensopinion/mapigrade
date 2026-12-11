## Context

See proposal.md, "Why", for report 762974a2. The two waits in it:

```
main thread (onDestroy)                    map thread
-----------------------                    ----------
nativeDetach                               ApplyCommands
  DisposeEngineMaps                          ApplyResize
    texture->Dispose()                         ReplaceSessionTarget
      disposed_ = true                           set_target submitted
      push Command::Dispose                      ServiceUntil(replaced->Done)
      QueueRelease                                 loop:
    FinishReleases(timeout_ms = -1)                  service_driver_work -> OK/BUSY
      waits until the release thread                 done()? no
      marks the map stopped                          WaitForWake(1)
                                                   reads neither disposed_ nor
                                                   the Dispose command
release thread: JoinMapThread() waits for the map thread
```

- `ServiceUntil` ends only when its completion runs or a service call returns an error other than `MLN_STATUS_BUSY`.
- Every caller already handles the completion that hasn't run, which today happens only after a failed service call: `ReplaceSessionTarget` and `DetachSession` abandon the session (D330 of the report-failed-target-replacement change), `RunQueries` answers "the query did not complete", and `EndDemands` continues. `AttachSession` is the exception: it checks only the `Waiter`'s status, whose initial value is `MLN_STATUS_OK`, so an attach that hasn't completed counts as successful.
- `FinishReleases` already takes `timeout_ms`, and releases the maps that stopped either way. A map that hasn't stopped stays in `Releases()`; the release thread joins it later and posts `FinishRelease` to the platform thread, which is how a map that Dart disposes is released.
- `Teardown` waits up to 30 s each for `mln_map_release` and `mln_runtime_release`.
- D322 of the android-target-cleanup change kept the `ServiceUntil` wait unlimited because a limit left the session with a pending replacement while the caller destroyed a surface the session might still use. D330, which came later, abandons the session and services it once before `ReplaceSessionTarget` returns, and the FFI's contract says that the session no longer uses the caller's graphics objects after that service call.

## Goals / Non-Goals

**Goals:**
- No wait of the platform thread in `DisposeEngineMaps` exceeds a fixed limit.
- No wait of the map thread for a render session completion lasts without limit.
- A map whose target replacement or attach doesn't complete renders again after a new attach.

**Non-Goals:**
- Finding what leaves a `set_target` pending in mapigrade 1.0.0, if anything does.
- Limiting `Teardown`'s waits for the map and runtime releases.
- Limiting the platform thread's waits for the map thread when a map is created or goes to sleep. They wait for a map thread command, and the command runs within the 5 s limit of D474 once the map thread runs it.

## Decisions

### D474: one limit of 5 s for every `ServiceUntil` wait

`ServiceUntil` ends when its completion hasn't run 5 s after the call, and the caller handles it as it handles a failed service call today. A setter for the native tests changes the limit, like `SetWakeFullFrameTimeoutForTesting`.

A target replacement normally completes in a few milliseconds. 5 s leaves room for a slow device under load, and a map with a stuck operation renders again after 5 s.

This reverses the first point of D322 of the android-target-cleanup change: D330 has removed the reason D322 gave.

Alternatives:
- Limit only `set_target`. An attach or a detach that doesn't complete would block the map thread in the same way, and every caller except `AttachSession` already handles the wait that ends early.
- A different limit for each operation. None of the operations has a known duration that would justify a separate value.

### D475: an attach that hasn't completed fails and abandons the session

`AttachSession` checks `attached->Done()` before the status. An attach that hasn't completed emits the render error "attach didn't complete", abandons the session with `AbandonSession` and returns false. `EnsureSession` has already cleared `attach_pending_`, so the map attaches again at the next resize, wake or new window, and doesn't retry in a loop.

Alternative: dispose the session without an abandon. A pending attach may use the target's graphics objects, and `mln_render_session_abandon` is the call whose contract ends that use.

### D476: a disposed map stops waiting, except for a detach

`ServiceUntil` gets a parameter that says whether `disposed_` ends the wait. `DetachSession` passes false; every other caller passes true. Once Dart or `DisposeEngineMaps` has disposed the map, a pending target replacement, attach, barrier or query then ends at the next iteration, so the map thread reaches the Dispose command without waiting up to 5 s.

The detach in `Teardown` keeps waiting, up to the 5 s of D474: a detach that ends early abandons the session, and on Android an abandoned session keeps its OpenGL objects until the process ends. Ending the detach on dispose would do that at every dispose.

Alternative: rely on D474 alone. The dispose of a map with a stuck replacement would then take 5 s more, and `DisposeEngineMaps` would hit its limit of D477 every time.

### D477: `DisposeEngineMaps` waits at most 1 s

`DisposeEngineMaps` calls `FinishReleases` with a `timeout_ms` of 1000. The maps that haven't stopped stay in `Releases()`, and the release thread finishes them as it finishes a map that Dart disposes. The header comment of `DisposeEngineMaps` and the "Multiple Flutter engines" requirement change accordingly.

A map's teardown normally takes tens of milliseconds, so the limit is reached only when a map thread is blocked. It bounds the platform thread's wait also when `Teardown`'s waits for the map and runtime releases take long, which D474 and D476 don't limit.

On Android, the late `UnregisterOnce` runs `MapSurface.release()` after the engine has detached from its JNI. `MapSurface.release()` closes the readers and images before `entry.release()`; if Flutter's `unregisterTexture` throws because the engine is detached, `CheckException` logs and clears the exception. In Flutter 3.47.9, `ImageTextureRegistryEntry.release()` closes its image and calls `FlutterJNI.unregisterTexture`, which throws `RuntimeException` ("Cannot execute operation because FlutterJNI is not attached to native") once the engine has detached; nothing else happens. `entry.release()` is the last call of `MapSurface.release()`, so `Unregister` then deletes the images' and `MapSurface`'s global references as usual, and logcat shows the exception once per such map.

Alternatives:
- Keep the unlimited wait and rely on D474 and D476. `Teardown`'s two release waits of up to 30 s each would remain on the platform thread.
- Return without waiting, as `map_texture_dispose` does. Every detach would then unregister its textures after the engine has detached, also when the map threads stop in milliseconds.

## Risks / Trade-offs

- [A session abandoned after D474 keeps its OpenGL objects on Android until the process ends] → It happens once per stuck operation, and the map attaches again only at the next resize, wake or new window.
- [A legitimate operation takes longer than 5 s on a slow device] → The map reports a render error and attaches a new session. The style isn't loaded again.
- [The service call after an abandon fails again, and the FFI's contract doesn't say whether the session has stopped using the surface then] → Accepted in report-failed-target-replacement; this change adds no case.
- [A map thread that stays blocked after the detach keeps running until the process ends] → D476 ends the waits that `ServiceUntil` controls. A wait inside the FFI isn't affected.
- [A test that waits 5 s for the limit slows the native tests] → The tests set the limit to a short value with the setter of D474.
