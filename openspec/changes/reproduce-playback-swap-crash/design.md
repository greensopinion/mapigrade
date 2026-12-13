## Context

See proposal.md for the motivation. `openspec/changes/archive/2026-12-13-reproduce-adreno-swap-crash/` has the earlier stress test, its hooks, its log lines (D493) and its results. "The target file" is `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`.

### Evidence

The stacks are in the Epic Ride Weather server repository, in `docs/error-triage/2026-12-13-build-2632.md` and `docs/error-triage/2026-12-11-build-2629-crashes.md`.

- All 3 tombstones, from 2 accounts, show a read of address 0x10 in the driver, in a swap that `EndDemands` services before a target task replaces the window. Only a change of the map's physical size leads there.
- One stack of build 2629 ("stack 1") crashes in the normal render instead (`ServiceDriver`).
- We named the MapLibre frames with the matching of the change `name-android-ffi-frames`. Both paths have the same frames from `Worker::pump` to the swap:

  ```
  HostSurfaceTarget::end_frame <- BackendGfx::render <- Worker::render
    <- Worker::evaluate <- Worker::run_queued <- Worker::pump
  ```

- `Worker::run_queued` takes a demand from the queue. A demand that has waited for an update of an idle map would go from `pump` to `evaluate` directly. The frame that crashed was therefore demanded recently. In the `EndDemands` stacks its demand was waiting for map commands, such as a resize or a camera move, and the map's update then released it.
- `barrier` in mln-rs renders such a demand before it ends the others, so `EndDemands` presents a frame into a window that is about to be replaced.

### What the app does

The app has had route playback since 2026-12-01, and it is on for every account. The triages of builds 1327 to 1347 list no `native crash map=1`; the reports start with build 1379, except one of build 1339 that looks like a different crash. The app also changed its mapigrade version in that time, so the dates alone prove nothing.

| Step | What the app does |
|---|---|
| Start | The map's height animates from 400 to the page's height in 350 ms (`Curves.easeInOut`), while the page scrolls. Each Flutter frame lays the map out at a new size. |
| Play | The camera moves to the route in 3 s, then follows it with one `jumpTo` per frame, at a pitch of 65°. Terrain and building heights increase with the pitch up to 15°. |
| End | The height animates back to 400 in 350 ms, while the camera moves back in 800 ms. The map is still tilted and has terrain. |

mapigrade creates a reader and a window for each new physical size. An animation of 350 ms has about 20 sizes at 60 Hz and about 40 at 120 Hz. The map thread creates an EGL surface, and installs the window, only if no later reader exists by then (D358). A slow map thread therefore installs few of the windows: on the Pixel 4a (5G), at most 1 of about 20 while the map grows and at most 2 while it shrinks.

### What the earlier stress test lacked

It ran on the Galaxy Z Flip8 `b8q-37`, whose driver has the build hash `2e66171171`. Stack 1 has the same hash, so a driver build that crashes in production passed the test. The test had bursts of 4 resizes, a flat style with 6 layers and files only, no pitch and no terrain.

### Constraints

- mapigrade doesn't see the swap, only the frame result after it.
- `run.sh` and Device Run stop a run after 3 minutes, and a crash ends the run.
- `run.sh cloud` runs a build on a cloud device only after it passes on a connected Android device.
- The release manifest of `device_tests` removes the `INTERNET` permission.

## Goals / Non-Goals

**Goals:**

- Reproduce the crash with the app's sequence, or record what was run without it.
- If it is reproduced, find the step that it depends on, and whether mapigrade or mln-rs uses EGL incorrectly or the driver has a defect.

**Non-Goals:**

- A fix or a workaround.
- A permanent stress test in `device_test.dart` or in CI.
- A Vulkan render target.

## Decisions

### D502: Test in the `device_tests` app

The test copies the app's sequence in `packages/device_tests`, on the branch `experiment-adreno-swap-crash`. The variants need hooks in mapigrade, which that branch has already, and the test repeats the sequence without a login or navigation. It is a release build with the FFI build that the app contains.

Alternative: the real app on the cloud device. It has every condition, but needs an account and a script that operates its screens, and gives fewer cycles per run. It is the last step of D506.

### D503: The test repeats the app's playback

The test runs for 120 seconds. It repeats this cycle, with a new map for every fifth cycle:

1. Show the map at a height of 400 and the view's width, in a page that scrolls.
2. Animate the height to the page's height in 350 ms with `Curves.easeInOut`, while the page scrolls the map to its top.
3. Move the camera to a pitch of 65° in 500 ms, with top padding as in the app. Terrain and building heights increase with the pitch, as `MapigradePitchRamp` of the app sets them.
4. Follow a route for 1 second with one `jumpTo` per frame.
5. Animate the height and the scroll offset back in 350 ms, and start the camera's return to its first position in 800 ms at the same time.

The test overrides the device's setting that turns animations off, because cloud devices have it, and Flutter then shortens each animation to a twentieth.

The test changes the size through the widget's layout, as the app does, and not through `texture.resize`. The map has a route line and markers.

Step 3 is 500 ms instead of the app's 3 s, to have more cycles. A cycle takes about 3 seconds, which gives about 40 cycles and 80 animations.

Other differences from the app, found when the test was compared with its code:

- The map is as wide as the view and as high as the page. In the app it is 48 pixels narrower, and leaves space for the playback controls.
- The camera starts to move as soon as the map has grown. The app first computes the route's camera path on another isolate.
- The route is followed at 500 logical pixels per second, the app's full speed. The app accelerates to it from 75.
- The pitch stays at 65°. The app lowers it where terrain hides the rider.
- The forecast panel, the playback controls and the rider's dot are left out. Flutter draws them, and they don't change the map, except that the panel's height increases the top padding.

