# continuous-integration Specification

## Purpose

Defines the checks that CI runs on every pull request and every push to `main`, so that a change that breaks the analyzer, a Dart unit test or a C++ core test fails a check before it is merged.

## Requirements

### Requirement: Checks on every pull request and push to main
CI SHALL run the checks of this capability for every pull request, whichever files it changes, and for every push to `main`. A failure of any check SHALL fail the pull request's status for that check. CI SHALL NOT send test results or coverage to a service outside GitHub.

#### Scenario: Pull request that changes only documentation
- **WHEN** a pull request changes only Markdown files
- **THEN** CI runs every check of this capability on it

#### Scenario: Push to main
- **WHEN** a commit is pushed to `main`
- **THEN** CI runs every check of this capability on that commit

### Requirement: Analyzer and Dart unit tests
CI SHALL run the Dart analyzer over every package of the pub workspace, and SHALL fail when the analyzer reports an error, a warning or an info. CI SHALL run the Dart unit tests of `mapigrade`, `flutter_mapigrade`, `demo` and `test_harness`, and SHALL fail when a test fails. A test that skips itself SHALL NOT fail the check.

#### Scenario: Analyzer finding
- **WHEN** a pull request adds code that the analyzer reports an info for in any workspace package
- **THEN** the analyzer check fails and its output names the file and the line

#### Scenario: Failing unit test
- **WHEN** a pull request makes a unit test of `demo` fail
- **THEN** the unit test check fails and its output names the test

#### Scenario: Notices test without FFI sources
- **WHEN** the unit tests run on a runner without the FFI release's tarballs and without a local FFI build
- **THEN** the notices test is reported as skipped and the check doesn't fail because of it

### Requirement: C++ core tests
CI SHALL build the C++ core tests against the FFI release that the package pins, and SHALL run them on macOS. The tests that use fake targets SHALL run on every run. The tests on the real FFI with headless Metal targets SHALL run on every run unless the runner has no Metal device that the FFI can render with; in that case the workflow SHALL state which tests it doesn't run and why. A test failure or a build failure SHALL fail the check.

#### Scenario: Failing core test
- **WHEN** a pull request makes a test in `core_tests` fail
- **THEN** the core test check fails and its output names the failing test case

#### Scenario: Core tests don't compile
- **WHEN** a pull request changes the core so that the core tests don't compile
- **THEN** the core test check fails

### Requirement: Coverage summary of the published package
CI SHALL run the unit tests of `flutter_mapigrade` with coverage, and SHALL write the package's line coverage, as a percentage with the numbers of hit and found lines, to the summary of the run. Coverage SHALL NOT fail the check.

#### Scenario: Coverage in the run summary
- **WHEN** the unit tests of `flutter_mapigrade` pass in CI
- **THEN** the run summary states the line coverage of `flutter_mapigrade`
