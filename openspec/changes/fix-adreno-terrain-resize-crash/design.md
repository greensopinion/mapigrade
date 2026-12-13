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

**Constraints**

- mapigrade's pin is the hosted build `maplibre-native-ffi-6d1a5ed-2`, with mln-rs `5674e95a8`. mln-rs `main` is 224 commits ahead and has breaking changes, so an mln-rs fix for mapigrade is a commit on the pinned commit.
- Edits in `third_party/maplibre-native-ffi-src/third_party/mln-rs` are used by `scripts/build_maplibre_ffi.sh android-arm64` without a fork commit, and `device_tests` uses `third_party/maplibre-native-ffi` when it exists (`mapigrade.ffiDir`).
- 2 of the 6 cloud runs of the earlier change gave no result, because the map didn't load in time.

## Goals / Non-Goals

**Goals:**

- One change, in mln-rs or mapigrade, with which `playback` passes twice on `b8q-37`.
- That change delivered on a branch of mapigrade from `main`, with a device test of the sequence and a CHANGELOG entry.
- The cause named as far as the experiments show it, in `results.md` of this change.

**Non-Goals:**

- A release of the packages. `docs/releasing.md` covers it, after this change.
- The exact defect in the driver, or a report to Qualcomm or Samsung.
- The mln-rs version of the open change `adopt-ffi-0-202612-3`.
- A workaround in the Epic Ride Weather app.
- The variants of D505 that weren't run.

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

### D512: At most 10 cloud runs, approved before the first

The user approves the maximum of 10 runs and the estimated cost before the control run. The worst case of D511 is 7 runs; D516 adds 3. Another run needs another approval. The device is `b8q-37`; if it isn't available, ask the user.

### D513: The mln-rs fix reuses the ground depth textures

If E1 is the fix, the patch is E1's change, with tests:

- `GroundDepth::texture` returns the existing texture when its width and height are each at least half the frame's, and its area is at most 4 times the needed area. Otherwise it makes a texture of half the frame's size, as today.
- The render pass draws into the whole texture, as today. The shaders use the texture's own dimensions, so a larger texture gives a finer depth and no other difference.
- A map that shrinks makes no new texture. A map that grows makes one per new size, as today; no run crashed while the map grew. If E1 crashes in a grow transition, round the new size up to a multiple of 256 pixels and repeat E1.
- The limit of 4 times the area releases the memory of a map that became much smaller. From the app's largest size to its smallest the ratio is 1.75, so the transition makes no new texture.

Tests in mln-rs: a unit test of `GroundDepth::texture` for the shrinking, growing and 4-times cases, and the existing render tests of terrain unchanged.

Alternative: one texture of a fixed size. The depth would be coarser than today on large maps. Alternative: a new texture only once the size has stopped changing. mln-rs has no notion of a settled size, and a frame during a transition would then read a depth texture of another aspect ratio, which this decision also allows but only towards the finer side.

### D514: Delivery of an mln-rs fix

1. A commit on the fork `greensopinion/mln-rs`, on a branch from the pinned commit `5674e95a8`.
2. A fork commit of the FFI that records it (the `maplibre-ffi-fork` skill), a hosted build and the pin (the `maplibre-ffi-pin` skill).
3. On a branch of mapigrade from `main`: the pin, the device test (D516) and the CHANGELOG entry.
4. In `docs-local/`: drafts of an mln-rs issue, with the driver's stack and the sequence that triggers the crash, and of a pull request with the patch rebased on mln-rs `main`. We post them only with the user's approval.

Each push, the prerelease and each post is a public action and needs the user's approval when it is due.

### D515: Delivery of a mapigrade fix needs a review of the specs first

If E2 is the fix, stop before implementing it on `main`. During a transition the map would display frames of an earlier size for longer, which the requirements "Viewport size and pixel ratio", "Display slots" and "Surface replacement and removal on Android" constrain. Update this change's specs and design with the user (`/opsx:update`), then continue. The same applies to E3 as far as its cost per frame is concerned: measure the frame time with and without the flush on the Pixel before delivering it.

### D516: A device test of the sequence, and the last verification

The device test `terrain resize` uses the style and tile of the existing test `terrain`, without the network: a map at a pitch of 60° with a circle on raised terrain changes its height in each Flutter frame for 320 ms, to twice its height and back, 5 times, and then checks the pixels of the test `terrain` at the last size. A circle makes MapLibre draw the ground depth render pass, because the terrain can hide it. The cloud device has animations turned off, so the test sets the sizes itself from a ticker and doesn't use an implicit animation.

Cloud runs, within the limit of D512:

1. The device tests with the fix on `b8q-37`: they must pass.
2. `playback` with the delivered build, once: it must pass. The experiment's build and the hosted build are compiled differently.
3. The device tests without the fix, once, to record whether `terrain resize` alone reproduces the crash. It is a regression test for this defect only if it does. If it doesn't, it remains a check of the sequence, and `playback` on the experiment branch remains the proof.

The test must keep the device tests within their 2 minutes ("Duration").

## Risks / Trade-offs

- [The logs of D510 change the timing, and the control doesn't crash] → Stop and ask the user. The fallback is the test of the earlier change without the size log.
- [None of the experiments stops the crash] → `results.md` records what each excluded. The next candidates are the hillshade's prepare passes and the terrain's drape passes, which have the tiles' sizes and not the frame's.
- [E1 stops the crash on `b8q-37` but not on other Adreno GPUs or driver builds of the reports] → The fix removes the only step that differs between a transition and constant rendering in that pass. The app's crash reports after the release are the check.
- [The map doesn't load on the cloud device] → The network check shows it, and the run counts as without a result.
- [mln-rs's maintainers want another form of the fix] → mapigrade's hosted build has our patch until an FFI release has theirs.
- [A hosted pin with a stable version of the packages] → The release decides it (`docs/releasing.md`); see Open Questions.
- [A larger depth texture after a shrink uses more memory] → At most 4 times the needed area, of a texture with a quarter of the frame's pixels.

## Migration Plan

No migration for applications: the fix changes no API. Rollback is the earlier pin, or a revert of the mapigrade commit.

## Open Questions

- Which version has the fix: a prerelease such as `1.0.2-beta.1`, or `1.0.2` with an exception for the hosted pin as 1.0.0 had. The user decides at the release.
