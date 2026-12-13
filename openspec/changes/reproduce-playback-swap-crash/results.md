# Results

The playback test and its variants are on the branch `experiment-adreno-swap-crash`. Run one with `TEST_FILE=integration_test/stress/<name>.dart ./run.sh` from `packages/device_tests`.

## Local runs

Pixel 4a (5G), Adreno 620, driver `V@0490.0`, Android 14, on 2026-12-13. Every run passed in 136 to 138 s without a crash.

| Test | Cycles | Windows | Frames | What the log shows of the variant's step |
|---|---|---|---|---|
| `playback`, 3 runs in succession | 36 each | 94, 87, 90 | 1690, 1674, 1644 | |
| `playback_one_resize` | 43 | 94 | 3006 | 1 reader and 1 window per transition |
| `playback_no_terrain` | 38 | 137 | 3504 | nothing: the log has no terrain lines. The style has neither terrain nor hillshade. |
| `playback_no_share_bind` | 36 | 89 | 1651 | no window has a swap interval; no deadlock |
| `playback_no_presentation_time` | 36 | 88 | 1644 | no driver work line states a presentation time |
| `playback_late_destroy` | 36 | 95 | 1631 | 1 or 2 replaced surfaces kept after each replacement; none in the other tests |
| `playback_rotate` | 35 | 112 | 1843 | the activity changes to landscape in each cycle |

In each run the number of open readers returned to 0 after each map was disposed.

Without a network the test fails within 1 s.

### The Pixel installs few of the windows

In `playback`, a transition creates about 20 readers while the map grows and about 14 while it shrinks. The map thread installs at most 1 window while the map grows and at most 2 while it shrinks, and skips the others, because a later reader exists by then (D358). It installs the last window of most grow transitions only after the transition, during the tilt. `EndDemands` makes about 85 driver work calls per run while the map shrinks and 2 to 4 while it grows.

So the Pixel doesn't show the condition that this change tests: several window replacements in succession during a transition. Whether a phone with a faster GPU installs more of them is open until run 1.

### An error of the first version of the test

The first version disposed a map right after its last cycle. In 12 cases the replacement of the last window was still pending, and the log has "the window replacement failed and ended the session": a dispose ends the wait for the replacement, and mapigrade then abandons the session. The test now waits for a frame of the last size before it disposes a map. The runs of `playback` and `playback_rotate` in the table are from after that change and have no such line. The runs of the other variants are from before it.

## Cloud runs

Galaxy Z Flip8, `b8q-37`: Adreno 840, driver `OpenGL ES 3.2 V@0842.19.11 (GIT@2e66171171, I1fac26e44e, 1777575019) (Date:05/01/26)`, Android 17.

| Run | Test | Session | Result | Cycles | Windows | Frames | `EndDemands` driver work lines |
|---|---|---|---|---|---|---|---|
| 1 | `playback` | `session-d49d5997` | passed, no crash, but not a valid test of the condition | 45 | 154 | 12380 | 70 |
| 2 | `playback` | `session-93f0efb8` | failed before the first cycle: the map wasn't fully loaded in time; no crash | 0 | 3 in the preparation | 802 | 1 |
| 3 | `playback` | `session-3692d288` | **crash in `eglSwapBuffers`**, 6 s after the start, in the preparation's shrink transition | 0 | 3 in the preparation | about 400 | 4 |
| 4 | `playback` | `session-4e4a1ccf` | **crash in `eglSwapBuffers`**, 45 s after the start, in the preparation's shrink transition | 0 | 3 in the preparation | 775 | 4 |
| 5 | `playback_no_terrain` | `session-427c4d45` | passed, no crash | 44 | 183 | 10529 | 220 |
| 6 | `playback_one_resize` | `session-3898400f` | failed before the first transition: the flat map wasn't fully loaded within 90 s; no crash, and no result for the variant | 0 | 1 in the preparation | 35 | 0 |

The evidence of run 1 has the complete log and the driver library (4767776 bytes).

