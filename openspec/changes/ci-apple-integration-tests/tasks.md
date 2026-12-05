## 1. Shared run handling

- [x] 1.1 Move the platform-independent handling of `scripts/emulator_integration_tests.sh` into `scripts/integration_test_runs.sh` (D353), with the 25-minute limit in the loop that stops a file without a result, and the evidence directory `build/integration-test-evidence/`; verify with `bash -n` on both scripts and with a run of `notices_test.dart` on a local Android emulator, checking that this is the only test session on it
- [ ] 1.2 Update `consumer-build.yml`: the Android job's artifact path, and `scripts/integration_test_runs.sh` in both path filters; verify that the Android job passes on the pull request

## 2. Apple scripts

- [ ] 2.1 Rewrite `scripts/macos_integration_tests.sh` on the shared script, with `flutter drive` for `engines_test.dart` decided by exit status, the app's unified log as evidence, and `--dart-define=CI_RUNNER=true` when `CI_RUNNER=true` is in the environment; verify with a local run of `notices_test.dart` and `engines_test.dart`, and with a run of a file that is made to fail, checking that the evidence files exist
- [x] 2.2 Add `scripts/ios_simulator_integration_tests.sh` with `DEVICE` for the simulator id and the simulator's unified log as evidence; verify with a local run of `notices_test.dart` on a simulator

## 3. Workflow

- [ ] 3.1 Add `.github/workflows/integration-tests.yml` with the `macos` job, the trigger with `paths-ignore: ['**/*.md']`, the concurrency group, `CI_RUNNER=true`, and an artifact upload of the evidence of failed files; verify with `actionlint` if it is installed, and by pushing the branch and opening a pull request (ask first)
- [ ] 3.2 Read the first run of the job. If it fails because the platform has no Metal device that the FFI can render with, apply D357 and record the result in D357; verify that the workflow comment names the platform and the reason
- [x] 3.3 Remove the `ios-simulator` job from the workflow (Non-Goals of design.md); verify that the workflow has the `macos` job only

## 4. Test results on the runners

- [x] 4.1 Add `onCiRunner` to the integration test helpers of `packages/test_harness` (D355); verify with `flutter analyze --fatal-infos`
- [ ] 4.2 For each test that fails on a runner, find the cause from the run's evidence. Fix a defect, in a separate pull request if it is large; where the cause is the runner's speed, add a threshold for `onCiRunner` with the measured value and the reason. Record each test and its outcome in this task; verify by the failed test passing on the runner
- [ ] 4.3 Apply D356 to "state is kept when switching from a dark to a light style"; verify that the macOS run passes it or reports it as skipped with the reason, and that `docs/limitations.md` matches
- [ ] 4.4 Run the workflow three times on the final commit (rerun of all jobs); verify that every run of the job passes. We cancelled the runs of this change's final commit on its pull request; the pull request of `faster-ci-runs`, which is stacked on it, provides these runs

## 5. Documentation

- [x] 5.1 Update `CONTRIBUTING.md`, section "Tests": the new workflow, its trigger, the scripts and `CI_RUNNER`, and that only iPhone and physical Android device runs stay local; verify by reading the section against the workflow
- [ ] 5.2 Verify the change with `openspec validate ci-apple-integration-tests --strict`
