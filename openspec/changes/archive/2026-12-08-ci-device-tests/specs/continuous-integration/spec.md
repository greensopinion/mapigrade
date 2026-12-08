## ADDED Requirements

### Requirement: Device tests on an Android emulator
For every pull request and every push to `main` that changes a file of `mapigrade`'s Android code, native code, Dart code or build files, or a file of the device tests' package, CI SHALL run the device tests once on an Android x86_64 emulator, on a release build that R8 has shrunk, with the command that a developer uses for a local run. A test failure, a build failure, a crash or a timeout SHALL fail the check, and CI SHALL NOT run a failed test again. When the check fails after the tests started, the run SHALL keep the evidence that the command saved as an artifact of the run. A developer SHALL be able to start the check with a number of successive runs.

#### Scenario: Defect in a release build
- **WHEN** a pull request changes `mapigrade` so that a map stays blank in a release build on the emulator
- **THEN** the check fails, its output names the device tests that failed, and the run keeps their images and the device log

#### Scenario: Device tests that don't build
- **WHEN** a pull request changes the device tests' Android project so that it doesn't build
- **THEN** the check fails

#### Scenario: Pull request that changes neither
- **WHEN** a pull request changes only files of the demo app
- **THEN** CI doesn't run the device tests

#### Scenario: Several runs
- **WHEN** a developer starts the check with 50 successive runs, and the 20th fails
- **THEN** the check stops after the 20th run and fails

### Requirement: Checks of the device tests' scripts
CI SHALL check the device tests' shell script for errors, and SHALL run unit tests that check the result and the exit status that the cloud command reports for each kind of cloud result. A finding or a failed test SHALL fail the check.

#### Scenario: Cloud failure reported as a pass
- **WHEN** a pull request changes the device tests' scripts so that a device on which the tests failed is reported as passed
- **THEN** the check fails

#### Scenario: Undefined variable
- **WHEN** a pull request adds a use of a variable that the shell script never sets
- **THEN** the check fails and its output names the line

## MODIFIED Requirements

### Requirement: Checks on every pull request and push to main
CI SHALL run the checks of this capability for every pull request, whichever files it changes, and for every push to `main`, except where a requirement of this capability states another trigger. A failure of any check SHALL fail the pull request's status for that check. CI SHALL NOT send test results or coverage to a service outside GitHub.

#### Scenario: Pull request that changes only documentation
- **WHEN** a pull request changes only Markdown files
- **THEN** CI runs every check of this capability on it except those whose requirement states another trigger

#### Scenario: Push to main
- **WHEN** a commit is pushed to `main`
- **THEN** CI runs every check of this capability on that commit, except those whose requirement states another trigger that the commit doesn't match

### Requirement: Integration tests on macOS and the iOS simulator
CI SHALL run every integration test file of the test harness on macOS and on an arm64 iOS simulator, for every pull request and every push to `main` that changes at least one file that is neither a Markdown file nor a file of the device tests' package. CI MAY divide a platform's test files among more than one check; every test file SHALL run in exactly one check of each platform. The tests SHALL use the FFI build that the package pins, without a local FFI build. A test failure, a build failure, or a test file in which no test finishes SHALL fail the check that runs the file, and the check's output SHALL name each failed test file. For each failed test file, and for each test file that ran a second time, the run SHALL keep the test results and the logs of the test run as an artifact of the run. A test that runs longer than a fixed duration SHALL be stopped, its test file SHALL count as failed, and the check SHALL still run the test files that hadn't finished.

A test SHALL use a timing threshold that differs from the one on a development machine only on CI runners, only for a threshold that fails there because of the runner's speed, and SHALL state that reason in the test's source. A test that skips itself on a platform SHALL state the reason, and SHALL NOT fail the check.

If a platform's runner has no Metal device that the FFI can render with, CI SHALL NOT run that platform's checks, and the workflow SHALL state which platform it doesn't test and why.

#### Scenario: Behavior defect on macOS
- **WHEN** a pull request changes the plugin so that an integration test fails on macOS
- **THEN** the macOS integration test check that runs the test's file fails, its output names the test file and the test, and the run keeps that file's test results and logs

#### Scenario: Behavior defect on the iOS simulator
- **WHEN** a pull request changes the plugin so that an integration test fails on the iOS simulator
- **THEN** the iOS simulator check that runs the test's file fails, its output names the test file and the test, and the run keeps that file's test results and logs

#### Scenario: Pull request that changes code and documentation
- **WHEN** a pull request changes a Markdown file and a Dart file
- **THEN** CI runs the integration tests on macOS and on the iOS simulator

#### Scenario: Test file that hangs
- **WHEN** a test on the iOS simulator doesn't finish within the fixed duration
- **THEN** the run stops that test, reports its test file as failed, runs the test files that hadn't finished, and the check that ran the file fails

#### Scenario: Test file that passes on its second run
- **WHEN** no test of a test file finishes on its first run, and the file passes on its second run
- **THEN** the check passes, and the run keeps the test results and logs of the first run as an artifact

#### Scenario: Test files divided among checks
- **WHEN** CI divides a platform's test files among two checks
- **THEN** every integration test file runs in exactly one of the two checks, and a failure in either check fails that check

#### Scenario: New test file
- **WHEN** a pull request adds an integration test file and changes no workflow
- **THEN** CI runs the new file in one of the macOS checks and in one of the iOS simulator checks

#### Scenario: Threshold for CI runners
- **WHEN** a frame-rate assertion fails on the macOS runner, and its cause is that the runner renders more slowly than a development machine
- **THEN** the test uses a lower threshold on CI runners only, its source states why, and on a development machine the test uses the original threshold

#### Scenario: Pull request that changes only the device tests
- **WHEN** a pull request changes only files of the device tests' package
- **THEN** CI doesn't run the integration tests on macOS and the iOS simulator
