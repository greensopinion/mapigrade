## ADDED Requirements

### Requirement: Web checks
CI SHALL run, on every pull request and push to `main`, the Dart unit tests of `mapigrade` and `flutter_mapigrade` in Chrome, and the integration tests of the test harness's web build in Chrome, with the browser modules of the pinned build. A failure SHALL fail the check. The check SHALL NOT measure frame rates.

#### Scenario: Change that breaks the map on web
- **WHEN** a pull request changes the web map controller so that a map no longer loads its style
- **THEN** the web check fails

#### Scenario: Browser modules of the pin
- **WHEN** the web check runs
- **THEN** it fetches the browser modules of the pinned build with `scripts/fetch_web_ffi.sh` before it builds
