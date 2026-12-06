## 1. Branch

- [x] 1.1 After PR #39 is merged, rebase `release/0.2.0` on `origin/main`; verify that `git log origin/main..release/0.2.0` lists only this change's commits and that `packages/mapigrade/CHANGELOG.md` has PR #39's entry under `## Unreleased`.

## 2. CHANGELOG entries

- [x] 2.1 For each bullet of `## Unreleased` and of each beta section in both CHANGELOGs, record whether it is kept, merged into a feature's description or left out (D361). For PR #39's entry, determine from `flutter_mapigrade` 0.1.0's Android code whether 0.1.0 had the defect. Verify that every bullet is accounted for.
- [x] 2.2 Draft `flutter_mapigrade`'s 0.2.0 entry against 0.1.0 and `mapigrade`'s 0.2.0 entry for the whole package (D360, D361), following `~/.claude/rules/changelog-entries.md`; verify that each **BREAKING** entry breaks code written for 0.1.0 and states its migration, and that every exported name the entries use exists in `lib/`.
- [x] 2.3 Show the user the drafts and the list of 2.1, and revise them until the user accepts them.
- [x] 2.4 Replace `## Unreleased` with the accepted `## 0.2.0` entries in both CHANGELOGs; verify that the beta sections below are unchanged (`git diff` touches only the top of each file).

## 3. READMEs and runbook

- [x] 3.1 In `packages/flutter_mapigrade/README.md`, change the installation command to `flutter pub add flutter_mapigrade` and remove "Without the version, pub chooses 0.1.0."; in `packages/mapigrade/README.md`, remove the paragraph and command under "Supported platforms" that add the beta by its version. Verify that `git grep -nE 'beta|prerelease' -- packages/*/README.md` finds nothing.
- [x] 3.2 In `docs/releasing.md`, describe the preparation of a stable release on a release branch merged through a pull request with the release commit last, and the CHANGELOG step for a stable release that follows prereleases (D360, D362); verify that the runbook no longer says to push the release to `main` directly.

## 4. Version

- [x] 4.1 Run `scripts/set_version.sh 0.2.0`; verify that both pubspecs have `version: 0.2.0`, `flutter_mapigrade` depends on `mapigrade: '>=0.2.0 <0.2.1'`, and `version_test.dart` and `ffi_pins_test.dart` pass.
- [x] 4.2 Run the unit tests and the analyzer of both packages; verify that they pass with no issues.

## 5. Release checks

- [x] 5.1 Commit, with the release commit `release 0.2.0` last, after the user confirms each commit message; push `release/0.2.0` and open a pull request to `main` after the user approves.
- [x] 5.2 From a clean clone of `release/0.2.0`, build `packages/mapigrade/example` for iOS in release mode without code signing; verify that the build succeeds.
- [x] 5.3 From the same clone, run pana on `mapigrade` and `flutter pub publish --dry-run` for `mapigrade`; verify 160/160 and no warnings. Fix what they report. pana can check `flutter_mapigrade` only after `mapigrade` 0.2.0 is published (6.1).
- [x] 5.4 Verify that `Tests` and `consumer-build` pass on the pull request.

## 6. Publish

- [x] 6.1 After the pull request is merged, the user publishes `mapigrade` 0.2.0, runs pana on `flutter_mapigrade` (160/160), and publishes `flutter_mapigrade` 0.2.0, from a clean clone of `main`, following `docs/releasing.md`; verify on pub.dev that both are listed as 0.2.0 with Android, iOS and macOS.
- [x] 6.2 After the user approves, tag the published commit `v0.2.0` and push the tag; verify with `git ls-remote --tags origin v0.2.0`.
