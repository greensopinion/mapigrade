# Spec Delta

## Purpose

Defines how a version of `mapigrade` and `flutter_mapigrade` is prepared, approved, published to pub.dev and tagged, so that a release takes two commands of the maintainer and CI does the publishing.

## ADDED Requirements

### Requirement: Release preparation
A command SHALL prepare a release from the newest commit of `main` on GitHub: it SHALL choose the version, set it in both packages, rename `## Unreleased` in both CHANGELOGs to the version, commit these changes as the only commit of a branch `release/<version>` with the message `release <version>`, push the branch and open a pull request to `main`. It SHALL change nothing else.

#### Scenario: Patch release
- **WHEN** the packages' version is 1.0.3, a CHANGELOG has entries under `## Unreleased`, and the maintainer runs the command without options
- **THEN** a pull request from `release/1.0.4` is open, its only commit is `release 1.0.4`, both pubspecs state 1.0.4 with `flutter_mapigrade`'s constraint `'>=1.0.4 <1.0.5'`, and both CHANGELOGs start with `## 1.0.4`

#### Scenario: Nothing to release
- **WHEN** neither CHANGELOG has an entry under `## Unreleased`
- **THEN** the command fails, states that there is nothing to release, and creates no branch and no pull request

#### Scenario: Release already prepared
- **WHEN** a release pull request is already open
- **THEN** the command fails, names that pull request, and creates no branch

#### Scenario: Package without changes
- **WHEN** only `mapigrade`'s CHANGELOG has entries under `## Unreleased`
- **THEN** `flutter_mapigrade`'s CHANGELOG gets the entry "No changes; released with `mapigrade` <version>." under the new version

### Requirement: Release version
The prepared version SHALL be the next patch version of the packages' version. An option SHALL make it the next minor version instead, and another option SHALL make it a prerelease of the version that the other options give, with the suffix `-beta.<n>`, where `<n>` is one more than that of the newest prerelease of that version, or 1 when there is none.

#### Scenario: Minor version
- **WHEN** the packages' version is 1.0.3 and the maintainer gives the option for a minor version
- **THEN** the prepared version is 1.1.0

#### Scenario: First prerelease
- **WHEN** the packages' version is 1.0.3 and the maintainer gives the options for a minor version and a prerelease
- **THEN** the prepared version is 1.1.0-beta.1

#### Scenario: Next prerelease
- **WHEN** the packages' version is 1.1.0-beta.1 and the maintainer gives the options for a minor version and a prerelease
- **THEN** the prepared version is 1.1.0-beta.2

#### Scenario: Stable version after prereleases
- **WHEN** the packages' version is 1.1.0-beta.2 and the maintainer gives no option
- **THEN** the prepared version is 1.1.0

### Requirement: Breaking change confirmation
When a CHANGELOG has an entry marked **BREAKING** under `## Unreleased`, and the prepared version doesn't raise the major or minor version of the last version without a prerelease suffix, the preparation SHALL show those entries, suggest the option for a minor version, and continue only when the maintainer confirms the version.

#### Scenario: Breaking change in a patch version
- **WHEN** the packages' version is 1.0.3, a CHANGELOG has a **BREAKING** entry under `## Unreleased`, and the maintainer runs the command without options
- **THEN** the command shows the entry, suggests the option for a minor version, and asks whether to continue with 1.0.4

#### Scenario: Maintainer declines
- **WHEN** the maintainer declines at that question
- **THEN** the command creates no branch and no pull request

#### Scenario: Breaking change in a minor version
- **WHEN** a CHANGELOG has a **BREAKING** entry and the maintainer gives the option for a minor version
- **THEN** the command doesn't ask

### Requirement: Release approval
A second command SHALL merge the release pull request and push the tag `v<version>` on the commit that the merge put on `main`. It SHALL merge only when every check of the pull request's newest commit has passed, and the pull request's commit is based on the newest commit of `main`. Merging the pull request with this command SHALL be the maintainer's approval to publish.

#### Scenario: Checks passed
- **WHEN** every check of the release pull request has passed and `main` hasn't changed since the preparation
- **THEN** the command merges the pull request, pushes the tag `v<version>` on the merged commit, and prints the address of the publish run that the tag started

