## 1. Branch

- [x] 1.1 Make the branch `release/1.0.0` from `origin/main`; verify that `maplibre_ffi.lock` pins `maplibre-native-ffi-6d1a5ed-2`.

## 2. Pin rule

- [x] 2.1 In `packages/mapigrade/test/ffi_pins_test.dart`, accept a stable version with a hosted pin only for version `1.0.0` with the hosted tag `maplibre-native-ffi-6d1a5ed-2`, with the other hosted-pin checks unchanged (D468). Add tests for the scenarios "Version 1.0.0 with its hosted build", "Version 1.0.0 with another hosted build" and "Stable version without an FFI release" with version 1.0.1; verify that they pass in the devcontainer.
- [x] 2.2 In `docs/releasing.md`, name the exception for 1.0.0 where the runbook states that only a prerelease has a hosted pin, and replace the version rule "while the version is below 1.0.0" with D471's rule for 1.x; verify that `git grep -n "below 1.0.0" docs/releasing.md` finds nothing.

## 3. READMEs and limitations

- [x] 3.1 In `README.md`, change "Status" to D471's rule, and "Development requirements" and the comment in "Build and run" to the pinned FFI build (D473); verify that `git grep -n "pre-1.0\|0.x releases\|FFI release" README.md` finds nothing.
- [x] 3.2 In `packages/demo/README.md`, change "the pinned MapLibre Native FFI release" to the pinned build; verify with `git grep -n "FFI release" packages/demo/README.md`.
- [x] 3.3 In `packages/mapigrade/README.md`, replace the globe limitation with the two globe limitations, narrow the statement about adding sources or layers, and add web to "One Dart API and one renderer" (D473); verify that every exported name that the new text uses exists in `packages/mapigrade/lib/`.
- [x] 3.4 In `packages/flutter_mapigrade/README.md`, add the Web row to the requirements table, narrow the statement about adding sources or layers, and add web to "One Dart API and one renderer" (D473); verify that the Web row matches the `mapigrade` README's.
- [x] 3.5 In `docs/limitations.md`, replace "The map doesn't support the globe." with the globe limitations (D473); verify that the file and the `mapigrade` README state the same globe limitations.

## 4. CHANGELOG entries

- [x] 4.1 For each bullet of `## Unreleased` and of the 0.2.2-beta.1 to beta.3 entries in both CHANGELOGs, record whether it is kept, merged into a feature's description or left out (D472); verify that every bullet is accounted for.
- [x] 4.2 Draft both `## 1.0.0` entries against 0.2.1, following `~/.claude/rules/changelog-entries.md`, naming the FFI build `6d1a5ed` (FFI `379b0bb` with mln-rs `5674e95`, from the GitHub release `maplibre-native-ffi-6d1a5ed-2`) and stating that the version contains the browser modules; verify that each **BREAKING** entry breaks code written for 0.2.1 and states its migration.
- [x] 4.3 Show the user the drafts and the list of 4.1, and revise them until the user accepts them.
- [x] 4.4 Replace `## Unreleased` with the accepted entries in both CHANGELOGs; verify that `git diff` changes only the top of each file.

## 5. Version

- [x] 5.1 Run `scripts/set_version.sh 1.0.0`; verify that both pubspecs have `version: 1.0.0`, that `flutter_mapigrade` depends on `mapigrade: '>=1.0.0 <1.0.1'`, and that `version_test.dart` and `ffi_pins_test.dart` pass.
- [x] 5.2 Run the analyzer and the unit tests of both packages in the devcontainer; verify that they pass with no issues.

## 6. Release checks

- [x] 6.1 Commit, with the release commit `release 1.0.0` last, after the user confirms each commit message; after the user approves, push `release/1.0.0` and open a pull request to `main`.
- [x] 6.2 From a clean clone of `release/1.0.0`, run `scripts/fetch_web_ffi.sh`, pana on `mapigrade` and `flutter pub publish --dry-run` in `packages/mapigrade`; verify 160/160, no warnings, `assets/web/webgpu/` and `assets/web/webgl/` in the file list, and `browserModulesBundled` true.
- [x] 6.3 From the same clone, build `packages/mapigrade/example` for iOS in release mode without code signing; verify that the build succeeds.
- [x] 6.4 Run the device tests on the release branch: `./run.sh local` on the iPhone 13, and, after the user approves each cloud run, `./run.sh cloud -f devices.txt` and `./run.sh cloud -f devices-extended.txt`; verify that every test passes, including "display buffers replaced by resizes are freed afterwards" on the iPhone 13.
- [x] 6.5 Verify that `Tests` and `consumer-build` pass on the pull request.

## 7. Publish

- [x] 7.1 After the pull request is merged, the user publishes `mapigrade` 1.0.0, runs pana on `flutter_mapigrade`, and publishes `flutter_mapigrade` 1.0.0 from a clean clone of `main`, following `docs/releasing.md`; verify on pub.dev that both are listed as 1.0.0 with Android, iOS and macOS.
- [x] 7.2 After the user approves, tag the published commit `v1.0.0` and push the tag; verify with `git ls-remote --tags origin v1.0.0`.
- [x] 7.3 When the `Deploy the web demo` workflow started by the tag has finished, open https://greensopinion.github.io/mapigrade/demo/ in Chrome, open a showcase, and verify that the map shows and moves when dragged.
