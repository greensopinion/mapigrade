## MODIFIED Requirements

### Requirement: Integration tests on macOS
CI SHALL run every integration test file of the test harness on macOS, for every pull request and every push to `main` that changes at least one file that isn't a Markdown file. CI MAY divide the test files among more than one check; every test file SHALL run in exactly one check. The tests SHALL use the FFI build that the package pins, without a local FFI build. A test failure, a build failure, or a test file in which no test finishes SHALL fail the check that runs the file, and the check's output SHALL name each failed test file. For each failed test file, and for each test file that ran a second time, the run SHALL keep the test results and the logs of the test run as an artifact of the run. A test that runs longer than a fixed duration SHALL be stopped, its test file SHALL count as failed, and the check SHALL still run the test files that hadn't finished.

A test SHALL use a timing threshold that differs from the one on a development machine only on CI runners, only for a threshold that fails there because of the runner's speed, and SHALL state that reason in the test's source. A test that skips itself on a platform SHALL state the reason, and SHALL NOT fail the check.

If the macOS runner has no Metal device that the FFI can render with, CI SHALL NOT run the checks, and the workflow SHALL state that it doesn't run the macOS integration tests and why.

#### Scenario: Behavior defect on macOS
- **WHEN** a pull request changes the plugin so that an integration test fails on macOS
- **THEN** the macOS integration test check that runs the test's file fails, its output names the test file and the test, and the run keeps that file's test results and logs

#### Scenario: Pull request that changes code and documentation
- **WHEN** a pull request changes a Markdown file and a Dart file
- **THEN** CI runs the integration tests on macOS

#### Scenario: Test file that hangs
- **WHEN** a test on macOS doesn't finish within the fixed duration
- **THEN** the run stops that test, reports its test file as failed, runs the test files that hadn't finished, and the check that ran the file fails

#### Scenario: Test file that passes on its second run
- **WHEN** no test of a test file finishes on its first run, and the file passes on its second run
- **THEN** the check passes, and the run keeps the test results and logs of the first run as an artifact

#### Scenario: Test files divided among checks
- **WHEN** CI divides the macOS test files among two checks
- **THEN** every integration test file runs in exactly one of the two checks, and a failure in either check fails that check

#### Scenario: New test file
- **WHEN** a pull request adds an integration test file and changes no workflow
- **THEN** CI runs the new file in one of the macOS checks

#### Scenario: Threshold for CI runners
- **WHEN** a frame-rate assertion fails on the macOS runner, and its cause is that the runner renders more slowly than a development machine
- **THEN** the test uses a lower threshold on CI runners only, its source states why, and on a development machine the test uses the original threshold
