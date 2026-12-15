## ADDED Requirements

### Requirement: Integration tests that didn't run
The integration tests that run with `flutter drive` SHALL fail when a test didn't run to its end, and when a test file ran no test. A test that can't run in a browser SHALL be skipped there, with a reason stated in the test.

#### Scenario: Setup that fails
- **WHEN** a function that runs before each test of a file throws in Chrome
- **THEN** the web check fails for that file, and the output states how many tests ended and how many ran

#### Scenario: Setup of a file that fails
- **WHEN** a function that runs once before the tests of a file throws in Chrome, so that no test runs
- **THEN** the web check fails for that file

#### Scenario: Test that needs native test hooks
- **WHEN** a test that uses the native test hooks runs in Chrome
- **THEN** the test is skipped with that reason, and the file's other tests run
