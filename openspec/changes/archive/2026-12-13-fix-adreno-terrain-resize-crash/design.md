## Context

See `proposal.md` for the motivation, and `openspec/changes/archive/2026-12-13-reproduce-playback-swap-crash/results.md` for the evidence. This section states only what the decisions below depend on.

**What the earlier change found**

- The driver crashes in `LinearizeWorkloadDependencyGraph`: before a flush it sorts the pending render passes by their dependencies, and reads the record of a pass through a null pointer. From the disassembly, a pass that another pass depends on, and that has no workload in the list, gives this null pointer. What removes the workload is unknown.
- `playback` crashed in its first shrink transition in both valid runs, in the third frame that `EndDemands` handled. No window of the transition was installed before the crash.
- `playback_no_terrain` completed 45 shrink transitions. It has buildings at the same pitch, so the offscreen target of translucent fill extrusions, which also has the frame's size, isn't sufficient for the crash.
- The Pixel 4a (5G), Adreno 620, doesn't crash. Only a run on `b8q-37` shows whether a change stops the crash.

**What the code does on a new size (mapigrade 1.0.1, mln-rs `5674e95a8`)**

- `MapTexture::ApplyResize` calls `ReplaceSessionTarget` with the new size and the current `EGLSurface`, before the window of that size is installed, and also when that window is skipped (D358). mln-rs's `HostSurfaceTarget` then draws at the new size into the surface of the earlier size.
- `GroundDepth::texture` (`terrain/ground.rs`) makes a new texture and a new depth attachment when half the frame's size differs from the texture's size. The backend deletes the earlier ones and their framebuffer. The shaders read the texture's dimensions with `textureSize`, so they don't depend on a ratio between the texture and the frame.
- mln-rs `origin/main` has the same code in `GroundDepth::texture`, and no issue about this crash.

**What the experiments of this change found (`results.md`)**

- The control crashed with `playback` and with `playback_offline`, which uses no network and has no symbols. E1, E2 and E4 crashed. E3 wasn't run.
- E5 completed 45 cycles in each of two runs: a new size of a map whose window is unchanged calls `mln_render_session_resize`, and only a newly installed window calls `mln_render_session_set_target`.
- mln-rs's GL backend can't take a surface in place (`LocalTarget::set_surface`), so each `mln_render_session_set_target` destroys the session's EGL context and renderer and makes new ones. mapigrade 1.0.1 calls it for each new size, with the surface that the session already presents to. The crash occurs in the second or third consecutive frame after such a call, while the map draws terrain or hillshade.
- A call of `mln_render_session_set_target` with a new surface didn't crash in 3907 cases.
- On `b8q-37`, maps of `playback` stopped loading after 34 to 38 frames in 3 of 5 runs (D519).

**Constraints**

- mapigrade's pin is the hosted build `maplibre-native-ffi-6d1a5ed-2`, with mln-rs `5674e95a8`. mln-rs `main` is 224 commits ahead and has breaking changes, so an mln-rs fix for mapigrade is a commit on the pinned commit.
- Edits in `third_party/maplibre-native-ffi-src/third_party/mln-rs` are used by `scripts/build_maplibre_ffi.sh android-arm64` without a fork commit, and `device_tests` uses `third_party/maplibre-native-ffi` when it exists (`mapigrade.ffiDir`).
- 2 of the 6 cloud runs of the earlier change gave no result, because the map didn't load in time.

## Goals / Non-Goals

**Goals:**

- One change, in mln-rs or mapigrade, with which the stress test passes twice on `b8q-37`. Reached with E5 and `playback_offline` (D518).
- That change delivered on a branch of mapigrade from `main`, with a device test of the sequence and a CHANGELOG entry.
- The cause named as far as the experiments show it, in `results.md` of this change.

**Non-Goals:**

- A release of the packages. `docs/releasing.md` covers it, after this change.
- The exact defect in the driver, or a report to Qualcomm or Samsung.
- The mln-rs version of the open change `adopt-ffi-0-202612-3`.
- A workaround in the Epic Ride Weather app.
- The variants of D505 that weren't run.
- The maps that stop loading on `b8q-37` (D519).
- A GL backend in mln-rs that takes a new surface in place. The draft issue of D517 describes it.