Run 1 isn't a test of the hypothesis, but it is evidence of what the crash needs (see [The cause](#the-cause-task-42)). The cloud device has animations turned off, and Flutter then shortens each animation to a twentieth. The map got at most 3 sizes per transition, where the app's animation gives about 20 at 60 Hz, and at most 2 windows were installed. The test now overrides this setting and fails if animations are still turned off. A widget test of the override gave 23 sizes, and 3 without it. `playback` passed on the Pixel with the override (36 cycles, 92 windows, 1651 frames).

Run 2 failed while the test loaded the tilted map. The map rendered in bursts with pauses of up to 2.5 s until the limit expired, without an error line. That fits map tiles that arrived slowly; the log doesn't show the requests, so this is the likely cause and not a confirmed one. The same load took less than 7 s in run 1. The test waited 20 s for this step, and not the 30 s of D504. It now waits 45 s in total, and logs when the flat map is loaded.

### A transition replaces the window about twice

Run 2 had the animation at full length, and shows how the Flip8 handles it. While the map grew once, in the preparation, the test created 42 readers in 340 ms, one every 8 ms. The map thread installed the first window and the last one, and none of the 40 between them. It handled its commands about every 60 ms during that time.

The likely reason is the check of D358: the map thread skips a window when a later reader exists, and with a new reader every 8 ms there is nearly always one. The app has the same code in mapigrade 1.0.1. So the assumption of this change, that an animation causes many window replacements in succession, is likely wrong for the app too. The crash would need only 1 or 2 replacements, together with another condition.

### The crash of run 3

The device has the system build `CP2A.260605.016`, which 18 of the 28 crash reports have.

```
signal 11 (SIGSEGV), code 1 (SEGV_MAPERR), fault addr 0x0 (read)
  x8 b400007c2eecb008  x9 0x18  x10 b400007cdec8ea98  x11 0  x12 b400007caed4caa0
  x22 b400007b1ec51a50  x24 7  pc 0x7a8b79f1a4  lr 0x7a8b79f8a4
#00 pc 1761a4  libGLESv2_adreno.so (9a385247...!2e66171171!+2436)
#01 pc 23c734  libGLESv2_adreno.so (ae9df584...!2e66171171!+4948)
#02 to #05     libGLESv2_adreno.so
#06, #07       libEGL.so, eglSwapBuffers
#08 to #16     libmaplibre-native-c.so, mln_render_session_service_driver_work
#17            MapTexture::ServiceUntil
#18            MapTexture::EndDemands
#19 to #21     a target task, MapTexture::ApplyCommands, MapTexture::RunOnce
```

- Frames #00 to #07 have the addresses of stack 1. The mapigrade path is that of the 3 tombstones, through `EndDemands`.
- `x11` is the pointer to the vertex's record, and is null. `x9` is the record size, as in the tombstones. This confirms the reading of the code below at the point of the crash. The fault address is 0 and not 0x10, because this driver build reads the record's first 16 bytes before the rest.
- The last driver work line is `frame 405, window 43, 324 earlier frames, caller EndDemands`.

**The window wasn't new, but its size no longer matched the map's.** The session had presented 324 frames into window 43. The map was shrinking, and readers 44 to 70 existed, but none of their windows was installed yet. The map thread had applied map commands since the transition started: the new sizes and the camera moves, with terrain at a pitch of 65°. The two frames before the crash, 403 and 404, were also rendered during the transition, without a crash.

From the code, each new size changes more than the map's viewport. `ApplyResize` calls `ReplaceSessionTarget` with the new size and the current `EGLSurface`, also when the window of that size is skipped later. MapLibre's target for a host surface then draws the next frame at the new size, and its comment states that the host's surface has that size. Here the surface still had the size of window 43. So during a transition the map likely renders frames into a surface of another size. The log doesn't state the size of each frame, so we haven't confirmed this for frames 403 to 405. Drawing to a part of a surface is allowed in OpenGL ES, so this is a possible condition of the crash and not an incorrect use of EGL.

So this crash needed neither a replaced window surface, nor a recent bind of the share context, nor a destroyed surface. `playback_no_share_bind` and `playback_late_destroy` change steps that didn't occur in the 4 seconds before it. The conditions that remain are the new map sizes, with the offscreen textures that MapLibre may recreate for them, and the terrain.

