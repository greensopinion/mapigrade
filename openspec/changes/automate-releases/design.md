# Design

## Context

See proposal.md for the motivation. Facts that constrain the approach:

- The release PR already runs `consumer-build`, because it changes both pubspecs. That workflow runs `flutter pub publish --dry-run` for both packages and builds an application from the archives, including `flutter build ios --release --no-codesign`. It doesn't run `scripts/fetch_web_ffi.sh` or pana.
- pub.dev's automated publishing accepts an upload only from a GitHub Actions run that the push of a tag started. The tag's version must equal the pubspec's version. pub.dev can require that the job runs in a named GitHub environment, which a workflow edit can't get around. Its documentation says to give each package of a repository its own tag pattern.
- GitHub starts no workflow for a tag or a pull request that a workflow creates with `GITHUB_TOKEN`. It does start workflows for a tag that a maintainer pushes with their own credentials.
- The `main` ruleset requires linear history and blocks force-pushes and deletion. It requires no status checks, so `gh pr merge` doesn't wait for CI. The repository deletes a branch on merge.
- Both packages have a `.pubignore`, which pub reads in place of `.gitignore`. An untracked file in a package directory of a working checkout ends up in the archive. A CI checkout has none.
- pub.dev lists Android, iOS, macOS and web for both packages today.

## Goals / Non-Goals

**Goals:**

- A release takes two commands of the maintainer, `prepare` and `publish`, and no other step.
- Every upload comes from a fresh CI checkout of the merged release commit.

**Non-Goals:**

- Device tests in a release (D552).
- A check of the deployed web demo. The web integration tests run on every PR.
- Releasing from a branch other than `main`.

## Decisions

### D540: Two commands on the maintainer's machine, publishing in CI

`scripts/release.sh prepare` opens the release PR, and `scripts/release.sh publish` merges it and pushes the tag. The tag starts `.github/workflows/publish.yml`, which uploads both packages.

`release.sh` runs `git` and `gh`. It calls `scripts/release_plan.py` for the parts that don't need the network: the version, the CHANGELOG step and finding BREAKING entries. `scripts/release_plan_test.py` tests those parts, and the `Tests` workflow runs it.

Alternatives:
- A workflow that keeps a release PR open and up to date, with labels to choose the version. It needs a GitHub App or a PAT, because a PR opened with `GITHUB_TOKEN` gets no checks, and a label for every version other than the next patch.
- Publishing from the maintainer's machine. It needs no pub.dev setup, but the uploaded archive depends on that machine's Flutter version, its pub credentials and its working state.
- A `publish` command that starts the workflow with `workflow_dispatch`. pub.dev rejects uploads from runs that a tag push didn't start.

### D541: One tag for both packages

The maintainer's command pushes one tag, `v<version>`, and both packages use the tag pattern `v{{version}}`. One workflow run uploads both packages in order, and `deploy-demo.yml` keeps starting on `v*` tags.

pub.dev's documentation advises a separate tag pattern per package, but doesn't say that it rejects two packages with the same pattern. If the one-time setup shows that it does, `flutter_mapigrade` uses `flutter_mapigrade-v{{version}}`. `publish` then pushes both tags, and a second workflow, started by the second tag, waits until pub.dev lists `mapigrade` at the version.

### D542: Environment `pub.dev` without reviewers

Both packages require the GitHub environment `pub.dev` on pub.dev, and only the upload job of `publish.yml` uses it. The environment has no required reviewers: running `publish` is the approval, and a reviewer would add a second manual step.

### D543: Merge gate of `publish`

`publish` reads the release PR's newest commit and its check runs from the GitHub API. It merges only when every check has passed and the PR's parent commit is `origin/main`. It merges with `gh pr merge --rebase`, which meets the linear-history rule and puts the single release commit on `main` as it was tested. It then pushes `v<version>` on the merged commit and prints the address of the publish run.

When `main` has moved, `publish` runs the CHANGELOG and version step of `prepare` again on the newest `main`, force-pushes the release branch, and stops. The version stays the same unless the confirmation of D545 asks for a different one. Every step checks what's already done, so the maintainer runs `publish` again after a failure or after CI.

### D544: Version computation

`prepare` computes the version from the pubspec version, the same way `pub_semver` does:

| Option | Result |
|---|---|
| none | `nextPatch` |
| `--minor` | `nextMinor` |
| `--prerelease` | adds `-beta.<n>` to that result; `<n>` is one more than the newest `-beta` of that version in the pubspec, otherwise 1 |

`scripts/set_version.sh` and `version_test.dart` already handle prerelease versions and stay as they are.

### D545: Breaking change confirmation

`prepare` looks for `**BREAKING**` in the `## Unreleased` sections of both CHANGELOGs. When it finds an entry and the version doesn't raise the minor or major version of the last stable version, it prints the entries, suggests `--minor`, and asks y/N. Without a terminal, it fails instead of asking. This replaces step 1 of today's runbook.

