# Proposal

## Why

In 8 of the 15 integration test files, no test runs in Chrome, and the web check passes anyway. A function that runs before each test calls a native test hook, which throws on web, and Flutter's `integration_test` package doesn't count a test whose setup failed. This has been so since the web check was added on 2026-12-09, also for the releases 1.0.0 to 1.0.2.

With that call left out, 6 of the 8 files fail in Chrome. The causes that we know are in the tests, not in the packages, but some failures aren't explained yet.

## What Changes

- A run with `flutter drive` fails when a test didn't run to its end, or when a file ran no test. This applies to web and to the iPhone.
- The 8 files run in Chrome: `attribution`, `feature_query`, `globe`, `mapigrade_map`, `polyline_layer`, `style_overlay`, `style_properties` and `terrain`.
- A test that can't run in a browser is skipped there, with the reason in the test.
- If a failure is a defect of a package, it isn't hidden with a skip. We stop and decide how to fix it.

No exported API changes, and no behavior of the packages changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `continuous-integration`: a new requirement that integration tests that didn't run fail the run, and that a test skipped on web states its reason.

## Impact

- `packages/test_harness/integration_test/` and `packages/test_harness/test_driver/`.
- `CONTRIBUTING.md`, where it describes the web integration tests.
- The READMEs of `mapigrade` and `flutter_mapigrade` list no limitations; their limitations move to `docs/limitations.md`, because the README is what readers see first.
- The web job of the `Integration tests` workflow takes longer, because it runs more tests.
- `adopt-ffi-0-202612-3` needs these tests for its task 5.5. We stack this change's pull request on that of `adopt-ffi-0-202612-3` (PR 110), so the tests run with FFI 0.202612.3.
