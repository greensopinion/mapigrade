# Results

## Builds

Every run uses the test `playback` of the branch `experiment-adreno-swap-crash` with the logs of D510, and a local build of the FFI for `android-arm64` (D509): `scripts/build_maplibre_ffi.sh android-arm64` in the worktree of that branch, at the FFI commit `6d1a5ed` of mapigrade's pin.

| Step | FFI build | mln-rs | mapigrade |
|---|---|---|---|
| Control | local build of the pin | `5674e95a8`, unchanged | the experiment branch, unchanged |
| E1 | local build | `5674e95a8` with an uncommitted edit of `crates/core/engine/src/render/terrain/ground.rs`: the ground depth render pass keeps its texture and depth attachment (D513) | the experiment branch, unchanged |
| E2 | the control's build | `5674e95a8`, unchanged | the experiment branch with a hook in `test_hooks_ffi.dart`: the session's target keeps the size of the installed window's surface |
| E3 | local build | `5674e95a8` with an uncommitted edit: `glFlush` at the end of the ground depth render pass | the experiment branch, unchanged |
| E5 (added after run 8) | the control's build | `5674e95a8`, unchanged | the experiment branch with the hook `resizeSession`: a new size of a session that keeps its window calls `mln_render_session_resize` and not `mln_render_session_set_target` |
| E4 (added after run 7) | the control's build | `5674e95a8`, unchanged | the experiment branch with the hook `keepDemandForSkippedWindow`: a window task that will be skipped doesn't end the outstanding demand |

## Checks on the connected phone

Pixel 4a (5G), Adreno 620.

| Check | Build | Result |
|---|---|---|
| `playback` with the logs of D510 (tasks 1.1, 1.2) | control | passed: 36 cycles, 8 maps, 94 windows, 1667 frames, 0 failed loads. The build output states `MapLibre Native FFI local build in .../third_party/maplibre-native-ffi, ABIs arm64-v8a` |
| Target size and surface size in the "driver work" lines (task 1.2) | control | 1590 lines with equal sizes and 174 with different sizes. The lines with different sizes are in transitions, e.g. `target 1080x1978, surface 1080x1054` while the map grew and `target 1080x1558, surface 1080x1990` while it shrank, the second from `EndDemands` |
| Network check with the network on (task 1.3) | control | 2 lines before the map was fully loaded, each `HTTP 200, 126711 bytes`, in 210 ms and 97 ms |
| Network check with the network turned off after the first check (task 1.3) | control | the first line states `HTTP 200`; 18 lines, one every 5 s, state `failed: SocketException: Failed host lookup`; then the test failed with `the preparation: not within 90 s`. The map reported no error during the 90 s |
| `playback` (task 2.3) | E1 | 33 cycles without a failure. At 13:31:03 the phone's log has `Going to sleep due to power_button`; the map then slept, and the test failed with `no frame for 20 s`. The failure follows from the locked screen and not from E1, but the run didn't pass |
| Screenshot of the tilted map (task 2.3) | E1 | `playback-tilted.png` shows no difference from the control's. The test takes it after the map grew, when E1 has made a new texture as the pin does, so it doesn't show a frame with a kept texture |
| Device test `terrain` (task 2.3) | E1 | not run then: the Pixel's screen was locked with a credential from 13:31:03 |
| `playback`, repeated after the cloud runs (task 2.3) | E1 | passed: 35 cycles, 7 maps, 85 windows, 1543 frames, 0 failed loads. The library in the app has the checksum of the stripped E1 build (`e23fcb767fde`), not of the stripped control build (`79468443569a`) |
| Device tests, with `terrain` (task 2.3) | E1 | passed: 5 tests in 13 s; `terrain.png` shows the circle on the raised terrain |
| `playback_offline` (task 2.4) | control | passed: 37 cycles, 8 maps, 104 windows, 2828 frames; 1637 target replacements, no resize |
| `playback_offline_surface_size` (task 2.4) | control, E2 | passed: 37 cycles, 8 maps, 109 windows, 2857 frames; 1632 target replacements |
| `playback_offline_keep_demand` (task 2.4) | control, E4 | passed: 37 cycles, 8 maps, 116 windows, 2756 frames; 1650 target replacements |
| `playback_offline_resize_session` (task 2.4) | control, E5 | passed: 43 cycles, 9 maps, 468 windows, 4661 frames; 1792 resizes, 474 target replacements, no crash |