## Decisions

### D509: Experiments use a local Android build of the FFI

Each mln-rs experiment is an uncommitted edit in the FFI's mln-rs checkout, built with `scripts/build_maplibre_ffi.sh android-arm64` in the worktree of `experiment-adreno-swap-crash`. A mapigrade experiment is a hook in `test_hooks_ffi.dart`, as the variants of D505 are. `third_party/maplibre-native-ffi` is deleted after the experiments, so that later builds use the pin.

The first task builds the unchanged pin this way and runs `playback` on the Pixel. If the local Android build fails, stop and report: the alternative costs a 40-minute build and a public prerelease per experiment.

Alternative: a hosted build per experiment. It needs a fork commit, a push and a prerelease each time, all public.

### D510: The test logs what the earlier runs couldn't show

- **Frame size and surface size.** Each "driver work" line gets the size that the session's target has and the size of the window's surface (`eglQuerySurface`). This confirms or refutes that the crashing frame is drawn at a size other than its surface's.
- **Network check.** While the test waits for the map to load, it requests one tile of the style's vector source every 5 seconds with `HttpClient`, with a timeout of 5 seconds, and logs the duration and the status. When the wait fails, the log shows whether the network answered.
- **Run without a result.** A run that fails before the first shrink transition has no result. It counts towards the limit of D512.

Alternative: log each request of MapLibre. mapigrade has no event per request, and the check above answers the question.

### D511: The order of the experiments

Every run uses the test with the logs of D510.

| Step | Change | Expected if the hypothesis is right |
|---|---|---|
| Control | None | crash in the first shrink transition |
| E1 | mln-rs: the ground depth render pass keeps its texture and depth attachment while they are at least as large as half the frame in both dimensions (D513) | no crash |
| E2 | mapigrade: while the window of a new size isn't installed, the session's target keeps the size of the installed window's surface; a new size reaches the session together with its window | no crash |
| E3 | mln-rs: `glFlush` at the end of the ground depth render pass | no crash |

```
control
  +-- no crash --> stop and ask the user (the logs changed the timing)
  +-- crash --> E1
                 +-- no crash --> repeat E1
                 |                 +-- no crash --> E1 is the fix
                 |                 +-- crash --> E2
                 +-- crash --> E2 (same rule) --> E3 (same rule)
                                                   +-- crash --> stop: record what was
                                                                 excluded, ask the user
```

- E1 is first because it is the candidate of the earlier change, and its fix changes the least: no behavior of mapigrade, and less work per frame.
- E2 is second because it doesn't depend on which render pass causes the crash. It changes what the map displays during a transition, so it is a fix only after a review of the specs (D515).
- E3 is last: a flush in each frame with terrain costs time on every device, and it would only avoid the defect without showing its condition.
- An experiment that crashes is still evidence. E1 with a crash excludes the new ground depth textures as the only condition.
- Two runs without a crash make an experiment the fix. The control crashed in the first of at least 30 shrink transitions per run, so two runs with at least 30 each can't reasonably pass by chance.

**As run.** The order was: control, E1, E2, E4, E5, E5. All but the first control run and E1 used the tests without the network (D518).

| Step | Change | Result |
|---|---|---|
| E4 | mapigrade: a window that D358 skips doesn't end the demand, so no frame is rendered during a barrier for it | crash |
| E5 | mapigrade: a new size of a map whose window is unchanged resizes the session; the target is replaced only for a newly installed window | no crash, two runs |

- E2 crashed with every frame at its surface's size, so the frame's size isn't a condition. We added E4 and E5 then, because the remaining difference between a transition and constant rendering was the replacement of the target itself.
- E3 wasn't run. E5 had its two runs with the last approved runs.
- The Pixel was locked from the E1 check on. The checks of E1, E2, E4 and E5 on the connected phone ran after the cloud runs.

### D512: At most 10 cloud runs, approved before the first

The user approves the maximum of 10 runs and the estimated cost before the control run. The worst case of D511 is 7 runs; D516 adds 3. Another run needs another approval. The device is `b8q-37`; if it isn't available, ask the user.

The experiments used all 10 runs: 3 had no result (D519), and E4 and E5 took 3. The runs of D516 need a new approval for at most 5 runs: 4 planned, and 1 for a run without a result.