The test fails when the map reports an error other than a failed load, or when no frame arrives for 20 seconds. At its end it logs the number of cycles, windows and frames.

### D504: A public style with terrain

The style is OpenFreeMap's Liberty with Mapterhorn's terrain and a hillshade, as `packages/demo/lib/src/common/terrain_style.dart` makes it. It has vector tiles, glyphs, a sprite and 3D buildings, and needs no key. The route is in mountains, so that the terrain isn't flat.

The branch allows the `INTERNET` permission in the release manifest. Before the first cycle, the test waits until the map is fully loaded, flat and at the pitch of 65°, and fails if it isn't within 90 seconds (20 in run 2, which failed while tiles likely arrived slowly, and 45 in runs 3 and 4), so that a run without a network isn't counted as a run without a crash.

Alternative: the app's own style. Its tiles need a key, which would be in the APK that we upload. D506 has it as a later step.

### D505: Each variant changes one step

| Variant | Change | Question |
|---|---|---|
| `playback` | None | Does the crash occur? |
| `playback_one_resize` | The map gets its new height at once | Does it need several replacements in succession? |
| `playback_no_terrain` | No terrain and no hillshade; the pitch stays | Does it need the offscreen passes of terrain? |
| `playback_no_share_bind` | `SetNonBlockingSwap` isn't called | Does making the surface current on the share context cause it? |
| `playback_no_presentation_time` | `eglPresentationTimeANDROID` isn't called | Does it need the timestamp? |
| `playback_late_destroy` | The target file keeps the last 2 replaced surfaces, with their windows, and destroys the oldest | Does it need the destruction of the previous surface soon after the replacement? |
| `playback_rotate` | The activity changes its orientation once per cycle, while the map shrinks | Does it need a change of the application's window? |

- The hooks for the share context and the presentation time exist (D494). `playback_late_destroy` needs a new one.
- `playback_rotate` changes to landscape while the map shrinks, and back to portrait after the cycle, because a map in landscape is already higher than the page and wouldn't grow.
- `playback_no_share_bind` can deadlock. A run that times out gives no result for the crash.
- The result of `playback_one_resize` also says whether the workaround in the app would be sufficient.

### D506: The order of the cloud runs depends on the results

```
run 1: playback
  |
  +-- crash --> run 2: playback
  |               |
  |               +-- crash --> the variants of D505 except playback_rotate,
  |               |             then repeat each variant that didn't crash
  |               +-- no crash --> stop and ask the user
  |
  +-- no crash --> run 2: playback_rotate
                    |
                    +-- crash --> stop and ask the user
                    +-- no crash --> stop: not reproduced
```

- The user approves the maximum of 10 runs and the estimated cost before run 1. Another run needs another approval. The approval of the earlier change doesn't apply.
- The device is `b8q-37`. If it isn't available, ask the user.
- A crash counts only if its backtrace has `eglSwapBuffers` in `libGLESv2_adreno.so`. Stop for any other failure and find its cause.
- A variant supports a conclusion only after two runs without a crash, when both `playback` runs crashed. Record it as likely, not confirmed, because two runs can pass by chance.
- **Changed after run 6, with the user's agreement:** the cloud runs end with run 6, with 4 of the 10 runs unused. The other variants and the repeats aren't run. Both `playback` runs crashed in their first shrink transition, and `playback_no_terrain` completed 45 of them, so a pass by chance is very unlikely. The remaining variants wouldn't identify the render pass that the crash needs. A test of a fix can.
- If the crash isn't reproduced, the next steps are, in this order and each with the user's approval: the app's own style with a temporary key, then the real app with a script that starts and ends playback.

### D507: Copy the driver library from the device

The test finds the path of `libGLESv2_adreno.so` in `/proc/self/maps` and copies the file into the directory that `run.sh` saves with the evidence. It does so before the first cycle, so that a crash doesn't prevent it.

With the library we can disassemble the functions of the stacks and find which object is null. Stack 1 has the same build hash as this device's driver, so its addresses apply even if the crash isn't reproduced. The library is proprietary: keep it out of Git and don't publish it.

Alternative: a firmware image of a phone from the reports. It is a download of several gigabytes for each phone, and we haven't checked which images are available.

### D508: What counts as the cause

The result names one of these:

- **Incorrect use of EGL** by mapigrade or mln-rs, with the rule of the EGL specification or Android's documentation that the call breaks.
- **A driver defect**, with the shortest sequence of calls that we found to trigger it. The fix is then to stop making that sequence in mapigrade or mln-rs, for every application.
- **Not found**, with what was ruled out.

## Risks / Trade-offs

- [The crash needs a condition that only the app has, such as its style, other plugins or a long session] → The further steps of D506.
- [Riders see the crash rarely, so 120 seconds without it say little] → The result states the number of cycles, windows and frames, and doesn't call the hypothesis wrong.
- [The connected phone crashes or is too slow for the test] → A crash on it is a reproduction: stop and tell the user. The test has no minimum rendering speed.
- [The cloud device has no network, or a tile server is slow] → The wait of D504 fails the run before the first cycle.
- [The log lines change the timing] → They are those of D493, one per frame, and none in the 1 ms wait loop.
- [An application can't read the driver library] → Record it and continue. The variants don't depend on it.
- [More replaced surfaces use more memory in `playback_late_destroy`] → It keeps at most 2.