The last six checks ran on 2026-12-13 from 14:50, after the cloud runs, when the Pixel was unlocked. With E5 the Pixel rendered 4661 frames in 120 s, and 2756 to 2857 with the other three tests on the same build. With E5 it also installed 468 windows, and 104 to 116 with the others. One run each, so the difference is an observation and not a measurement.

The Pixel has been locked since the E1 run, so `run.sh cloud`, which first runs the build on the Pixel, can't run. Cloud runs from run 3 use `run_cloud_only.sh`, a temporary untracked copy of `run.sh` that builds and starts the cloud run without the check on the Pixel.

## Cloud runs

Galaxy Z Flip8, `b8q-37`. The limit is 10 runs (D512), which the user approved on 2026-12-13. The device was listed as active with medium availability before the first run. A run that fails before the first shrink transition has no result and counts towards the limit.

| Run | Step | Session | Result | Cycles | Sizes of the last 3 frames (target, surface) | Network check |
|---|---|---|---|---|---|---|
| 1 | Control | `session-aa8fdbc7` | no result: failed with `the preparation: not within 90 s`; no crash | 0 | no transition; the last frame had `target 1080x1200, surface 1080x1200` | 19 lines, one every 5 s, each `HTTP 200, 126711 bytes` in 53 to 145 ms |
| 2 | Control | `session-35aa4b91` | **crash in `eglSwapBuffers`** (SIGSEGV, null pointer read at `libGLESv2_adreno.so` + `0x1761a4`), 9 s after the start, in the preparation's shrink transition, in the third frame that `EndDemands` handled | 0 | `1080x2099`, `1080x2064`, `1080x1861`; the surface of each was `1080x2100` (window 43) | 2 lines before the crash, each `HTTP 200`, in 188 ms and 345 ms |
| 3 | E1 | `session-65019d72` | **crash in `eglSwapBuffers`**, at the same address, 6 s after the start, in the preparation's shrink transition, in the third frame that `EndDemands` handled | 0 | `1080x2096`, `1080x2015`, `1080x1760`; the surface of each was `1080x2100` (window 43) | 1 line before the crash, `HTTP 200` in 253 ms |
| 4 | E2 | `session-41ec2ea7` | no result: failed with `the map fully loaded: not within 15 s` for the third map; no crash | 0 | no transition; every frame had `target 1080x1200, surface 1080x1200` | 15 lines, one every 5 s, each `HTTP 200` in 117 to 253 ms |
| 5 | E2 | `session-64388c23` | no result: failed with `the map fully loaded: not within 15 s` for the third map; no crash | 0 | no transition; every frame had `target 1080x1200, surface 1080x1200` | 16 lines, one every 5 s, each `HTTP 200` in 69 to 126 ms |
| 6 | Control, `playback_offline` | `session-e7bbdf42` | **crash in `eglSwapBuffers`**, at the same address, 2.4 s after the start, in the preparation's shrink transition | 0 | `1080x2099` (equal to its surface), `1080x1995`, `1080x1830`; the surface of each was `1080x2099` (window 44) | none: the test uses no network |
| 7 | E2, `playback_offline_surface_size` | `session-5de89cde` | **crash in `eglSwapBuffers`**, at the same address, 2.3 s after the start, in the preparation's shrink transition, in the third frame that `EndDemands` handled | 0 | `1080x2100` for each, equal to the surface's `1080x2100` (window 43) | none |
| 8 | E4, `playback_offline_keep_demand` | `session-cc192878` | **crash in `eglSwapBuffers`**, at the same address, 2.5 s after the start, in the preparation's shrink transition, in a frame from the callers `render` and `wait` | 0 | `1080x1687`, `1080x1441`, `1080x1409`; the surface of each was `1080x2099` (window 44) | none |
| 9 | E5, `playback_offline_resize_session` | `session-9dec6f09` | **passed, no crash**: 9 maps, 1811 windows, 12096 frames in 121 s | 45 | no crash | none |
| 10 | E5, `playback_offline_resize_session` | `session-b42e3f82` | **passed, no crash**: 9 maps, 2010 windows, 12287 frames in 121 s; 3864 resizes, 2051 target replacements | 45 | no crash | none |

