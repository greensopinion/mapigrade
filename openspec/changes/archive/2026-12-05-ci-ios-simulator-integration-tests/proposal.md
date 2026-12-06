## Why

We removed the iOS simulator job from the change `ci-apple-integration-tests` after its first run took more than 37 minutes, mostly in a build and start of the app for each test file. The change `faster-ci-runs` runs the test files of a call in one build and divides long jobs into shards. With those, the iOS simulator tests can run in CI in about 20 minutes, so that a developer doesn't have to run them locally.

In that first run, `polyline_layer_test.dart` reported no result for 8 minutes on the simulator and ran a second time. That is a flaky test, and we find its cause in this change.

## What Changes

- `integration-tests.yml` gets an `ios-simulator` job again, as two shards on `macos-26`, each with a new simulator from the newest iOS runtime of the runner image, on the same trigger as the macOS job.
- The job runs `scripts/ios_simulator_integration_tests.sh` with the bundles, limits, second runs and evidence of `faster-ci-runs`.
- We find and fix the cause of the `polyline_layer_test.dart` stall on the simulator.
- `CONTRIBUTING.md` states that CI runs the iOS simulator tests.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `continuous-integration`: the requirement "Integration tests on macOS" becomes "Integration tests on macOS and the iOS simulator", and covers an arm64 iOS simulator as well; the requirement "Checks on every pull request and push to main" names the iOS simulator tests among the checks with a Markdown exception.

## Impact

- `.github/workflows/integration-tests.yml`, `CONTRIBUTING.md`.
- `polyline_layer_test.dart`, or the plugin code that causes the stall.
- The change is based on `faster-ci-runs`, and its pull request is stacked on that change's pull request. It is archived after `faster-ci-runs`.
- A pull request that runs every workflow starts 7 macOS jobs. With the limit of 5 macOS jobs at the same time, 2 of them wait until another macOS job finishes.