### Run 4 repeated the crash of run 3

Run 4 crashed at the same step, with the same driver addresses (`0x1761a4`, `0x23c734`), the fault address 0, `x9` = 0x18 and `x11` = 0, again through `EndDemands`. Window 43 was installed 34 s before, and the crash came about 140 ms after the first reader of the shrink transition. No window of the shrink transition was installed.

The shrink transition started late because the tilted map took about 33 s to load, against about 3 s in run 3. A variant that doesn't crash could fail at the limit of 45 s, so from run 5 the limit is 90 s, and the instrumentation timeout 4 minutes instead of 3.

In both runs the crash was in the third frame that `EndDemands` handled in the shrink transition: frames 403, 404 and 405 in run 3, and 772, 773 and 774 in run 4. So the crash likely depends on a sequence of steps and not on chance.

Both `playback` runs with the animation at full length that reached a shrink transition crashed in the first one. By D506 the variants follow.

### Run 5: no crash without terrain

`playback_no_terrain` ran 44 cycles and the preparation's transitions, so 45 shrink transitions, without a crash. The two `playback` runs crashed in their first one. `EndDemands` handled up to 6 frames in a shrink transition and 206 in all of them, so the test reached the steps at which `playback` crashed. In each cycle the log has 1 window installed while the map grew, 1 during the tilt, and 2 in nearly every shrink transition.

This log also answers the check of task 2.2: the first and the last window were installed in all 44 grow transitions, where the last one often followed during the tilt, and in 43 of the 44 shrink transitions of the cycles. In the other one the first window was skipped and the last one installed.

The variant removes the terrain and the hillshade together, so it doesn't tell which of them the crash needs. It needs a second run without a crash before it supports a conclusion (D506).

### Run 6 gives no result

The flat map rendered 35 frames in the first 1.3 s. Then the log has no frame for 88 s, until the test failed at its limit. The map had neither changed its size nor its pitch, so the test hadn't reached the step that `playback_one_resize` changes. The log has no crash and no error of the map.

The likely cause is a map request without an answer. The test had fetched the style before that, the device stayed connected to the Wi-Fi, and Android rated the network as valid. MapLibre's HTTP client on Android waits 30 s for a connection or a read, and then retries a connection error, so 3 such waits take the whole 90 s. Runs 2 and 4 also had long loads on this network. We can't confirm this: the test logs neither the requests nor their errors, so the log doesn't exclude that the map stopped for another reason.

## The driver functions of stack 1 (task 4.1)

The copied library has the build ID `17b654a031bbd0729eedbd1d34f9c8aa` and the build hash `2e66171171` of stack 1. Both crash addresses of stack 1 that we checked, `0x1761a4` (frame 0) and `0x23c734` (frame 1, the return address of a call through a function table), are instructions that fit the stack.

Frame 0 is in the driver's reordering of render passes. Its assertions name `LinearizeWorkloadDependencyGraph` in `rxcore.cpp` and `qctdirectedgraph.h`. From the code:

1. Before a flush, the driver gives each pending render pass a number, and has a list of "workloads" to submit, each a record of 24 bytes.
2. It makes a directed graph of them. For each workload it creates or finds the vertex of the workload's render pass, and stores the address of the workload's record in it.
3. Each render pass has a bit mask of the render passes that it depends on. For each bit, the driver adds an edge, and creates the vertex of that render pass if it doesn't exist (`0x176b30`). This doesn't store a record.
4. It sorts the graph and copies the record of each vertex to its new position. At `0x1761a4` it reads the record without checking the pointer.

**The read that fails** is therefore that of the record of a vertex. The code shows one way to reach it with a null pointer: a render pass depends on another render pass that has no workload in the list. Run 3 confirmed the null pointer at run time (`x11` is 0). That a missing workload causes it is our reading of the code.

The other driver builds have other addresses, so for them this is only a comparison. All 3 tombstones have `x9 = 0x18`, the record size that this loop keeps in `x9`, and the fault address 0x10, which is the offset of the loop's second read of the record. Stack 1 has no fault address.

