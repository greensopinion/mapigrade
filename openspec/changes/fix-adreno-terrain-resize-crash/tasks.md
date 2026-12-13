## 1. Setup on the experiment branch

- [ ] 1.1 In the worktree of `experiment-adreno-swap-crash`, build the unchanged pin with `scripts/build_maplibre_ffi.sh android-arm64` (D509); verify that `playback` passes on the connected Android phone with this build, and that the build output of `device_tests` names the local FFI directory. If the build fails, stop and report
- [ ] 1.2 Add the target size and the surface size to the "driver work" log line (D510); verify on the connected phone that the two sizes differ in lines of a shrink transition and are equal while the size is constant, or record that they never differ
- [ ] 1.3 Add the network check to the wait for a loaded map (D510); verify on the connected phone that the log has a line per check with duration and status, and that with the network turned off the lines state the failure before the wait fails
- [ ] 1.4 Create `results.md` in this change with a table for the runs; verify that it states the build of each step of D511

## 2. Experiments

- [ ] 2.1 Ask the user to approve the maximum of 10 cloud runs and the estimated cost (D512); don't start a cloud run before the approval. Verify that `b8q-37` is available
- [ ] 2.2 Run the control on `b8q-37`; verify that `results.md` has the result, the sizes of the last 3 frames and their surface, and the lines of the network check. If it doesn't crash in `eglSwapBuffers`, stop and ask the user
- [ ] 2.3 Implement E1 in the FFI's mln-rs checkout (D513) and build it; verify on the connected phone that `playback` passes, that the device test `terrain` passes, and in a screenshot of the tilted map that symbols behind the terrain are hidden as with the pin
- [ ] 2.4 Run the experiments in the order of D511 until one has two runs without a crash, or all have crashed; implement E2 and E3 only when the order reaches them, and verify each on the connected phone before its cloud run. Verify that `results.md` has a row for each run
- [ ] 2.5 Record in `results.md` the cause as far as the experiments show it, and which experiment is the fix; verify that the user has reviewed it. If none is, stop and ask the user

## 3. Delivery of an mln-rs fix (if E1 or E3 is the fix)

- [ ] 3.1 For E3, measure the frame time of a tilted map with terrain on the connected phone with and without the flush (D515), and ask the user whether to deliver it; verify that `results.md` has the measurement and the answer
- [ ] 3.2 Commit the patch with its tests on a branch from mln-rs `5674e95a8` (D513, D514); verify that `mise exec -- cargo nextest run -p mln-rs-engine` passes and that the new test fails without the patch
- [ ] 3.3 With the user's approval, push the branch to the fork and make the FFI's fork commit (the `maplibre-ffi-fork` skill); verify that the fork commit records the mln-rs commit
- [ ] 3.4 Make the hosted build and, with the user's approval, its prerelease, and switch the pin on a branch of mapigrade from `main` (the `maplibre-ffi-pin` skill, including its checks after a switch); verify that the checksums of the uploaded assets match
- [ ] 3.5 Write the drafts of the mln-rs issue and of the pull request, with the patch rebased on mln-rs `main`, in `docs-local/` (D514); verify that the rebased patch passes the mln-rs tests, and ask the user whether to post them

## 4. Delivery of a mapigrade fix (if E2 is the fix)

- [ ] 4.1 Stop and update this change's specs and design with the user (D515); verify that `openspec validate fix-adreno-terrain-resize-crash --strict` passes after the update
- [ ] 4.2 Implement the fix on a branch of mapigrade from `main`, with the tests that the updated specs require; verify that the tests of `packages/mapigrade` and the Android integration tests of `packages/test_harness` pass on the connected phone

## 5. Device test and last verification

- [ ] 5.1 Add the device test `terrain resize` on the mapigrade branch (D516); verify that the device tests pass on the connected Android phone and on the iPhone 13 within 2 minutes, and that the test fails when the map keeps its first size
- [ ] 5.2 Run the device tests with the fix on `b8q-37`; verify that they pass
- [ ] 5.3 Run `playback` on `b8q-37` with the delivered build, by using the mapigrade branch's pin or code in the experiment worktree; verify that it passes with at least 30 cycles
- [ ] 5.4 Run the device tests without the fix on `b8q-37`; record in `results.md` whether `terrain resize` crashes
- [ ] 5.5 Add the fix to `packages/mapigrade/CHANGELOG.md` and, where its CHANGELOG lists fixes of `mapigrade`, to `packages/flutter_mapigrade/CHANGELOG.md`; verify that the entry states what an application observed and names no internals

## 6. Close

- [ ] 6.1 Delete `third_party/maplibre-native-ffi` and the uncommitted mln-rs edits in the experiment worktree, and commit the test's changes on `experiment-adreno-swap-crash`; verify that `git status` there lists only `packages/device_tests/infra/.terraform`
- [ ] 6.2 Run the unit tests of `packages/mapigrade` and `packages/flutter_mapigrade` and `dart analyze` on the mapigrade branch; verify that they pass, except `the package can be released with its FFI pin` where the pin skill states that it fails as intended
- [ ] 6.3 Ask the user whether to push the mapigrade branch and open a pull request to `main`; verify that the pull request's CI passes, or that the user chose not to push
