# Proposal

## Why

A release of `mapigrade` and `flutter_mapigrade` takes about 15 manual steps from `docs/releasing.md`. Several of them repeat checks that CI already runs on the release PR: the publish dry run, the iOS release build, and the build from the published archives. Others exist only because of decisions that we have since revisited: the rule that only a prerelease may use a hosted pin, the release flow made from a hosted-pin commit, combining prerelease CHANGELOG entries, and per-release device tests. We want a release to take as little of the maintainer's time as possible.

## What Changes

- New script `scripts/release.sh` with two commands:
  - `prepare [--minor] [--prerelease]` chooses the version, sets it, renames `## Unreleased` in both CHANGELOGs, commits `release <version>` on `release/<version>`, pushes it and opens the release PR. When a CHANGELOG has a **BREAKING** entry and the version doesn't raise the minor version, it says so, suggests `--minor`, and asks before it continues.
  - `publish` merges the release PR when all of its checks have passed, and pushes the tag `v<version>` on the merged commit. When `main` has moved since `prepare`, it rebases the release PR, redoes the version and CHANGELOG step, force-pushes, and stops until CI has passed.
- New workflow, started by a `v*` tag, that publishes both packages to pub.dev with pub.dev's automated publishing: it fetches the browser modules, checks the archive, runs pana and the dry run for each package, publishes `mapigrade`, waits until pub.dev lists it, publishes `flutter_mapigrade`, and checks both on pub.dev. A rerun skips a package that pub.dev already lists at that version.
- Any version may use a hosted pin or a release pin. The rule that only a prerelease may have a hosted pin, and its 1.0.x exception, are removed.
- A hosted pin always states the Android archives, and `mapigrade` always declares Android. The allowance for a hosted pin without Android archives is removed; no hosted pin after 0.2.0-beta.1 used it.
- A release runs no device tests. The maintainer runs the device tests for each change that needs them.
- A release changes nothing in the CHANGELOGs but the `## Unreleased` heading. Entries of prereleases aren't combined into the entry of the stable version that follows them. CHANGELOG entries don't name the version of MapLibre Native FFI or mln-rs, or the kind of pin.
- The "Native libraries" sections of both READMEs name both hosts that Android builds can download from, so that they're correct with either pin.
- The repository's GitHub releases are immutable.
- `docs/releasing.md` describes the two commands, the one-time setup and what to do when a step fails.

## Capabilities

### New Capabilities

- `package-release`: how a version of both packages is prepared, approved, published to pub.dev and tagged.

### Modified Capabilities

- `package-distribution`: "Native libraries from the pinned release" is renamed to "Native libraries from the pinned build", drops the version rule for hosted pins, and requires Android archives in every hosted pin. "Application build from the published archive" is renamed to "Application build from the published archives" and drops the build without Android libraries. The renames remove the scenarios of the dropped behavior, which a modification can't. "Published archive contents" refers to the new name. "Hosted FFI build" requires immutable GitHub releases.
- `map-texture`: "Supported platforms" drops macOS and iOS only for a hosted pin without Android archives, and refers to the new name.
- `third-party-notices`: "Native notices in the license registry" refers to the new name.

## Impact

- New: `scripts/release.sh`, `.github/workflows/publish.yml`.
- Changed: `packages/mapigrade/test/ffi_pins_test.dart`, the comment in `packages/mapigrade/maplibre_ffi.lock`, `scripts/consumer_build.sh` and `.github/workflows/consumer-build.yml` (the case without Android archives), both READMEs ("Native libraries"), `docs/releasing.md`, `docs/ffi-builds.md`.
- One-time setup by the maintainer: automated publishing for both packages on pub.dev, the GitHub environment `pub.dev`, immutable releases.
- No change to either package's API.
