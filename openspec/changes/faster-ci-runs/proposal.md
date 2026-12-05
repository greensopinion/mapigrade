## Why

On pull request #37, the first run of the integration tests on macOS and on the iOS simulator took about an hour until the last check finished: the iOS simulator job ran longer than 37 minutes, the consumer build 28 minutes, the Android x86_64 emulator job 24 minutes and the macOS job 18 minutes. Most of the integration test time is spent before the tests start: each test file runs in its own `flutter test` call, which builds and starts the app again. On macOS that costs about 40 seconds per file and 10.6 of the job's 18 minutes; on the iOS simulator it costs 67 to 145 seconds per file. The consumer build builds Android, iOS, macOS and web one after another on one macOS runner. We removed the iOS simulator job from pull request #37; the change `ci-ios-simulator-integration-tests` adds it again on top of this change.

We want the time from a push until the last check finishes to be as short as we can make it. A job that waits for one of the 5 macOS runners that a free account has starts as soon as another macOS job finishes, so we prefer more, shorter jobs.

## What Changes

- The integration test scripts run the test files of a call as one bundle: a generated entry file runs each test file's tests in a group named after the file, so the app builds and starts once per bundle. `engines_test.dart` keeps its own call. When a bundle stops before every file has a finished test, the files without a finished test run again, each in its own call.
- A run stops a call when no test has finished for 8 minutes, not only before the first result.
- The integration tests on macOS and on the Android x86_64 emulator each run as two shards, which are jobs that run different test files.
- The consumer build becomes four jobs: the Android build on `ubuntu-24.04`, the iOS build and the macOS build each on `macos-26`, and the web builds with the Chrome tests and the notices check on `ubuntu-24.04`.
- A run keeps the evidence of a test file that ran a second time, also when the second run passed.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `continuous-integration`: the requirement "Integration tests on macOS", which the change `ci-apple-integration-tests` adds, allows more than one check, applies the fixed duration to a test instead of a test file, and keeps the evidence of a test file that ran a second time.

## Impact

- `.github/workflows/integration-tests.yml`, `.github/workflows/consumer-build.yml`.
- `scripts/integration_test_runs.sh` and the three platform scripts; a generated entry file under `packages/test_harness/integration_test/`, ignored by git.
- `CONTRIBUTING.md`, where it describes the workflows and how to run the integration tests.
- The change is based on the branch of pull request #37, and its pull request is stacked on #37. It is archived after `ci-apple-integration-tests`.
- A pull request that runs every workflow starts 5 macOS jobs instead of 3.
- The test files of a bundle share one process. A test file that leaves state behind can make a test of a later file in its bundle fail.
