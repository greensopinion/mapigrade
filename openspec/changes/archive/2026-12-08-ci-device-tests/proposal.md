## Why

CI analyzes the Dart code of `packages/device_tests`, but doesn't build the package, run its tests or check its scripts, so a change can break them unnoticed until the next manual run. No CI job runs the code of an Android release build either: the integration tests on the emulator run on a debug build.

## What Changes

- A new workflow runs the device tests on an Android x86_64 emulator, for pull requests and pushes to `main` that change `mapigrade`'s Android code, native code, Dart code or build files, or the device tests. It uses `run.sh local`, and therefore the release build that R8 shrinks.
- The `Tests` workflow runs `shellcheck` on `run.sh`, and new unit tests of `session_results.py`.
- `run.sh` reports that an Android device is locked, rather than running the tests, which crash there.
- The integration tests on macOS and the iOS simulator no longer run for a change only to the device tests, which they don't use.

Out of scope: cloud runs in CI, the device tests on the iOS simulator in CI, checks of the Terraform configuration, and changes to the device tests themselves, except those needed to run them on the runner.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `device-tests`: a local run on a locked Android device reports that it is locked.
- `continuous-integration`: CI runs the device tests on an Android emulator and checks their scripts; the integration tests on macOS and the iOS simulator don't run for a change only to Markdown files and the device tests.

## Impact

- New: `.github/workflows/device-tests.yml`, `packages/device_tests/session_results_test.py`.
- Changed: `.github/workflows/tests.yml`, `.github/workflows/integration-tests.yml`, `CONTRIBUTING.md`, `packages/device_tests/run.sh`.
- The pull request depends on pull request #72, which adds the device tests.
- A pull request that changes `mapigrade` gets one more check, on a Linux runner. The published packages don't change.
