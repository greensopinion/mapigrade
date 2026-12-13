## 1. Setup

- [x] 1.1 Ask the user whether to commit the uncommitted code of the earlier change on the branch `experiment-adreno-swap-crash`; verify that `git status` in its worktree then lists only `packages/device_tests/infra/.terraform`
- [x] 1.2 Allow the `INTERNET` permission in the release manifest of `device_tests` on the branch; verify it in the merged manifest of a release APK
- [x] 1.3 Copy the driver library as D507 describes; verify on a connected Android phone that `run.sh local` saves it, and that its build ID equals that of the file that `adb pull` gets. Verify that Git ignores the saved file

## 2. Stress test

- [x] 2.1 Write the style of D504 and the wait for a fully loaded map; verify on the connected phone that the map shows terrain at a pitch of 65° in a screenshot, and that the test fails within 30 seconds without a network
- [x] 2.2 Write the cycle of D503 and the test file `playback`; verify on the connected phone that the test passes in less than 3 minutes, and in the log that both animations install at least their first and their last window (checked on the cloud device; changed from "several windows" after run 2, see `results.md`), that driver work lines from `EndDemands` occur during them, and that the end line states the number of cycles, windows and frames
- [x] 2.3 Compare the sequence of sizes and cameras with the app's code (`route_forecast_content.dart`, `forecast_playback_layout.dart`, `route_playback_player.dart`, `mapigrade_pitch_ramp.dart`); verify that the only differences are those that D503 and D504 state
- [x] 2.4 Add the hook of `playback_late_destroy` and the test files of the variants (D505); verify in the connected phone's log that each variant changes only its own step, and that the number of open readers returns to 0 after each map is disposed. Record a deadlock of `playback_no_share_bind` if it occurs
- [x] 2.5 Run `playback` 3 times in succession with `run.sh local --repeat 3`; verify that each run passes in less than 3 minutes

## 3. Cloud runs

- [x] 3.1 Ask the user to approve the maximum number of runs and the estimated cost (D506); don't start a cloud run before the approval. Verify that `b8q-37` is available
- [x] 3.2 Run `playback` once on the cloud device; verify that the evidence has the complete log and the driver library, and record in `results.md` the driver version, the result, the number of cycles, windows and frames, and for a crash the registers, the backtrace and the last driver work line
- [x] 3.3 Do the further runs that D506 selects (runs 4 to 6; D506 changed after run 6); verify that `results.md` has a row for each run

## 4. Cause

- [x] 4.1 If the library was copied, disassemble the driver functions of the stacks with the NDK's `llvm-objdump`; record in `results.md` which read fails and what the code shows about the null object, or that the code doesn't show it
- [x] 4.2 Name the cause as D508 describes, and state for each variant whether it supports it; verify that the user has reviewed it
- [x] 4.3 Record the next step: a change that fixes the cause, or a further step of D506; verify that the user has agreed to it
