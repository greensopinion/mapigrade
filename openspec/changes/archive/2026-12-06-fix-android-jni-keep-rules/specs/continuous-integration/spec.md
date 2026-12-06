## ADDED Requirements

### Requirement: Integration tests on an Android build with code shrinking
For every pull request and every push to `main` that changes a file of `mapigrade`'s Android code, native code, Dart code or build files, or a file of the test harness, CI SHALL run integration tests of the test harness on an Android emulator, on a build that R8 has shrunk with the package's keep rules and without a keep rule of the test harness for the package. On that build, CI SHALL at least run a test that creates a map, hides it under an opaque route and shows it again, and that fails when `Mapigrade.isSupported` is false. A test failure, a build failure, or a build that R8 did not shrink SHALL fail the check.

#### Scenario: Keep rule that matches nothing
- **WHEN** a pull request changes the package's keep rules so that R8 removes a method that the native library calls
- **THEN** a check that runs integration tests on the shrunk build fails

#### Scenario: Map hidden and shown on the shrunk build
- **WHEN** CI runs the integration tests on the shrunk build with the package's keep rules unchanged
- **THEN** the test that creates a map, hides it and shows it again passes

#### Scenario: Build without shrinking
- **WHEN** a change to the workflow or the test harness makes the build that these tests run on a build that R8 did not shrink
- **THEN** the check fails and states that R8 did not shrink the build