### Run 1: the map stopped loading while the network answered

The first map rendered 35 frames in the 340 ms after its window was installed, and then none for 90 s. The log has no error line of mapigrade and no map error. Each of the 19 network checks got the tile in less than 150 ms, so the network of the device wasn't the cause. Run 6 of the earlier change failed the same way after 35 frames.

The cause is unknown. One candidate, not tested: mln-rs's network monitor for Android (`storage/network_monitor/android.rs`) reports the status offline when `ConnectivityManager.getActiveNetwork()` returns null at its start, and MapLibre then waits with its requests until `onAvailable` arrives. The run with the Pixel's network turned off showed the same behavior: no frame and no error for 90 s.

After run 1 the test replaces a map that isn't loaded within 15 s, at most twice, and logs the map's events while it prepares. A replaced map adds one map and one window before the first transition; the transition itself is unchanged.

### Run 2: the control crashed, in a frame drawn at a size other than its surface's

The crash has the address and the stack of runs 3 and 4 of the earlier change. The first map loaded in 2.5 s, and the test replaced no map. The crashing frame and the two before it were drawn at target heights of 2099, 2064 and 1861 pixels into the window surface of 2100 pixels: no window of the transition was installed before the crash, as in the earlier change. So the logs of D510 didn't prevent the crash, and they confirm that the session draws at a size other than its surface's during a shrink transition.

### Run 3: E1 crashed

The APK of run 3 has the E1 library: the SHA-256 of its `libmaplibre-native-c.so` differs from the control's. In the shrink transition half of each frame's height (1048, 1008, 880) is less than the texture's 1050, so `GroundDepth::texture` returned the kept texture and made no texture and no depth attachment. The crash is the control's. So a new texture of the ground depth render pass isn't the only condition of the crash, and E1 isn't the fix.

### Run 4: three maps of one process didn't load

The test replaced the first map and the second map after 15 s each; they had rendered 35 and 38 frames. The third map didn't load either. Each map reported `StyleLoaded` and `CameraSettled`, and no idle event and no error. The application's UID made 36 DNS requests in 46 s, about what the test's own requests and network checks make; in run 2, where the map loaded, it made 32 in the first 9 s. So MapLibre likely started no requests for tiles, in any map of the process, and a new map doesn't recover from it.

After run 4 the test logs MapLibre's network status and network mode (`mln_network_get_status`, `mln_network_get_mode`) when it creates a map, and when a map isn't loaded within 15 s it logs both again and sets the mode to online (`mln_network_set_mode`) before it replaces the map. This tests the candidate of run 1.

E2 wasn't checked on a phone before run 4: the Pixel was locked, and the emulator's software renderer needed up to 27 s per frame, so `playback` can't run on it. In the 4 frames that the emulator rendered, the "driver work" lines stated the target at the surface's size.

### Run 5: MapLibre's network status was online

The three maps didn't load, as in run 4. When the first map was created and when it wasn't loaded after 15 s, MapLibre's network status was `online` and its mode `automatic`. So the candidate of run 1 is refuted: the network monitor didn't report the status offline. The second and third map ran with the mode set to online and didn't load either. MapLibre wrote no line to the device's log in any run.

What is known about the runs where the map doesn't load (runs 1, 4 and 5, and run 6 of the earlier change):

- each map renders 34 to 38 frames in the first 350 ms, reports `StyleLoaded`, and then renders nothing and reports neither an idle event nor an error;
- every map of the process is affected, and a map created 15 s or 30 s later too;
- requests of the same process to the same host through Dart's `HttpClient` get responses in less than 350 ms;
- the application's UID makes few DNS requests, so MapLibre likely starts no requests or its requests don't reach the network;
- 3 of the 5 runs of this change were affected, and none of the runs on the Pixel.

The cause is unknown, and this change doesn't look for it further. It is a defect of its own: an application on this device would show a map without tiles. It needs its own change.

After run 5 the experiment branch has the tests `playback_offline` and `playback_offline_surface_size`. They run the cycle of `playback` with a style that needs no network: terrain from one tile of constant altitude in a file, a hillshade, the route as a line, circles on the terrain and extruded squares. They have no symbols.

### Run 6: the crash needs no network and no symbols

