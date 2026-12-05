## MODIFIED Requirements

### Requirement: Checks on every pull request and push to main
CI SHALL run the checks of this capability for every pull request, whichever files it changes, and for every push to `main`, except where a requirement of this capability states another trigger. A failure of any check SHALL fail the pull request's status for that check. CI SHALL NOT send test results or coverage to a service outside GitHub.

#### Scenario: Pull request that changes only documentation
- **WHEN** a pull request changes only Markdown files
- **THEN** CI runs every check of this capability on it except the integration tests on macOS and the iOS simulator

#### Scenario: Push to main
- **WHEN** a commit is pushed to `main`
- **THEN** CI runs every check of this capability on that commit, and runs the integration tests on macOS and the iOS simulator unless the commit changes only Markdown files

## ADDED Requirements

### Requirement: Integration tests on macOS and the iOS simulator
CI SHALL run every integration test file of the test harness on macOS and on an arm64 iOS simulator, as one check per platform, for every pull request and every push to `main` that changes at least one file that isn't a Markdown file. The tests SHALL use the FFI build that the package pins, without a local FFI build. A test failure, a build failure, or a test file in which no test finishes SHALL fail that platform's check, and the check's output SHALL name each failed test file. For each failed test file, the run SHALL keep the test results and the logs of the test run as an artifact of the run. A test file that runs longer than a fixed duration SHALL be stopped and count as failed.

A test SHALL use a timing threshold that differs from the one on a development machine only on CI runners, only for a threshold that fails there because of the runner's speed, and SHALL state that reason in the test's source. A test that skips itself on a platform SHALL state the reason, and SHALL NOT fail the check.

If a platform's runner has no Metal device that the FFI can render with, CI SHALL NOT run that platform's check, and the workflow SHALL state which platform it doesn't test and why.

#### Scenario: Behavior defect on macOS
- **WHEN** a pull request changes the plugin so that an integration test fails on macOS
- **THEN** the macOS integration test check fails, its output names the test file and the test, and the run keeps that file's test results and logs

#### Scenario: Pull request that changes code and documentation
- **WHEN** a pull request changes a Markdown file and a Dart file
- **THEN** CI runs the integration tests on macOS and on the iOS simulator

#### Scenario: Test file that hangs
- **WHEN** a test file on the iOS simulator doesn't finish within the fixed duration
- **THEN** the run stops that file, reports it as failed, runs the remaining files, and the iOS simulator check fails

#### Scenario: Threshold for CI runners
- **WHEN** a frame-rate assertion fails on the macOS runner, and its cause is that the runner renders more slowly than a development machine
- **THEN** the test uses a lower threshold on CI runners only, its source states why, and on a development machine the test uses the original threshold
