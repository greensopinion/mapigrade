## 1. Setup

- [x] 1.1 Create the branch `experiment-adreno-swap-crash` from main in its own worktree (D491), and verify that `git worktree list` shows it.
- [x] 1.2 Make `run.sh` on the branch read the test file from `TEST_FILE`, with `device_test.dart` as the default. Verify that `run.sh local` passes on the Pixel with and without the variable.

## 2. Stress test

- [x] 2.1 Write the log lines of D493, and verify in the Pixel's log that each rendered frame has a driver work line with its window's generation and number of earlier frames, and that readers have lines for creation and closing.
- [x] 2.2 Write the shared stress test (D492) and the `baseline` test file. Verify that it passes on the Pixel, that its log has driver work lines from `EndDemands` and from the normal render, and that it logs the number of windows and frames.
- [x] 2.3 Add sleep and wake to the cycle as an option with its own test file (run 2 of D495), and verify in the Pixel's log that maps sleep and wake.
- [x] 2.4 Add the test hooks and test files of the variants (D494). Verify in the Pixel's log that each variant leaves out only its own step. Record a deadlock of `no_share_bind` if it occurs.
- [x] 2.5 Send SIGSEGV to the application during a local run. Verify that `run.sh` reports a failure, and that the saved log has the backtrace and every line from the start of the test.
- [x] 2.6 Run `baseline` 3 times in succession on the Pixel with `run.sh local --repeat 3`, and verify that each run passes in less than 3 minutes.

## 3. Cloud runs

- [x] 3.1 Ask the user to run `gcloud auth login`. Then list the cloud devices, and verify that the device of D496 is chosen with the user.
- [x] 3.2 Ask the user to approve the maximum number of runs and the estimated cost. Don't start a cloud run before the approval.
- [x] 3.3 Run `baseline` once on the cloud device. Record in `results.md` the GPU and driver version, the result, the number of windows and frames, and for a crash the backtrace and the last driver work line. Verify that the evidence is complete.
- [x] 3.4 Do the further runs that D495 selects, at most 7 in total, and verify that `results.md` has a row for each run.

## 4. Result

- [x] 4.1 State in `results.md` whether the crash was reproduced, and for each hypothesis whether the runs support it, contradict it or say nothing about it. Verify that the user has reviewed it.
- [x] 4.2 Record the next step: a change that fixes the step the crash depends on, a run on an Android 17 device, or a change that avoids the driver's OpenGL path on Adreno 8xx. Verify that the user has agreed to it.