`playback_offline` passed on an iPhone SE simulator before the run (192 s, 8 maps); the Android emulator's software renderer needed 13 to 18 s per frame with the hillshade, so the test can't run there. On `b8q-37` the test crashed with the stack of the control, in the second frame of the shrink transition that `EndDemands` handled. The style has a background, a hillshade, a line, extruded polygons and circles over terrain of constant altitude from one local tile. So the crash doesn't need vector tiles, symbols, a network request or varied terrain. From run 7 the experiments use the offline tests, which can't fail for a map that doesn't load.

### Run 7: E2 crashed, so the frame's size isn't the condition

In run 7 all 82 "driver work" lines state a target of the surface's size, and the session presented through window 43 from before the transition until the crash. The frames of the shrink transition had the size of the frames before it. So neither a frame drawn at a size other than its surface's, nor a new size of any render pass, is needed for the crash, and E2 isn't the fix. This also explains run 3: E1 removed the new ground depth textures, which weren't the condition.

What the shrink transition still did in run 7 that constant rendering doesn't:

- The main thread created 84 readers, one for each new size. Each queued a window task for the map thread.
- `MapTexture::RunTargetTask` ends an outstanding demand before each task (`EndDemands`, which calls `mln_render_session_barrier`), also when `ReplaceWindow` then skips the window because a later reader exists (D358). The session renders the demanded frame while the map thread waits for the barrier.
- `ApplyResize` called `mln_render_session_set_target` for each new size, in run 7 with an unchanged surface and size.

The crash came in the second or third consecutive frame that was rendered during a barrier, in every run with a crash (runs 2, 3, 6, 7, and runs 3 and 4 of the earlier change). `playback_no_terrain` of the earlier change had 220 such frames and no crash, so terrain or the hillshade is needed too.

### Experiment E4, added after run 7

E4 isn't in D511. With the test hook `keepDemandForSkippedWindow`, the task of a window that `ReplaceWindow` will skip doesn't end the outstanding demand. The first and the last window of a transition still do. The test is `playback_offline_keep_demand`, with the control's FFI build.

The 3 remaining runs: run 8 is E4, run 9 is E3 with `playback_offline`, and run 10 repeats the one without a crash. This departs from the order of D511, which has E3 next, because run 7 shows that the transitions' barriers, and not a size, differ from constant rendering.

### Run 8: E4 crashed, so the barriers aren't the condition

Run 8 had 1 "driver work" line from `EndDemands`, for the first window of the transition, and the crash came 2 frames later in a frame that no barrier rendered. So E4 isn't the fix.

### What every crashing run has in common: a new GL context and renderer for each new size

Read from the code of mln-rs `5674e95a8`, not yet shown by a run:

- `MapTexture::ApplyResize` calls `ReplaceSessionTarget` for each new size, which calls `mln_render_session_set_target` with the current EGL surface.
- The worker's `set_surface` calls `LocalTarget::set_surface` (`ffi/runtime/src/render/local.rs`). It first asks the session's backend to present to the surface. The GL backend doesn't implement `LocalBackend::surface`, so this fails with `Unsupported`.
- `LocalTarget::set_surface` then makes a new backend for the surface (`surface_backend`, `HostSurfaceTarget::with_backend`, `Device::create_surface_context`): a new EGL context in the host's share group. The earlier backend is dropped, which tears down its renderer and its context. `set_surface` returns true, and the worker makes a new renderer, which makes every shader, texture and buffer again.

So while the map's height is animated, the session replaces its EGL context and its renderer once per Flutter frame. That happened in the control and in E1, E2 and E4: E2 called `set_target` with an unchanged surface and size. It fits the earlier results too: run 1 of the earlier change, with at most 3 sizes per transition, didn't crash.

The FFI has `mln_render_session_resize`, which resizes the session's target and map and keeps the backend. mapigrade doesn't call it.

### Experiment E5, added after run 8

With the test hook `resizeSession`, a new size of a session whose window is unchanged calls `mln_render_session_resize`. `mln_render_session_set_target` is called only for a newly installed window. The log has a line "session resized" or "session target set" for each. The test is `playback_offline_resize_session`, with the control's FFI build. Run 9 is E5, and run 10 repeats it if it doesn't crash. E3 gets no run. Its first build was without effect, because the GL backend's `flush(false)` calls no GL function; the second build calls `glFlush` there.

