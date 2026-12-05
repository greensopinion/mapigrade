## Context

See proposal.md for the motivation.

- The change is based on `faster-ci-runs`, which is based on `ci-apple-integration-tests`. Those changes give `integration-tests.yml` a `macos` job of two shards, run the test files of a call as one bundle (D360), stop a call when no test has finished for 8 minutes and run the files without a finished test again (D361), let a shard name its files or run the rest (D362), and keep the evidence of a second run (D364).
- `scripts/ios_simulator_integration_tests.sh` exists from `ci-apple-integration-tests`. It takes the simulator id in `DEVICE` and saves the simulator's unified log as evidence.
- The first run of `ci-apple-integration-tests` on the iOS simulator, with one `flutter test` call per file: creating and booting the simulator took 1.8 minutes; the first file took 516 s before its first result, and each later file 67 to 145 s. The tests after the first result took 3 to 37 s per file, and 132 s for `map_texture_test.dart`. From start to start of the next file, `style_properties_test.dart` took 4.9 minutes (0.8 on macOS). The run was cancelled during its last file, about 52 minutes after the job started.
- In that run, `polyline_layer_test.dart` reported no result for 8 minutes after its `xcodebuild` finished, was stopped, and ran a second time, which passed in about 4 minutes. The printed log has no lines in those 6.3 minutes, and no evidence was uploaded: the workflow uploaded it only on failure, and the run was cancelled.
- A free account runs at most 5 macOS jobs at the same time. After `faster-ci-runs`, a pull request that runs every workflow starts 5.
- D361 stops a call when no test has finished for 8 minutes, counted from the start of the call, which includes the build.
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

The `ios-simulator` job has two shards by index, as the macOS job has (`SHARD=<k>/2`, D362 of `faster-ci-runs` as revised by pull request #42): each shard runs every second test file of the sorted list. With the files of the first run, shard 1 runs `map_texture_test.dart`, shard 2 runs `polyline_layer_test.dart` and `engines_test.dart`, and each runs about half of the other files. Each shard pays about 3.5 minutes of setup and the first build of about 8.6 minutes, and the tests of the first run took about 8 minutes per shard, so we estimate about 20 minutes per shard. A test file that makes its shard much longer than the other gets shorter, as `map_texture_test.dart` did in pull request #42.

Alternative: three shards, which add a third first build of 8.6 minutes and more macOS jobs, for about 3 minutes less per shard.

### D367. The cause of the stall from the evidence

We run the `ios-simulator` job with D364's evidence upload until the stall occurs again, and use its evidence first: the tool's verbose log shows whether the tool installed and started the app and connected to it, and the simulator's unified log shows whether the app started and what its main thread did. If the stall doesn't occur in 5 runs of the job, we run `polyline_layer_test.dart` alone with `REPEAT=20` on a local simulator. Depending on the cause:

- a defect in the plugin or the test: we fix it in this change, or in a separate pull request that this change is based on if the fix is large;
- a defect of the tool or the simulator outside this repository: we record it with its evidence in `docs/limitations.md`, report it upstream after asking, and keep the second run of D361 as the handling.

Alternative: rely on the second run, which hides a defect that could also affect apps.

### D368. The stall limit counts from the end of the build

D361 stopped a call when no test had finished for 8 minutes since the call started, which includes the build. The first build on the simulator takes about 8.6 minutes. The 8 minutes now count from the later of the end of the build and the last finished test: the script restarts the count at the line in which flutter reports the build as done ("Xcode build done." for iOS, "✓ Built <path>" for Android and macOS). A stall after the build, such as that of `polyline_layer_test.dart`, is still stopped after 8 minutes, and the 45-minute limit of a call still limits the build.

We first built the test harness in a workflow step before the tests, with `flutter build ios --simulator --debug`. On the first run of pull request #41 that step failed in both shards: it builds for arm64 and x86_64, and the FFI has no x86_64 simulator slice, so the link failed with undefined `mln_` symbols. `flutter test` on a simulator builds only the simulator's architecture.

Alternatives: the build step with `xcodebuild … ARCHS=arm64`, as `consumer_build.sh` builds the simulator app, whose products `flutter test` may not reuse; a longer limit before the first result, which also delays the stop of a call that stalls after its build.

## Risks / Trade-offs

- [Two macOS jobs per pull request wait for a runner] → They start when another macOS job finishes; the C++ core job takes about 2 minutes, and the consumer builds about 10.
- [The simulator runtime of the image changes] → The query of D365 takes the newest runtime; a failure after an image update shows in the step that creates the simulator.
- [The build-done lines change in a Flutter release] → The count then starts at the call's start again, as before D368; the first build on the simulator may then reach the limit, which shows as a stopped first call.
- [The stall doesn't occur again in CI or locally] → We record the runs and their results in D367, keep the second run as the handling, and keep the evidence upload so that the next stall leaves evidence.

## Migration Plan

The change's pull request is stacked on that of `faster-ci-runs`. Rollback: remove the `ios-simulator` job.