This suggests what a reproduction needs: several render passes pending at the swap, with dependencies between them, such as the offscreen passes of terrain and hillshade, and one that lost its workload. We don't know yet what removes a workload. Deleting or recreating offscreen textures when the map's size changes is a candidate.

### A candidate in MapLibre's rendering

We read mln-rs at the commit that mapigrade pins (`5674e95a8`). With terrain, and a layer whose symbols the terrain can hide, MapLibre draws the depth of the ground in an offscreen render pass of its own, "ground depth", into a texture of half the map's width and height (`terrain/ground.rs`). When the map's size changes, the next frame makes a new texture and a new depth attachment, and the old ones are deleted, with their framebuffer. The end of the pass discards the depth attachment with `glInvalidateFramebuffer` where the context has it. Later render passes of the same frame read the texture.

This fits what the driver code needs: a pending render pass that others depend on, whose attachments were made or deleted just before. It occurs only with terrain, and once per new size that is rendered. It is a candidate and not a finding: nothing shows yet that this is the render pass without a workload. Two variants test it: `playback_no_terrain` has no such pass, and `playback_one_resize` has one new size per transition.

## The cause (task 4.2)

**Likely a driver defect. We narrowed its trigger, but didn't find the exact sequence of calls.**

The driver reads the record of a render pass through a null pointer that it doesn't check, in `eglSwapBuffers`. We found no call of mapigrade or mln-rs that breaks a rule of EGL or OpenGL ES, but we haven't checked every call of the crashing frame, so incorrect use isn't excluded.

### What the crash needs

| Condition | Needed? | Evidence |
|---|---|---|
| Terrain or hillshade | Very likely | `playback` crashed in its first shrink transition in both runs that reached it (3 and 4). `playback_no_terrain` completed 45 (run 5). One run can't tell terrain from hillshade. |
| Several new map sizes in quick succession | Likely | Both crashes were in the third `EndDemands` frame of the transition, after hundreds of frames at a constant size. Run 1 had terrain, but only 3 sizes and at most 2 `EndDemands` frames per shrink transition, and completed 45 cycles without a crash. Its animations were shortened, so more than the number of sizes differed. |
| A window surface replaced during the transition | No | No window of the transition was installed before either crash. The last replacement was 4 s and 34 s earlier. |

The hypothesis of this change, several window replacements in succession, is therefore wrong for the crash that we reproduced. A transition does cause it, but through the new sizes of the map and not through new window surfaces.

### What each variant says

| Variant | Result | Supports the cause? |
|---|---|---|
| `playback_no_terrain` | no crash, 1 run | Yes: the crash needs terrain or hillshade |
| `playback_one_resize` | no result (run 6) | Not known. Run 1 suggests that fewer sizes avoid the crash. |
| `playback_no_share_bind`, `playback_late_destroy` | not run | They change steps of a window replacement. None occurred in the transition before a crash, so these steps are unlikely causes. |
| `playback_no_presentation_time` | not run | Not known. Frames with a presentation time also rendered without a crash, in run 5 among others. |
| `playback_rotate` | not run on the cloud device | Not needed for the crash: it occurred without a rotation |

### The candidate

The ground depth render pass of MapLibre is the candidate (see [above](#a-candidate-in-maplibres-rendering)). It occurs only with terrain, gets new textures for each new size, and later render passes depend on it. No run tested it alone.

## Next step (task 4.3)

**Proposed: a change that tests a fix for the ground depth render pass.** With the fix, `playback` must pass on `b8q-37`; without it, it crashes in the first shrink transition. This tests the cause and the fix together. Candidates, to choose between in that change:

- Keep the ground depth textures while the map's size changes, and make new ones only when the size is settled or larger than the textures.
- Flush after the ground depth render pass, so that the driver doesn't reorder it together with the passes that read it. This costs time in each frame with terrain.
- In mapigrade, give the session fewer sizes during a transition. This doesn't depend on which render pass causes the crash, but every application would see the map at an older size for longer.

The first two are changes in mln-rs. Before the next cloud run, the test also needs a check of the network during loading: 2 of the 6 runs gave no result because the map didn't load in time.

A possible workaround for the app until then is to change the map's height in one step. Run 1 suggests that it helps, but no run has shown it.