### Run 9: E5 didn't crash

The test ran 45 cycles, each with a grow and a shrink transition, where every run without E5 crashed in the first shrink transition after 2 or 3 frames. The log has no error or warning line of mapigrade.

- The session was resized 3862 times with `mln_render_session_resize`.
- `mln_render_session_set_target` was called 1856 times, each time for a newly installed window, up to 33 times in one transition. None of them crashed.
- The map thread installed 1865 windows, where the control installs 2 or 3 per transition. Without a new renderer for each size, the map thread handles a window task before the next reader exists, so D358 skips few windows.

So a replacement of the target with a new surface, which also makes a new EGL context and a new renderer, doesn't crash, 1856 times. What crashes is the replacement of the target with the surface that the session already presents to, repeated in consecutive frames: the new context is made current on a surface that the earlier context has just presented to, and the earlier context is destroyed.

## Last verification on `b8q-37` (D516)

The user approved at most 5 more runs on 2026-12-13. The fix is commit `afd60f9` of the branch `fix-adreno-terrain-resize-crash` (pull request 102).

| Run | Test | Code | Session | Result |
|---|---|---|---|---|
| 11 | device tests | the fix | `session-1fdc4a51` | **passed**: 6 tests, with `terrain_resize` (circle on the terrain at each of its 3 checks) and `enlarge`; no fatal signal. Started with `run_cloud_only.sh`, because the Pixel ran the benchmark; the same code had passed the device tests on the Pixel twice |
| 12 | `playback_offline` | the fix's code, ported into the experiment worktree; no test hook set | `session-3e50347b` | **passed, no crash**: 45 cycles, 9 maps, 2003 windows, 12214 frames in 121 s; 3864 resizes, 2047 target replacements; no mapigrade error or warning line |
| 13 | `playback` (network) | the same | `session-34491a2d` | **passed, no crash**: 44 cycles, 9 maps, 746 windows, 8914 frames in 120 s; 3751 resizes, 782 target replacements; no mapigrade error or warning line. The maps loaded in this run (D519 didn't occur) |
| 14 | device tests | the fix's branch with the fix disabled: every new size replaces the target, as in 1.0.1 | `session-03afab69` | **passed, no crash**: 6 tests. `terrain_resize` alone doesn't reproduce the crash |

Runs 12 and 13 passed the check on the Pixel first. Their code is the experiment worktree with the fix's `window_swap.h` and the fix's condition in `SetTarget` in place of the hook of E5, so that `playback_offline` and `playback`, which set no hook, run the delivered logic. `playback` is the test that crashed in runs 2 and 3; with the fix it is the first network run of this change that completed its cycles on `b8q-37`.

Run 14 answers the question of D516: the device test `terrain_resize` is a check of the sequence on every listed device, and not a regression test for the crash. `playback_offline` on the experiment branch remains the test that reproduces the crash (run 6) and shows its absence (runs 9, 10 and 12). What `terrain_resize` lacks compared with `playback_offline` is not established; the differences are the map's size (300 x 150 to 300 x 300 logical pixels against the height of the screen), the hillshade layer, the fill extrusions, the route line and the camera that moves. In run 14 two of the test's pixel reads after the last size change showed the circle at (150.0, 110.6) where the frame's projection gave (150.0, 55.2), before a read matched: for some 100 ms the map displayed a frame of the earlier size, stretched. The test waits for a matching frame, so that is within what it accepts. Runs 11 (with the fix) shows no such read.

4 of the 5 approved runs are used.

## Benchmark of the fix on the Pixel (task 4.3)

Pixel 4a (5G), control FFI build, 2026-12-13 from 15:31. Each run is the stress test for 120 s. "Without" is `playback_offline`, which replaces the target for every new size as mapigrade 1.0.1 does. "With" is `playback_offline_resize_session`, the hook of E5.

| Pair | Without: cycles | windows | frames | target replacements | With: cycles | windows | frames | resizes | target replacements |
|---|---|---|---|---|---|---|---|---|---|
| 1 | 37 | 102 | 2807 | 1635 | 43 | 460 | 4698 | 1784 | 466 |
| 2 | 37 | 105 | 2817 | 1641 | 43 | 469 | 4636 | 1771 | 473 |
| 3 | 37 | 100 | 2825 | 1642 | 43 | 455 | 4711 | 1774 | 460 |

- With the fix the Pixel rendered 4682 frames per run on average, and 2816 without it: 1.66 times as many. The runs of each kind differ by at most 1.6%.
- With the fix a run completed 43 cycles and without it 37, so each cycle took less time.
- With the fix the map thread installed about 4.5 times as many windows. The likely reason, not checked: a window task now reaches the map thread before the next window replaces it, where without the fix the map thread was busy with a replacement and skipped the stale windows (D358).
- The counts are for whole runs. They include the frames between the transitions, so the ratio is not the ratio of frames within a transition.

## The cause

Accepted by the user on 2026-12-13 (task 2.5) on the basis of the decisions made with them: the discussion of the fix, the two updates of the design (D517) and the approval of the verifying runs. The user did not read this section line by line.

### What the runs show

| Step | Runs | Result |
|---|---|---|
| Control | 2 (`playback`), 6 (`playback_offline`) | crash in the first shrink transition |
| E1: the ground depth render pass keeps its textures | 3 | crash |
| E2: the target keeps the surface's size | 7 | crash |
| E3: flush after the ground depth render pass | none | not run |
| E4: a skipped window doesn't end the demand | 8 | crash |
| E5: a new size resizes the session | 9, 10 | no crash in 45 cycles each |

Runs 1, 4 and 5 have no result, because the map didn't load.

The crash occurs when mapigrade replaces the session's target with the EGL surface that the session already presents to, in consecutive frames, while the map draws terrain. mapigrade 1.0.1 does that for each new size of a map on Android (`MapTexture::ApplyResize`, `ReplaceSessionTarget`). mln-rs's GL backend can't take a surface in place, so each replacement destroys the session's EGL context and renderer and makes new ones, current on the same surface. The driver then crashes in `eglSwapBuffers` of the second or third such frame.

- The frame's size isn't a condition (run 7), nor is a new texture of the ground depth render pass (run 3), nor a frame rendered during a barrier (run 8), nor the network or symbols (run 6).
- A replacement with a new surface doesn't crash (3907 replacements in runs 9 and 10).
- Terrain or the hillshade is a condition: `playback_no_terrain` of the earlier change replaced the target in the same way and didn't crash. Which of their render passes is needed is unknown.
- Why the driver crashes is unknown. It is likely a driver defect: the calls are valid, and the Adreno 620 of the Pixel doesn't crash.

### The fix

E5 is the fix by the rule of D511: two runs without a crash, where the control crashed in the first transition of each run. It is a change in mapigrade and needs no change in mln-rs and no FFI build: a new size of a session whose window is unchanged calls `mln_render_session_resize`.

What isn't shown yet:

- Since recorded: the delivered code passed `playback_offline` and the network test `playback` on `b8q-37` (runs 12 and 13), and the integration tests and the device tests on the Pixel.
- The device tests `terrain_resize` and `enlarge` compare pixels after size changes with the fix, on the Pixel, the iPhone 15 Pro Max and `b8q-37`. No one has looked at each frame within a transition.
- With E5 the map thread installs about 20 to 30 windows per transition, and each still makes a new EGL context and renderer in mln-rs. That is slow, and it is the remaining use of the code path that crashes with an unchanged surface. A GL backend in mln-rs that takes a new host surface in place would remove it.

### Departures from the design and the tasks

- D511 has no E4 and no E5, and has E3 after E2. E3 wasn't run: after run 7 the evidence pointed away from a single render pass, and 3 runs remained.
- D515 covers a mapigrade fix through E2. E5 is another mapigrade fix: it doesn't change which frame the map displays during a transition, so the review of the specs may be shorter than D515 expects, but the user decides (task 4.1).
- Tasks 2.3 and 2.4 ask for a check of each experiment on the connected phone before its cloud run. E1 ran 33 cycles on the Pixel before its screen was locked, and runs 3 to 10 used `run_cloud_only.sh`. The checks of E1, E2, E4 and E5 on the Pixel ran after the cloud runs and passed (see "Checks on the connected phone").
- All 10 approved runs are used. The runs of D516 (tasks 5.2 to 5.4) need another approval.
- The maps that don't load on `b8q-37` (runs 1, 4, 5) are a defect of their own, without a known cause.
