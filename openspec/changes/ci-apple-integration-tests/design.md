## Context

See proposal.md for the motivation.

- `tests.yml` runs on every pull request, without a path filter. Its `native` job showed that the `macos-26` runner has a Metal device that the FFI renders with (D260 of `ci-unit-and-core-tests`). That run also found a race in the core that local runs didn't show.
- `consumer-build.yml` builds the iOS and macOS consumer applications without a local FFI build: `darwin/mapigrade/Package.swift` downloads the xcframework zip that `maplibre_ffi.lock` names. The zip has a universal macOS slice and an arm64 simulator slice.
- The Android x86_64 job of `consumer-build.yml` runs the 13 integration test files with `scripts/emulator_integration_tests.sh` in about 21 minutes, about 18 of them in the tests. That script has a timeout per file, stops a file without a test result after 8 minutes, runs a file once more when no test finished, retries Gradle's HTTP 429 failures, and saves evidence for a failed file.
- `scripts/macos_integration_tests.sh` runs each file in its own `flutter` call, and `engines_test.dart` with `flutter drive`. It has no timeout, no second run and no evidence. On the iOS simulator, `CONTRIBUTING.md` runs `flutter test integration_test` in one call.
- The tests load styles and tiles from `tiles.openfreemap.org`, `demotiles.maplibre.org` and `tiles.mapterhorn.com`, as on Android.
- The sleep and wake tests sleep a map by covering its route or with `setAsleepForTesting`; none depends on the OS's window occlusion.
- About 120 assertions in the integration tests involve frame counts, durations or rates. Their thresholds were chosen on an Apple M2 Max. On Android, tests detect the emulator (`_isAndroidEmulator`) and use other thresholds there.
- `docs/limitations.md` states that "state is kept when switching from a dark to a light style" (`feature_query_test.dart`) fails on macOS since FFI `b8074e8`, because of an upstream defect. The test isn't skipped. We haven't run it with the 0.202612.2 pin.
- The ruleset on `main` has no required status checks, so a workflow that a path filter skips leaves no check pending.
- The repository is public: standard runners don't bill, and a free account runs at most 5 macOS jobs at the same time.

Design numbers continue after D351.

## Goals / Non-Goals

**Goals:**
- A macOS check and an iOS simulator check that a developer can rely on in place of a local run of the whole suite.
- A failed file's evidence in the run's artifacts, so that a failure on the runner can be analyzed without a local run.

**Non-Goals:**
- Integration tests on an iPhone, a physical Android device or an arm64 Android emulator; these stay local.
- Benchmarks, memory measurements and the color check of the test harness.
- Moving the Android emulator job out of `consumer-build.yml`, or changing its path filter beyond adding the shared script of D353.
- Sharding test files across jobs.
- A test-result service or a flake history.

## Decisions

### D352. A new workflow with one job per platform

`.github/workflows/integration-tests.yml` has a `macos` job and an `ios-simulator` job on `macos-26`, triggered by `pull_request` and by `push` to `main`, both with `paths-ignore: ['**/*.md']`. GitHub skips the workflow only when every changed file matches. A `concurrency` group per workflow and ref, with `cancel-in-progress` for pull requests, cancels the run of a superseded push, as in `tests.yml`. Each job has `timeout-minutes: 90`, like the consumer build's jobs.

The jobs run independently, so the first run on this change's pull request shows for each platform whether it works.

Alternatives: adding the jobs to `tests.yml`, which the spec requires to run on every pull request without exception, and whose checks finish in minutes; adding them to `consumer-build.yml`, whose path filter skips changes to `docs/`, `.github/` other than its own file, and other files that can change behavior in a test run. A matrix over the two platforms: the platforms differ in their setup steps (simulator creation) and in the script they run, so two jobs are simpler to read.

### D353. Shared run handling in one script, with a platform per script

We move the handling that doesn't depend on the platform from `scripts/emulator_integration_tests.sh` into `scripts/integration_test_runs.sh`, which the platform scripts source: running one file with JSON results and a verbose log, stopping a file without a test result after 8 minutes, stopping a file after 25 minutes, the second run of a file in which no test finished, the HTTP 429 retry, and the summary line. Each platform script provides the device preparation, the command for a file, and the evidence of a failed file:

