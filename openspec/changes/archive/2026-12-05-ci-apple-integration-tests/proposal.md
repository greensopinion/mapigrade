## Why

CI runs the integration tests only on an Android x86_64 emulator. The macOS and iOS simulator integration tests (alignment, lifecycle, sleep and wake, overlays, queries) run only when someone runs them locally, because the `ci-unit-and-core-tests` change made them a non-goal. The release builds of `consumer-build.yml` catch build failures such as beta.4's, but not behavior defects on macOS or iOS. We want CI to run these tests, so that for many changes we run only the integration tests related to the change locally, or none, and the CPU and GPU of the development machine stay free for other work.

## What Changes

- A new workflow runs the test harness's integration tests on macOS, in one job, on every pull request except those that change only Markdown files, and on every push to `main` except those that change only Markdown files.
- The macOS integration test script stops a test file that runs too long, runs a file again when no test in it finished, and saves evidence for a failed file, as the Android emulator script does.
- An iOS simulator integration test script runs each test file on a simulator with the same handling, for local runs. CI doesn't run it yet: the first run took more than 37 minutes, and the changes `faster-ci-runs` and `ci-ios-simulator-integration-tests` add the simulator job after the test files run in one build.
- When a timing threshold of an integration test fails on a runner, we find its cause. Where the cause is the runner's speed, the test uses a threshold for CI runners; any other cause is a defect that we fix.
- If a runner has no Metal device that the FFI can render with, we remove that platform's job and record the reason, as design D260 of `ci-unit-and-core-tests` did for the core tests.
- `CONTRIBUTING.md` states which integration tests CI runs and which run only locally.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `continuous-integration`: a new requirement for the macOS integration tests, with a trigger that excludes pull requests and pushes that change only Markdown files; the requirement "Checks on every pull request and push to main" states that exception.

## Impact

- New workflow file in `.github/workflows/`. `tests.yml` doesn't change. In `consumer-build.yml`, only the Android job's evidence path and the path filter change, for the shared script.
- `scripts/macos_integration_tests.sh`, `scripts/emulator_integration_tests.sh` (shared run handling), and a new iOS simulator script.
- Integration tests in `packages/test_harness/integration_test/` whose timing thresholds fail on a runner, and possibly native or Dart code where such a failure is a defect.
- The test "state is kept when switching from a dark to a light style" in `feature_query_test.dart`, which `docs/limitations.md` documents as failing on macOS.
- `CONTRIBUTING.md`, section "Tests"; `docs/limitations.md` where a test is skipped on a platform.
- GitHub Actions: one more macOS job per pull request push. The repository is public, so it doesn't bill, but a free account runs at most 5 macOS jobs at the same time, and a pull request then uses 3.
