## Context

See proposal.md for the motivation. `consumer-build.yml` already sets up Flutter 3.47.5 on `macos-26` and `ubuntu-24.04` runners and runs `scripts/fetch_ffi_release.sh`. On `main`, the lock names the release `0.202610.3`, so that script downloads and unpacks the `MaplibreNativeC.xcframework` that `test/native/CMakeLists.txt` links. `CMakeLists.txt` builds three ctest tests: `core_tests` (fake targets), and `map_texture_tests` and `ffi_headless_test` (real FFI, headless Metal). The core tests load styles without sources and need no network access. The build hook of `flutter_mapigrade` declares an asset only for Android, so `flutter test` runs on Linux.

Design numbers continue after D255, the last number on `mapigrade-map`, so that the numbers don't collide when that branch is merged.

## Goals / Non-Goals

**Goals:**
- Run the checks of the `continuous-integration` spec on GitHub-hosted runners only.
- Keep the job list easy to change for the package split of `mapigrade-map`.

**Non-Goals:**
- Integration tests on macOS, iOS or a device.
- Changes to `consumer-build.yml`, including its path filter.
- A coverage history, badge or threshold.

## Decisions

### D256. One workflow with two jobs

`.github/workflows/tests.yml` has a `dart` job on `ubuntu-24.04` and a `native` job on `macos-26`, triggered by `pull_request` without a path filter and by `push` to `main`. A `concurrency` group per workflow and ref, with `cancel-in-progress` for pull requests, cancels the run of a superseded push to a pull request's branch.

The Dart checks run on Linux because Linux runners cost a tenth of macOS runners in GitHub's billing and the Dart unit tests don't need a native library. The core tests need macOS because they use Metal.

Alternative: adding the jobs to `consumer-build.yml`. Its path filter skips pull requests that the new checks must cover, and its jobs take up to 90 minutes, so a unit test failure would be reported with the consumer build.

### D257. The analyzer runs once at the workspace root

The `dart` job runs `flutter analyze --fatal-infos` at the repository root, which analyzes every package of the pub workspace, including `flutter_mapigrade/example`, which has no tests. It then runs `flutter test` in `packages/flutter_mapigrade` with `--coverage`, and in `packages/demo` and `packages/test_harness` without it. The package directories are a list in one step, so the package split adds one entry.

Alternative: `flutter analyze` in each package, as `CONTRIBUTING.md` shows. It misses `example` unless listed, and gives the same result otherwise.

### D258. Line coverage from lcov.info, without extra tools

A shell step sums the `LF` and `LH` records of `packages/flutter_mapigrade/coverage/lcov.info` and appends the percentage with both numbers to `$GITHUB_STEP_SUMMARY`. It doesn't install `lcov`, which only this step would use.

### D259. The native job builds with the fetched release

The `native` job runs `scripts/fetch_ffi_release.sh`, then the cmake configure, build and `ctest --output-on-failure` commands of `CONTRIBUTING.md`. `fetch_ffi_release.sh` also downloads the Android tarballs, which the job doesn't use; the script has no option to skip them, and the download is small next to the macOS runner's setup.

### D260. The first run decides whether the real-FFI tests run

GitHub's Apple-silicon runners are virtual machines, and we haven't verified that they have a Metal device that the FFI can render with. The workflow first runs all three ctest tests. If `ffi_headless_test` fails on the pull request of this change because there is no usable Metal device, we change the `native` job to `ctest -R core_tests`, add a comment and a step summary line that name the skipped tests and the reason, and record the result in this decision. We don't detect Metal at run time: the result depends on the runner image, not on the change being tested, and a run-time check could hide a real failure of the real-FFI tests.

Result: the `macos-26` runner has a Metal device that the FFI renders with, and all three ctest tests run. The first run failed `RejectedLayerJsonIsReportedAsRenderError` in `map_texture_tests`: on the slower runner, the core reconciled the overlays twice and reported a rejected overlay layer twice. That was a bug in the core, which local runs didn't show. We fixed it in a separate pull request, "report a rejected overlay layer once", and this change's branch is based on it.

## Risks / Trade-offs

- [The runner has no usable Metal device] → D260; the fake-target tests still run, and `CONTRIBUTING.md` states that the real-FFI tests run only locally.
- [A download from GitHub's release assets fails] → The run fails and is rerun; `fetch_ffi_release.sh` checks every file against `SHA256SUMS`, so a partial download doesn't pass.
- [macOS runner time on every pull request, including documentation-only ones] → Accepted, as the spec requires the checks on every pull request; the concurrency group cancels superseded runs.
- [The merge of `mapigrade-map` changes the package directories and the lock] → The proposal's Impact names both; the merge's pull request updates the package list (D257) and the native job's FFI source.
