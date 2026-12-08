## 1. Checks of the scripts

- [x] 1.1 Write `packages/device_tests/session_results_test.py` (D427), with at least these sessions: all passed, one failed, one timed out, one without a result because of the service, one device missing from the session, a job without a report, a cancelled job, an error that the tests caused, a failure together with a missing device, and an empty session. Verify that `python3 -m unittest session_results_test` passes, and that it fails when `session_results.py` reports a timeout as no result
- [x] 1.2 Add the two steps to `tests.yml` (D427). Verify locally that `shellcheck --severity=warning` passes on `run.sh` and fails on a copy with an undefined variable

## 2. Device tests on the emulator

- [x] 2.1 Write `.github/workflows/device-tests.yml` with a repeat count of 50 (D425, D426), and fix whatever in `run.sh` doesn't work on Linux. Verify with `actionlint`, if it is installed, and that `run.sh local` still passes on a local Android device
- [x] 2.2 After the user approves the push, open a pull request stacked on #72. Verify in its run that the device tests pass 50 times in one job, that the output names an x86_64 emulator's GPU, and that the steps of 1.2 pass. Record the duration of one run and of the job here. Result (2026-12-08): 50 of 50 passed. One run took 12 to 16 s, and the job 21 minutes. GPU: Google SwiftShader; Flutter used OpenGL ES
- [x] 2.3 On the pull request, make one test fail in a temporary commit. Verify that the job fails, that its output names the test, and that the artifact has the log and the images. Remove the commit
- [x] 2.4 Change the repeat count to the `workflow_dispatch` input, or 1 (D426). Verify that the pull request's run passes with one run of the tests
- [x] 2.5 Make `run.sh` refuse to run on a locked Android device (D429). Verify that it reports a device whose lock screen can't be dismissed and installs nothing, and that it still passes on an unlocked device

## 3. Integration tests

- [x] 3.1 Add `packages/device_tests/**` to both `paths-ignore` lists of `integration-tests.yml`, and change the comment at its start (D428). Verify that both lists are equal. The first later pull request that changes only the device tests shows that the workflow is skipped

## 4. Documentation

- [x] 4.1 Describe the new workflow, the script checks and the trigger of the integration tests in "Tests" of `CONTRIBUTING.md`, and change "CI doesn't run it" in "Device tests". Verify that the text agrees with the workflows