### D513: The mln-rs fix reuses the ground depth textures

Not used: E1 crashed in run 3. The edit and its unit tests are in the local worktree `mln-rs-ground-depth-reuse`, which the close of this change removes.

If E1 is the fix, the patch is E1's change, with tests:

- `GroundDepth::texture` returns the existing texture when its width and height are each at least half the frame's, and its area is at most 4 times the needed area. Otherwise it makes a texture of half the frame's size, as today.
- The render pass draws into the whole texture, as today. The shaders use the texture's own dimensions, so a larger texture gives a finer depth and no other difference.
- A map that shrinks makes no new texture. A map that grows makes one per new size, as today; no run crashed while the map grew. If E1 crashes in a grow transition, round the new size up to a multiple of 256 pixels and repeat E1.
- The limit of 4 times the area releases the memory of a map that became much smaller. From the app's largest size to its smallest the ratio is 1.75, so the transition makes no new texture.

Tests in mln-rs: a unit test of `GroundDepth::texture` for the shrinking, growing and 4-times cases, and the existing render tests of terrain unchanged.

Alternative: one texture of a fixed size. The depth would be coarser than today on large maps. Alternative: a new texture only once the size has stopped changing. mln-rs has no notion of a settled size, and a frame during a transition would then read a depth texture of another aspect ratio, which this decision also allows but only towards the finer side.

### D514: Delivery of an mln-rs fix

Not used: the fix is in mapigrade (D517).

1. A commit on the fork `greensopinion/mln-rs`, on a branch from the pinned commit `5674e95a8`.
2. A fork commit of the FFI that records it (the `maplibre-ffi-fork` skill), a hosted build and the pin (the `maplibre-ffi-pin` skill).
3. On a branch of mapigrade from `main`: the pin, the device test (D516) and the CHANGELOG entry.
4. In `docs-local/`: drafts of an mln-rs issue, with the driver's stack and the sequence that triggers the crash, and of a pull request with the patch rebased on mln-rs `main`. We post them only with the user's approval.

Each push, the prerelease and each post is a public action and needs the user's approval when it is due.

### D515: Delivery of a mapigrade fix needs a review of the specs first

This decision was written for E2, which would have changed which frame the map displays during a transition. The fix is E5, and the review, done with the user on 2026-12-13, found no requirement to change:

- With E5 the session draws at the new size into the surface of the installed window until the window of the new size is installed, as mapigrade 1.0.1 does. Only the FFI call that gives the session the new size differs.
- So "Viewport size and pixel ratio", "Display slots" and "Surface replacement and removal on Android" keep their text, and this change's delta specs need no revision.

### D517: On Android, a new size resizes the session while its window is unchanged

`SetTarget` of the Android render target calls `mln_render_session_resize` with the new logical size when the session's target was made for the window that is installed now (the same window generation).

Otherwise it calls `mln_render_session_set_target`, as today: for a newly installed window, for the first target, and after a failed replacement. The render target records the window generation when `Attach` or `SetTarget` gives the session a target. A new pixel ratio needs no condition: `MapTexture::ApplyResize` reattaches the session when the scale factor changes, before it reaches the replacement.

We would make this change without the crash. The FFI header documents `mln_render_session_resize` for a window that changes size, and `mln_render_session_set_target` for a new target. mapigrade 1.0.1 calls the second for each new size, so mln-rs makes a new EGL context and renderer per Flutter frame of a size animation. The outcome of a resize is reported as the outcome of a replacement is (`TargetReplacement`, "Failed render target replacement").

- The other platforms are unchanged. Their targets are textures, and no crash is reported there.
- The tests: the Android integration tests of `packages/test_harness` get a test that changes a map's size in each Flutter frame and checks the displayed frame of the last size. A test hook returns the number of target replacements, and the test checks that it is at most the number of installed windows plus one.
- The benchmark: on the Pixel, 3 runs each of `playback_offline` and `playback_offline_resize_session`, with the frames rendered and the windows installed per run in `results.md`. In one run each, the Pixel rendered 4661 frames in 120 s with the fix and 2756 to 2857 without it, and installed 468 windows against 104 to 116. The benchmark has no threshold. If the fix renders fewer frames, stop and ask the user.
- A draft of an mln-rs issue in `docs-local/` describes that the GL backend makes a new EGL context and renderer for every `mln_render_session_set_target`, with the driver's stack and the sequence that crashes. We post it only with the user's approval.

