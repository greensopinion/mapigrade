## 1. Workflow

- [x] 1.1 Add the `ios-simulator` job to `integration-tests.yml` as a matrix of two shards by index (D366), with the simulator creation of D365, `CI_RUNNER=true`, a check name and artifact name per shard, and the evidence upload of D364; change the stall limit as D368 describes; verify with shellcheck, and that the workflow parses as YAML (actionlint isn't installed)
- [ ] 1.2 Push the branch and open a pull request with base `faster-ci-runs` (ask first); verify that both shards pass, and record each shard's time in D366's table next to the estimate

## 2. The stall of `polyline_layer_test.dart`

- [ ] 2.1 Rerun the `ios-simulator` job until the stall occurs or 5 runs have passed, then, if needed, run `polyline_layer_test.dart` alone with `REPEAT=20` on a local simulator (D367); record the runs and the evidence in D367
- [ ] 2.2 Fix the cause, or record a defect outside this repository as D367 describes (ask before an upstream report); verify with 5 passing runs of the shard that contains `polyline_layer_test.dart` without a second run

## 3. Thresholds and documentation

- [ ] 3.1 For each test that fails on the simulator runner, find the cause from the run's evidence; fix a defect, or, where the cause is the runner's speed, add a threshold for `onCiRunner` with the measured value and the reason (D355 of `ci-apple-integration-tests`); verify by the failed test passing on the runner
- [x] 3.2 Update `CONTRIBUTING.md`: CI runs the iOS simulator tests in two shards, and only iPhone and Android device runs stay local; verify by reading the section against the workflow
- [ ] 3.3 Verify the change with `openspec validate ci-ios-simulator-integration-tests --strict`