#### Scenario: Checks not finished
- **WHEN** a check of the release pull request is still running or has failed
- **THEN** the command names each such check, and doesn't merge

#### Scenario: Main has moved
- **WHEN** another pull request was merged to `main` after the preparation
- **THEN** the command makes the release commit again on the newest commit of `main`, with the CHANGELOG entries that `main` now has under `## Unreleased`, pushes it to the release pull request, states that CI runs again, and doesn't merge

#### Scenario: New breaking change after the preparation
- **WHEN** `main` has moved, a new **BREAKING** entry is under `## Unreleased`, and the version doesn't raise the minor version
- **THEN** the command asks as the requirement "Breaking change confirmation" describes before it pushes

#### Scenario: Merged but not tagged
- **WHEN** the release pull request is merged and the tag `v<version>` doesn't exist
- **THEN** the command pushes the tag on the merged commit

### Requirement: Publishing from CI
A workflow that the push of a tag `v<version>` starts SHALL publish `mapigrade` and then `flutter_mapigrade` at that version to pub.dev, with pub.dev's automated publishing and no credentials stored in the repository. It SHALL fail and publish nothing when the tag's version differs from the version in either pubspec.

#### Scenario: Tag of a prepared release
- **WHEN** the maintainer's command pushes `v1.0.4` on the merged release commit
- **THEN** the workflow publishes `mapigrade` 1.0.4 and then `flutter_mapigrade` 1.0.4

#### Scenario: Tag that doesn't match the pubspec
- **WHEN** a tag `v1.0.5` is pushed on a commit whose pubspecs state 1.0.4
- **THEN** the workflow fails, states both versions, and publishes nothing

#### Scenario: Publishing outside the workflow's environment
- **WHEN** a workflow without the GitHub environment that pub.dev requires tries to publish either package
- **THEN** pub.dev refuses the upload

### Requirement: Checks before each upload
Before it uploads a package, the workflow SHALL fetch the browser modules of the pinned build, run pana on the package and a publish dry run. It SHALL fail and not upload that package when the dry run reports a warning, when pana grants fewer points than its maximum, or, for `mapigrade`, when the archive doesn't contain the files of `assets/web/webgpu/` and `assets/web/webgl/`.

#### Scenario: Missing browser modules
- **WHEN** the browser modules can't be fetched, or the archive of `mapigrade` contains no file under `assets/web/webgl/`
- **THEN** the workflow fails, names the missing directory, and uploads nothing

#### Scenario: pana finding
- **WHEN** pana grants `mapigrade` 150 of 160 points
- **THEN** the workflow fails, shows pana's report, and uploads nothing

### Requirement: Order of the uploads
The workflow SHALL upload `flutter_mapigrade` only after pub.dev lists `mapigrade` at the version, and SHALL fail when pub.dev doesn't list it within 10 minutes of the upload. A run of the workflow SHALL skip the upload of a package that pub.dev already lists at the version, so that a rerun after a failure completes the release.

#### Scenario: Rerun after a failed second upload
- **WHEN** `mapigrade` 1.0.4 was published, the upload of `flutter_mapigrade` failed, and the maintainer reruns the workflow
- **THEN** the run skips `mapigrade`, publishes `flutter_mapigrade` 1.0.4, and runs the checks after publishing

### Requirement: Checks after publishing
After the uploads, the workflow SHALL fail unless pub.dev lists both packages at the version, and pub.dev's tags of each package include the platforms Android, iOS, macOS and web.

#### Scenario: Platform missing
- **WHEN** pub.dev's tags of `mapigrade` at the new version don't include `platform:android`
- **THEN** the workflow fails and names the package and the platform

### Requirement: No device tests in a release
Neither command nor the workflow SHALL run the device tests on a connected device or in the cloud. The checks of the release pull request SHALL be the checks that CI runs on every pull request.

#### Scenario: Release of a change that touched Android code
- **WHEN** the release contains a change to `mapigrade`'s Android code
- **THEN** the release starts no cloud device run and no run on a connected device