Alternative: E2 with E5. E2 alone crashed, and E5 alone doesn't. Alternative: a GL backend in mln-rs that takes a surface in place. It would also remove the new context per window, but it is a larger change in code we don't maintain, and the pinned mln-rs is 224 commits behind `main`.

### D518: The tests without the network are the proof on `b8q-37`

`playback_offline` runs the sequence of `playback` with a local style: a local DEM tile of constant altitude, a hillshade layer, the route line, circles and fill extrusions. The control crashed with it 2.4 s after the start (run 6), so it reproduces the crash, and it can't lose a run to D519.

- Where D516 and the specs' evidence name `playback` on `b8q-37`, `playback_offline` is the test that must pass.
- `playback` runs once with the fix too, because it is the sequence of the app with a real style. A run in which the map doesn't load has no result and isn't a failure.

### D519: The maps that stop loading on `b8q-37` are tracked outside this change

In runs 1, 4 and 5, maps of `playback` rendered 34 to 38 frames and then nothing, and didn't load in 90 s. No error was logged, the test's network checks returned HTTP 200, MapLibre's network status was online, and a replaced map behaved the same. The earlier change lost 2 of 6 runs in the same way. The cause is unknown, and an application on such a device would display a map that never loads.

- It is not in this change's scope: it occurs without a size change and without a crash.
- `docs-local/open-gaps.md` has an entry for it, with the evidence in `results.md`.
- Before this change is archived, propose a change that reproduces and explains it (`/opsx:propose`), or record the user's decision not to.

### D516: A device test of the sequence, and the last verification

The device test `terrain resize` uses the style and tile of the existing test `terrain`, without the network: a map at a pitch of 60° with a circle on raised terrain changes its height in each Flutter frame for 320 ms, to twice its height and back, 5 times, and then checks the pixels of the test `terrain` at the last size. A circle makes MapLibre draw the ground depth render pass, because the terrain can hide it. The cloud device has animations turned off, so the test sets the sizes itself from a ticker and doesn't use an implicit animation.

Cloud runs, within the limit of D512:

1. The device tests with the fix on `b8q-37`: they must pass.
2. `playback_offline` with the code of the mapigrade branch, once: it must pass with at least 30 cycles (D518). The experiment's hook and the delivered code differ.
3. `playback` with the code of the mapigrade branch, once: a pass, or no result because the map didn't load (D519).
4. The device tests without the fix, once, to record whether `terrain resize` alone reproduces the crash. It is a regression test for this defect only if it does. If it doesn't, it remains a check of the sequence, and `playback_offline` on the experiment branch remains the proof.

The test must keep the device tests within their 2 minutes ("Duration").

## Risks / Trade-offs

- [E5 stops the crash on `b8q-37` but not on other Adreno GPUs or driver builds of the reports] → The app's crash reports after the release are the check.
- [Each newly installed window still makes a new EGL context and renderer, with the code path that crashes when the surface is unchanged] → No run crashed in 3907 replacements with a new surface. The draft issue of D517 asks mln-rs for a GL backend that takes a surface in place.
- [The renderer is kept across sizes, where 1.0.1 made a new one per size. A defect that depends on kept state can appear, such as the FFI scissor defect that clipped the first frame after a size increase] → The device test of an enlarged map and `terrain resize` compare pixels with the fix, on the Pixel and on `b8q-37`.
- [`mln_render_session_resize` behaves differently from a replacement on a device, such as a frame clipped to the earlier size] → The device test `terrain resize` and the existing check of an enlarged map compare pixels of the last size on every listed device.
- [`terrain resize` doesn't reproduce the crash without the fix] → D516 records it; `playback_offline` remains the proof.
- [The map doesn't load on the cloud device] → The run has no result (D519); `playback_offline` doesn't depend on it.

## Migration Plan

No migration for applications: the fix changes no API. Rollback is a revert of the mapigrade commit.

## Open Questions

- Which version has the fix. It needs no hosted pin, so `1.0.2` needs no exception. The user decides at the release.