### D546: The CHANGELOG step

The release renames `## Unreleased` to `## <version>`. A package without entries gets "No changes; released with `<other package>` <version>." Entries of prereleases stay as they are and aren't combined into the stable version's entry. A user who upgrades from the last stable version reads the prerelease entries too.

CHANGELOG entries don't state the FFI or mln-rs version or the kind of pin. The published entries that do stay as they are.

### D547: Checks in the publish workflow

The workflow runs on `ubuntu-latest` with the Flutter version that `tests.yml` pins. For each package, in order:

1. Run `scripts/fetch_web_ffi.sh` (for `mapigrade`).
2. Run the dry run, and fail on any warning. For `mapigrade`, also fail unless the file list has files under `assets/web/webgpu/` and `assets/web/webgl/`.
3. Run pana, and fail unless it grants its maximum points.
4. Run `flutter pub publish --force`.

pana for `flutter_mapigrade` runs after pub.dev lists `mapigrade`, because pana resolves `mapigrade` from pub.dev.

The workflow can also be started with `workflow_dispatch` on any branch. That run does every check that doesn't need the new version on pub.dev, and uploads nothing, so the workflow can be tested without a release.

Alternative: run pana in a PR check. It can't check `flutter_mapigrade` before `mapigrade` is published, so it would cover only one package.

### D548: Reruns

Before each upload, the workflow asks `https://pub.dev/api/packages/<package>/versions/<version>`, and skips the upload when pub.dev lists the version. After the upload of `mapigrade`, it polls that address every 15 s for up to 10 minutes. A rerun of a failed run completes the release.

### D549: Check after publishing

The workflow polls `https://pub.dev/api/packages/<package>/score` until its tags for the version include `platform:android`, `platform:ios`, `platform:macos` and `platform:web`, for up to 30 minutes. pub.dev adds the tags after its analysis.

### D550: Hosted pins are eligible for every version

`ffi_pins_test.dart` drops `_stableHostedVersions` and `_stableHostedTag` and the check that uses them. It fails when a hosted pin states no Android archives, and it keeps the check that `mapigrade` declares Android with Android archives. `scripts/consumer_build.sh` and `consumer-build.yml` drop the case of a hosted pin without Android archives, along with any test that runs it. The lock comment and `docs/ffi-builds.md` stop saying that only a prerelease may have a hosted pin. This replaces D274 and D468.

### D551: Immutable releases

The maintainer turns on immutable releases in the repository's settings. GitHub then refuses changes to the assets and the tag of a published release. The hosted-build step `gh release create … <assets>` uploads all assets before it publishes the release. Its first run after the setting changes confirms that.

### D552: No device tests in a release

The maintainer runs the device tests, in the cloud and on a connected iPhone, for each change that needs them, before it's merged. A release repeats no device test.

### D553: README "Native libraries"

Both READMEs state that Android builds download the libraries from Maven Central or from a GitHub release of this repository, and that iOS and macOS builds download the framework from a GitHub release of the FFI or of this repository. This holds for either pin, so pinning needs no README change.

### D554: `docs/releasing.md`

The runbook describes:
- the one-time setup;
- `prepare` and its options;
- `publish`;
- what to do when the workflow fails: fix on `main`, then run `prepare` for the next version, or rerun the run when nothing was uploaded.

It drops the "Before the release" checks, the clean clones, the manual pana, the iOS build, the device tests, the hosted-pin prerelease section and the demo check.

## Risks / Trade-offs

- [pana loses points for a reason outside the packages, such as a dependency's new major version] → The workflow fails before the upload. The maintainer updates the dependency on `main` and releases the next version, or relaxes D547 in a change.
- [`mapigrade` is published and `flutter_mapigrade` fails] → Until the rerun, pub.dev has a `mapigrade` that no `flutter_mapigrade` accepts. Existing applications keep resolving the previous pair, because `flutter_mapigrade` allows exactly one `mapigrade` version. D548 lets the rerun complete the release.
- [pub.dev rejects the shared tag pattern] → The setup shows this before the first release, and D541 describes the fallback.
- [The maintainer's `gh` session lacks a scope or is signed out] → `publish` fails before the merge, and nothing changes.
- [A release depends on CI checks that someone can turn off] → The ruleset requires no checks. `publish` reads the checks of the PR's commit instead.

## Migration Plan

1. The maintainer does the one-time setup: immutable releases; the environment `pub.dev`; automated publishing for both packages with tag pattern `v{{version}}` and environment `pub.dev`.
2. The script and workflow are merged with this change. The next release uses them, and the first run shows whether D541 holds.
3. Rollback: publish by hand from a clean clone of the tagged commit with `flutter pub publish`, which still works, since the maintainer's account stays an uploader.

## Open Questions

- Does pub.dev accept `v{{version}}` for both packages (D541)? The one-time setup answers it, and the fallback changes only the workflow file and the tags that `publish` pushes.
