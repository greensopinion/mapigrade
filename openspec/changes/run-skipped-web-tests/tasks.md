# Tasks

Run the Chrome tests with `scripts/web_integration_tests.sh <file>` in `packages/test_harness`. They need no display, so they can run next to tests on devices.

## 1. Fail when tests didn't run

- [x] 1.1 Add the helper of D532 and use it in every `integration_test/*_test.dart`; verify the comparison of the counts with a unit test in `packages/test_harness/test/`
- [x] 1.2 Let `test_driver/integration_test.dart` fail when the counts are missing (D532); verify with a file that doesn't use the helper
- [x] 1.3 Verify that the web script fails for the 8 files of the proposal before section 2 changes them, and that it fails for a `setUp` and a `setUpAll` that throw

## 2. Shared setup

- [x] 2.1 Record no map events on web (D533); verify that `globe_test` passes in Chrome with 7 tests
- [x] 2.2 Replace the uses of `Platform` in the 8 files with the getters of `web_skips.dart`; verify that `polyline_layer_test` runs its tests in Chrome

## 3. Test files

For each file, apply D534 and D535 to each failing test. Verify that the file passes in Chrome and on macOS, and list the skipped tests with their reasons in the pull request.

- [x] 3.1 `mapigrade_map_test`; explain the result of the test of the opaque page
- [x] 3.2 `attribution_test` and `style_properties_test`
- [x] 3.3 `style_overlay_test`
- [x] 3.4 `feature_query_test`
- [x] 3.5 `terrain_test`
- [x] 3.6 `polyline_layer_test`
- [x] 3.7 For each scenario in `openspec/specs/` that names Chrome, find the test that runs there; add a missing test, or list the scenario for the user when the test harness can't check it

## 4. Finish

- [x] 4.1 Describe in `CONTRIBUTING.md` how a run fails when tests didn't run, and when to skip a test on web
- [x] 4.2 Run `flutter analyze` and the unit tests; run the integration tests on macOS, and one file on the iPhone 13 with `flutter drive`; verify that all pass
  - The iPhone 13 was unavailable. We chose to rely on CI's iOS simulator job instead, together with the Chrome runs, which use the same test driver.
- [ ] 4.3 Ask the user before pushing and opening a pull request; verify that every CI workflow passes, that the web job passes with `REPEAT` set to 3, and compare its duration with that of the other jobs
