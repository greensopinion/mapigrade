## Context

- `run.sh local` builds the release APKs, runs them with `am instrument`, reads the result from the output, and stops the tests after 3 minutes. We have run it only on macOS.
- The device tests have passed on an arm64 emulator and on arm64 and 32-bit ARM devices, but have not run on x86_64.
- `consumer-build.yml` runs the integration tests on an API 35 x86_64 emulator with KVM and SwiftShader. Its steps install the NDKs and keep Gradle's dependencies in a cache, because Maven Central answers runners with HTTP 429 at times.
- GitHub offers `workflow_dispatch` only for a workflow that is on the default branch.

## Goals / Non-Goals

**Goals:**

- The check runs the same command that a developer runs.
- The check isn't flaky when it is merged.

**Non-Goals:**

- A second run of a failed test. The `device-tests` spec excludes it.
- A workflow or action shared with `consumer-build.yml`.

## Decisions

### D425: A workflow of its own for the emulator

`.github/workflows/device-tests.yml` has one job on `ubuntu-24.04` with a timeout of 90 minutes, enough for 50 runs. It copies the emulator, NDK and Gradle cache steps of `consumer-build.yml`, with its own cache key, and runs `./run.sh local -d emulator-5554`. Like `tests.yml`, it cancels the earlier run of the same pull request.

- Triggers: pull requests and pushes to `main` that change `packages/device_tests/**`, the workflow, or the paths of `packages/mapigrade` that trigger `consumer-build.yml`, apart from `darwin/**` and `.pubignore`; and `workflow_dispatch`.
- When the job fails, it uploads `packages/device_tests/build/device-tests/local/`, which has the log and the images.
- Alternative: a job in `consumer-build.yml`. A change only to the device tests would then run the consumer builds and three shards of integration tests.

### D426: 50 passes before the check is merged

The job passes `--repeat` to `run.sh`, with the count of the `workflow_dispatch` input `repeat`, or 1. The workflow isn't on `main` yet, so the pull request's first version sets the count to 50. After 50 passes in one job, the count becomes 1. Find the cause of any failure, and start the 50 runs again after the fix.

After the merge, a developer can start the workflow with another count, for example after a change to a test.

### D427: Checks of the scripts in the `Tests` workflow

The job "Analyzer and Dart unit tests" gets two steps, before the installation of Flutter so that a failure shows early:

- `shellcheck --severity=warning packages/device_tests/run.sh`. The runner image has `shellcheck`. The lower severities report two lines of `run.sh` that are correct.
- `python3 -m unittest session_results_test` in `packages/device_tests`. The tests give constructed sessions to `session_results.py` and check each device's result and the exit status. No cloud run has failed yet, so these tests are the only check of how a failure is reported. They use only Python's standard library.

### D428: Integration tests don't run for the device tests

`integration-tests.yml` adds `packages/device_tests/**` to both `paths-ignore` lists. GitHub skips the workflow only when every changed file matches, so a pull request that also changes the root `pubspec.yaml` still runs it.

### D429: No run on a locked Android device

`run.sh` wakes the device and dismisses its lock screen, and fails with a message if the lock screen still shows after 10 seconds. While the lock screen shows, the application has no surface, and Flutter's OpenGL ES renderer crashes when a test reads the map. The crash looks like a defect of the device. This applies to the emulator in CI too.

## Risks / Trade-offs

- [The device tests fail on x86_64 or with SwiftShader because of a defect] → Find the cause. Propose a separate change for a defect in Mapigrade, and don't merge the check before it is fixed.
- [The runner draws so slowly that a run exceeds 3 minutes] → Measure the duration in the 50 runs. Every check has 20 s, and an arm64 emulator takes about 8 s for the whole suite.
- [The lock screen hides the application] → `run.sh` dismisses it before each run. If it still shows, the run fails with a message (D429).
- [The copied steps differ from those of `consumer-build.yml` after a change to one] → Accepted: an action for two workflows isn't worth its complexity yet.
