## Why

No CI job runs `flutter analyze`, the Dart unit tests or the C++ core tests. The only workflow, `consumer-build.yml`, builds a consumer application and runs the integration tests on an Android emulator, and only for pull requests that change package sources. A pull request can therefore break the analyzer, a unit test or a core test without a failed check. We want these checks running on `main` before `mapigrade-map` is merged into it, so that the merge's pull request is checked by them.

## What Changes

- A new workflow runs on every pull request, without a path filter, and on every push to `main`.
- A job on a Linux runner runs `flutter analyze` and `flutter test` in `packages/flutter_mapigrade`, `packages/demo` and `packages/test_harness`.
- The `flutter_mapigrade` unit tests run with coverage, and the job writes the line coverage to the job summary. No external service receives the coverage, the job uploads no coverage artifact, and no coverage threshold fails the job.
- A job on a macOS runner fetches the pinned FFI release with `scripts/fetch_ffi_release.sh`, and builds and runs the C++ core tests with CMake and ctest.
- If the macOS runner has no Metal device that the FFI can render with, the job runs only `core_tests`, which uses fake targets, and states why it doesn't run `map_texture_tests` and `ffi_headless_test`. The first run of the workflow on the pull request of this change decides this.
- `CONTRIBUTING.md` states which tests CI runs and which tests run only locally.

## Capabilities

### New Capabilities

- `continuous-integration`: the checks that run on every pull request and every push to `main`: the analyzer, the Dart unit tests of the repository's packages, the C++ core tests, and the coverage report of the published package's unit tests.

### Modified Capabilities

None.

## Impact

- New file `.github/workflows/tests.yml`; `consumer-build.yml` doesn't change.
- `CONTRIBUTING.md`, section "Tests".
- GitHub Actions minutes: one Linux job and one macOS job per pull request push and per push to `main`.
- When `mapigrade-map` is merged into `main`, the workflow needs the package directories of the split (`packages/mapigrade` and `packages/flutter_mapigrade`), and the core-test job needs the FFI source of that branch's lock, which names no release.