| Script | Device | Evidence of a failed file |
|---|---|---|
| `emulator_integration_tests.sh` | `adb`, as today | logcat, lock screen and power state |
| `macos_integration_tests.sh` | `-d macos` | the app's unified log since the file started (`log show`) |
| `ios_simulator_integration_tests.sh` | a simulator id (`DEVICE`) | the simulator's unified log since the file started (`xcrun simctl spawn <id> log show`) |

Every script also saves the JSON results and the verbose log. The evidence directory becomes `build/integration-test-evidence/`. In `consumer-build.yml`, the Android job's artifact step uses the new path, and both path filters list `scripts/integration_test_runs.sh`, so that a change to the shared script runs the Android tests.

The 25-minute limit moves into the loop that already stops a file without a result, because macOS has no `timeout` command and the current script then runs without a limit.

`engines_test.dart` runs with `flutter drive` on macOS, which has no `--file-reporter`. For that file the script decides from the exit status alone and doesn't run it a second time.

Alternatives: porting the handling into the macOS script as a copy, which leaves two copies to keep in step, and three with the simulator; one script with a platform argument, which mixes `adb` and `simctl` code in one file.

### D354. A new simulator per run

The `ios-simulator` job creates a simulator with `xcrun simctl create` from the newest iOS runtime that the runner image has, and a device type that the job names, boots it with `xcrun simctl bootstatus <id> -b`, and passes its id to the script. The script runs one file per `flutter test` call, as on the other platforms, so that the timeout and the second run apply per file.

Alternative: one of the image's existing simulators. Their names and runtimes change with image updates, and an existing simulator can have state from the image build.

### D355. Thresholds for CI runners from a dart-define

The workflow passes `--dart-define=CI_RUNNER=true` to every `flutter test` and `flutter drive` call. The test harness has a constant `onCiRunner = bool.fromEnvironment('CI_RUNNER')` in its integration test helpers. When a timing threshold fails on a runner, we find the cause first. Only if the cause is the runner's speed does the test use a threshold for `onCiRunner`, with a comment that states the measured value on the runner and the reason. Any other cause is a defect, which we fix in this change or, if it is large, in a separate pull request that this change's branch is based on, as `ci-unit-and-core-tests` did.

A local run without the define uses the original thresholds, so a development machine keeps the strict checks.

Alternatives: detecting a VM at run time (`sysctl kern.hv_vmm_present`), which also relaxes the thresholds for a developer who runs the tests in a local VM, where the original thresholds may hold; skipping timing assertions in CI, which leaves those behaviors to local runs; lower thresholds everywhere, which weakens the local checks.

### D356. The documented macOS failure is settled by the first run

If "state is kept when switching from a dark to a light style" passes on macOS with the 0.202612.2 pin, we remove its entry from `docs/limitations.md`. If it fails, we check that the cause is still the upstream defect that the entry names. If it is, the test skips itself on macOS with a reason that names that defect, and the entry states that the test is skipped. If the cause is another one, it is a defect that we fix.

### D357. A runner that can't render removes its job

If a job fails because the platform has no Metal device that the FFI can render with, we remove that job, add a comment to the workflow that names the platform and the reason, and record the result in this decision. As in D260, we don't detect Metal at run time, because the result depends on the runner image, not on the change being tested.

## Risks / Trade-offs

- [The simulator on the runner has no usable Metal device] → D357; the macOS job runs independently.
- [Many timing thresholds fail on the runner, and their causes take long to find] → D355 requires a cause for each; a defect that needs a large fix goes into its own pull request, and this change waits for it.
- [Tests that pass on a development machine fail intermittently on the runner] → Treated as defects, not retried. The second run of a file covers only a file in which no test finished, which means the tool didn't connect to the app.
- [The tile and style hosts are unavailable or slow] → The check fails, as the Android job does today; we rerun the job.
- [Four macOS jobs per pull request push reach the limit of 5 concurrent macOS jobs] → Jobs queue, and results arrive later; the concurrency group cancels the runs of superseded pushes.
- [The runner image's Xcode or simulator runtime changes] → The job uses the image's default Xcode, as the consumer build does; a failure after an image update shows in the job's setup steps.
- [The macOS window is smaller than a test's layout needs] → The first run shows it; the tests lay out widgets at least 400 logical pixels wide.

## Migration Plan

The workflow takes effect when this change's pull request is merged. Developers keep running the integration tests on an iPhone and a physical Android device locally; `CONTRIBUTING.md` states this. Rollback: delete the workflow file.
