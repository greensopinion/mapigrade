## 1. Local baseline

- [x] 1.1 On `main`, run `flutter analyze --fatal-infos` at the repository root and `flutter test` in `packages/flutter_mapigrade`, `packages/demo` and `packages/test_harness`; verify that each passes, and fix or report to the user any failure that exists before this change
- [x] 1.2 Run `flutter test --coverage` in `packages/flutter_mapigrade` and the line coverage command of D258 on the resulting `lcov.info`; verify that it prints a percentage with the hit and found line counts

## 2. Workflow

- [x] 2.1 Add `.github/workflows/tests.yml` with the `dart` job of D256 to D258; verify with `actionlint` (or by reading it against D256 to D258 if `actionlint` isn't installed) that the triggers have no path filter, the concurrency group cancels superseded pull request runs, and the package list is one step
- [x] 2.2 Add the `native` job of D259; verify by running its commands locally in a checkout without `third_party/maplibre-native-ffi/` (move a local build aside and put it back) that ctest runs `core_tests`, `map_texture_tests` and `ffi_headless_test` and all pass

## 3. Documentation

- [x] 3.1 Update the "Tests" section of `CONTRIBUTING.md`: name the checks that CI runs on every pull request and on `main`, and the tests that run only locally (integration tests on macOS, the iOS simulator and devices); verify by reading the section against the spec

## 4. Pull request and first run

- [x] 4.1 Ask the user for approval, then push a branch and open the pull request of this change; verify that both jobs of `tests.yml` run on it
- [x] 4.2 Read the results of the first run; verify that the `dart` job passes and the run summary shows the coverage line. If `ffi_headless_test` fails for lack of a Metal device, apply D260's fallback, record the result in D260, and verify on the next run that the `native` job passes and names the skipped tests; otherwise record in D260 that the real-FFI tests run on `macos-26`
- [x] 4.3 Push a temporary commit that makes one unit test fail, and verify that the `dart` job fails and names the test; then remove the commit with a force push to the branch
