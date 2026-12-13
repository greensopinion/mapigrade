## 1. Setup on the experiment branch

- [x] 1.1 In the worktree of `experiment-adreno-swap-crash`, build the unchanged pin with `scripts/build_maplibre_ffi.sh android-arm64` (D509); verify that `playback` passes on the connected Android phone with this build, and that the build output of `device_tests` names the local FFI directory. If the build fails, stop and report
- [x] 1.2 Add the target size and the surface size to the "driver work" log line (D510); verify on the connected phone that the two sizes differ in lines of a shrink transition and are equal while the size is constant, or record that they never differ
- [x] 1.3 Add the network check to the wait for a loaded map (D510); verify on the connected phone that the log has a line per check with duration and status, and that with the network turned off the lines state the failure before the wait fails
- [x] 1.4 Create `results.md` in this change with a table for the runs; verify that it states the build of each step of D511

## 2. Experiments

- [x] 2.1 Ask the user to approve the maximum of 10 cloud runs and the estimated cost (D512); don't start a cloud run before the approval. Verify that `b8q-37` is available
- [x] 2.2 Run the control on `b8q-37`; verify that `results.md` has the result, the sizes of the last 3 frames and their surface, and the lines of the network check. If it doesn't crash in `eglSwapBuffers`, stop and ask the user
- [x] 2.3 Implement E1 in the FFI's mln-rs checkout (D513) and build it; verify on the connected phone that `playback` passes and that the device test `terrain` passes with the E1 build. E1 crashed on `b8q-37` before the check completed, so the check only records that the build was valid
- [x] 2.4 Run the experiments until one has two runs without a crash, or all have crashed (D511, as run: control, E1, E2, E4, E5, E5). Verify that `results.md` has a row for each run, and that `playback_offline` and the tests of E2, E4 and E5 ran on the connected phone, with their results in `results.md`
- [x] 2.5 Record in `results.md` the cause as far as the experiments show it, and which experiment is the fix; verify that the user has reviewed it. If none is, stop and ask the user

## 3. The mln-rs issue

- [x] 3.1 Write the draft of an mln-rs issue in `docs-local/` (D517): the GL backend makes a new EGL context and renderer for every `mln_render_session_set_target`, the sequence that crashes the Adreno driver, and the driver's stack; verify the described code against mln-rs `main`, and ask the user whether to post it. The user decided on 2026-12-13 not to post it; the draft stays in `docs-local/mln-rs-issue-gl-set-target-new-context.md`

## 4. Delivery of the mapigrade fix

- [x] 4.1 Stop and update this change's specs and design with the user (D515); verify that `openspec validate fix-adreno-terrain-resize-crash --strict` passes after the update
- [x] 4.2 Implement D517 on a branch of mapigrade from `main`, with the integration test and the test hook that D517 names; verify that the tests of `packages/mapigrade` and the Android integration tests of `packages/test_harness` pass on the connected phone, that the device test of an enlarged map passes there with the fix, and that the new test fails when every new size replaces the target
- [x] 4.3 Run the benchmark of D517 on the connected phone in the experiment worktree; verify that `results.md` has the frames and the windows of the 3 runs with and without the fix. If the fix renders fewer frames, stop and ask the user

## 5. Device test and last verification

- [x] 5.1 Add the device test `terrain resize` on the mapigrade branch (D516); verify that the device tests pass on the connected Android phone and on an iPhone within 2 minutes (the iPhone 15 Pro Max, by the user's choice on 2026-12-13), and that the test fails when the map keeps its first size
- [x] 5.2 Ask the user to approve at most 5 cloud runs (D512); don't start a cloud run before the approval
- [x] 5.3 Run the device tests with the fix on `b8q-37`; verify that they pass
- [x] 5.4 Run `playback_offline` and `playback` on `b8q-37` with the code of the mapigrade branch in the experiment worktree (D516, D518); verify that `playback_offline` passes with at least 30 cycles, and record the result of `playback` in `results.md`
- [x] 5.5 Run the device tests without the fix on `b8q-37`; record in `results.md` whether `terrain resize` crashes
- [x] 5.6 Add the fix to `packages/mapigrade/CHANGELOG.md` and, where its CHANGELOG lists fixes of `mapigrade`, to `packages/flutter_mapigrade/CHANGELOG.md`; verify that the entry states what an application observed and names no internals

## 6. Close

- [x] 6.1 Delete `third_party/maplibre-native-ffi`, `third_party/ffi-builds`, `run_cloud_only.sh` and the uncommitted mln-rs edits in the experiment worktree, remove the worktree `mln-rs-ground-depth-reuse` with its local branch, and commit the test's changes on `experiment-adreno-swap-crash`; verify that `git status` there lists only `packages/device_tests/infra/.terraform`
- [x] 6.2 Run the unit tests of `packages/mapigrade` and `packages/flutter_mapigrade` and `dart analyze` on the mapigrade branch; verify that they pass
- [x] 6.3 Propose a change for the maps that stop loading on `b8q-37` (D519), or record the user's decision not to; verify that the entry in `docs-local/open-gaps.md` names the change or the decision
- [ ] 6.4 Ask the user whether to push the mapigrade branch and open a pull request to `main`; verify that the pull request's CI passes, or that the user chose not to push
