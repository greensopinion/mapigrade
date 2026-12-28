# Tasks

## 1. One-time setup by the maintainer

- [x] 1.1 Turn on immutable releases in the repository's settings (D551). Verify that the setting shows as on, and that `gh release view maplibre-native-ffi-6d1a5ed-2` still lists its assets.
- [x] 1.2 Create the GitHub environment `pub.dev` without required reviewers (D542). Verify with `gh api repos/greensopinion/mapigrade/environments --jq '.environments[].name'`.
- [x] 1.3 On the admin page of `mapigrade` and of `flutter_mapigrade` on pub.dev, turn on automated publishing from GitHub Actions for `greensopinion/mapigrade`, with tag pattern `v{{version}}` and the required environment `pub.dev` (D541, D542). Record in design.md D541 whether pub.dev accepted the same pattern for both packages. If it didn't, use `flutter_mapigrade-v{{version}}` for `flutter_mapigrade`, and change groups 5 and 6 to the fallback of D541 before implementing them.

## 2. Hosted pins for every version

- [x] 2.1 In `packages/mapigrade/test/ffi_pins_test.dart`, remove `_stableHostedVersions`, `_stableHostedTag` and the check that uses them, and fail when a hosted pin states no Android archives (D550). Replace the tests of the removed rule with tests for the scenarios "Stable version with a hosted pin" and "Hosted pin without Android archives" of the `package-distribution` requirement "Native libraries from the pinned build". Verify that `flutter test test/ffi_pins_test.dart` passes in `packages/mapigrade`.
- [x] 2.2 Remove the case of a hosted pin without Android archives from `scripts/consumer_build.sh` and from `.github/workflows/consumer-build.yml` (D550). Verify that `shellcheck scripts/consumer_build.sh` reports nothing, and that the `Consumer build` workflow passes on the PR.
- [x] 2.3 Remove the statement that only a prerelease may have a hosted pin from the comment in `packages/mapigrade/maplibre_ffi.lock` and from `docs/ffi-builds.md`. Verify with `grep -rn -i 'prerelease' packages/mapigrade/maplibre_ffi.lock docs/ffi-builds.md` that no remaining match ties a hosted pin to a prerelease.

## 3. READMEs

- [x] 3.1 In "Native libraries" of `packages/mapigrade/README.md` and `packages/flutter_mapigrade/README.md`, state in one line that Android builds download the libraries from Maven Central or from a GitHub release of this repository (D553). Verify that both sections read correctly with the release pin of `main`, and that neither names an FFI version.

## 4. `release.sh prepare`

- [x] 4.1 Write `scripts/release_plan.py`: the version from the pubspec version and the options (D544), the CHANGELOG step, which fails when a CHANGELOG has no entry (D546), and the list of BREAKING entries under `## Unreleased` (D545). Write `scripts/release_plan_test.py` with the scenarios of "Release preparation", "Release version" and "Breaking change confirmation" in `package-release`, and verify that `python3 scripts/release_plan_test.py` passes.
- [x] 4.2 Run `scripts/release_plan_test.py` in the `Tests` workflow, next to the checks of the device tests' scripts. Verify that the job runs it on the PR, and that it fails when a test is changed to fail.
- [x] 4.3 Write `scripts/release.sh prepare [--minor] [--prerelease]`: check that `origin/main` has entries under `## Unreleased` and that no release PR is open; ask for confirmation of BREAKING entries, and fail without a terminal; then make the branch, run `set_version.sh`, apply the CHANGELOG step, run `version_test.dart`, commit `release <version>`, push and open the PR. Verify with `shellcheck`, and with a run against a scratch clone whose `origin` is a local bare repository, with `gh` replaced by a stub that records its arguments. The run must make a branch with one commit, write the right pubspecs and CHANGELOG headings, and stop at the BREAKING question.

## 5. `release.sh publish`

- [x] 5.1 Add `publish` to `scripts/release.sh` (D543). It finds the release PR, or the merged one after a failure, and reads its newest commit's check runs. It lists checks that are pending or failed and stops. When the PR's parent commit isn't `origin/main`, it redoes the release commit on `origin/main`, force-pushes and stops. Otherwise it runs `gh pr merge --rebase`, pushes `v<version>` on the merged commit unless that tag exists, and prints the publish run's address. Verify with `shellcheck`, and with the scratch setup of 4.3 for these cases: pending checks, `main` moved, merged without a tag, and tag present.

## 6. Publish workflow

- [x] 6.1 Write `.github/workflows/publish.yml` (D547-D549). Start it on `v*` tags, and with `workflow_dispatch` for a run without uploads. Check that the tag matches both pubspecs. For `mapigrade`: fetch the browser modules, check the archive's `assets/web/webgpu/` and `assets/web/webgl/`, run the dry run with no warnings and pana with full points, skip when pub.dev lists the version, and publish in environment `pub.dev`. Then wait for pub.dev's listing and do the same for `flutter_mapigrade`. Verify with a run in check mode on the PR's branch that every check before the uploads passes and that nothing is uploaded. GitHub runs `workflow_dispatch` only for a workflow on the default branch, so use a temporary `pull_request` trigger, and remove it before merging.
- [x] 6.2 Verify that the workflow fails as `package-release` requires: a run with a tag version that differs from the pubspecs fails before any upload, and a run with the browser modules removed after the fetch fails on the archive check. Use temporary steps with the temporary trigger of 6.1 for both, and remove them before merging.

## 7. Runbook

- [x] 7.1 Rewrite `docs/releasing.md` as D554 describes: the one-time setup, `prepare` and its options, `publish`, and what to do when the workflow fails. Remove the sections that D554 names. Verify that every command in it exists with the options it states, and that it doesn't mention clean clones, manual pana, device tests or the hosted-pin prerelease path.

## 8. End-to-end check

- [x] 8.1 The maintainer makes the next release with `scripts/release.sh prepare` and `scripts/release.sh publish`. Verify that pub.dev lists both packages at the new version with Android, iOS, macOS and web, that the tag `v<version>` is on the merged release commit, and that `deploy-demo.yml` ran for the tag. Done with 1.0.6 on 2026-12-26: pub.dev lists both packages at 1.0.6 with all four platforms, `v1.0.6` is on the merged release commit c508136, and `publish.yml` and `deploy-demo.yml` succeeded for the tag.

## Workflow follow-up

- Archive the change after 8.1, and sync the specs.
