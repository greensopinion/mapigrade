## Context

See proposal.md for the motivation.

- The change is based on `faster-ci-runs`, which is based on `ci-apple-integration-tests`. Those changes give `integration-tests.yml` a `macos` job of two shards, run the test files of a call as one bundle (D360), stop a call when no test has finished for 8 minutes and run the files without a finished test again (D361), let a shard name its files or run the rest (D362), and keep the evidence of a second run (D364).
- `scripts/ios_simulator_integration_tests.sh` exists from `ci-apple-integration-tests`. It takes the simulator id in `DEVICE` and saves the simulator's unified log as evidence.
- The first run of `ci-apple-integration-tests` on the iOS simulator, with one `flutter test` call per file: creating and booting the simulator took 1.8 minutes; the first file took 516 s before its first result, and each later file 67 to 145 s. The tests after the first result took 3 to 37 s per file, and 132 s for `map_texture_test.dart`. From start to start of the next file, `style_properties_test.dart` took 4.9 minutes (0.8 on macOS). The run was cancelled during its last file, about 52 minutes after the job started.
- In that run, `polyline_layer_test.dart` reported no result for 8 minutes after its `xcodebuild` finished, was stopped, and ran a second time, which passed in about 4 minutes. The printed log has no lines in those 6.3 minutes, and no evidence was uploaded: the workflow uploaded it only on failure, and the run was cancelled.
- A free account runs at most 5 macOS jobs at the same time. After `faster-ci-runs`, a pull request that runs every workflow starts 5.
- Design numbers continue after D364.

## Goals / Non-Goals

**Goals:**
- The iOS simulator checks finish in about 20 minutes after their runners start.
- No flaky test on the simulator: the stall of `polyline_layer_test.dart` has a known cause and a fix.

**Non-Goals:**
- Integration tests on an iPhone in CI.
- Caching Xcode build products between runs, which `faster-ci-runs` leaves for a later measurement.

## Decisions

### D365. A new simulator per shard

Each shard of the `ios-simulator` job creates a simulator with `xcrun simctl create` from the newest iOS runtime that the runner image has, and a device type that the job names, boots it with `xcrun simctl bootstatus <id> -b`, and passes its id to the script in `DEVICE`. The query selects runtimes that support the device type, because a runtime for one device model has the same version as the general runtime. This is the step that D354 of `ci-apple-integration-tests` described and that the first run used.

Alternative: one of the image's existing simulators. Their names and runtimes change with image updates, and an existing simulator can have state from the image build.

### D366. Two shards on the simulator

| Shard | Files | Estimate |
|---|---|---|
| 1 | `map_texture_test.dart`, `polyline_layer_test.dart` (bundle), `engines_test.dart` | ~20 min |
| rest | the other files (bundle), with `style_properties_test.dart` | ~21 min |

Each shard pays about 3.5 minutes of setup and the first build of about 8.6 minutes; `engines_test.dart` adds a second build. We estimated each file's test time as its time in the first run minus about 1.7 minutes of build and start: about 2.3 minutes each for `map_texture_test.dart` and `polyline_layer_test.dart`, 3.2 for `style_properties_test.dart`, and 8.5 for the files of the rest shard together. As in D362, we revise the files when a shard takes more than 5 minutes longer than the other, and the check name and artifact name include the shard.

Alternative: three shards, which add a third first build of 8.6 minutes and a seventh and eighth macOS job, for about 3 minutes less per shard.

### D367. The cause of the stall from the evidence

We run the `ios-simulator` job with D364's evidence upload until the stall occurs again, and use its evidence first: the tool's verbose log shows whether the tool installed and started the app and connected to it, and the simulator's unified log shows whether the app started and what its main thread did. If the stall doesn't occur in 5 runs of the job, we run `polyline_layer_test.dart` alone with `REPEAT=20` on a local simulator. Depending on the cause:

- a defect in the plugin or the test: we fix it in this change, or in a separate pull request that this change is based on if the fix is large;
- a defect of the tool or the simulator outside this repository: we record it with its evidence in `docs/limitations.md`, report it upstream after asking, and keep the second run of D361 as the handling.

Alternative: rely on the second run, which hides a defect that could also affect apps.

## Risks / Trade-offs

- [Two macOS jobs per pull request wait for a runner] → They start when another macOS job finishes; the C++ core job takes about 2 minutes, and the consumer builds about 10.
- [The simulator runtime of the image changes] → The query of D365 takes the newest runtime; a failure after an image update shows in the step that creates the simulator.
- [The stall doesn't occur again in CI or locally] → We record the runs and their results in D367, keep the second run as the handling, and keep the evidence upload so that the next stall leaves evidence.

## Migration Plan

The change's pull request is stacked on that of `faster-ci-runs`. Rollback: remove the `ios-simulator` job.
