## Why

`main` pins MapLibre Native FFI release 0.202612.2 (PR #32), so the 0.2.0 prereleases can become the stable release 0.2.0. `docs/releasing.md` refuses a stable version only with a hosted pin, and open-gaps listed the release pin as the only item that blocked 0.2.0. 0.2.0 is the first stable release of `mapigrade`, and the first stable release of `flutter_mapigrade` since 0.1.0, which was before the package split. Without a stable release, `flutter pub add` chooses `flutter_mapigrade` 0.1.0, and an app gets `mapigrade` only with an explicit prerelease version.

We release after PR #39 (skip-closed-android-windows) is merged.

## What Changes

- Each package's CHANGELOG has one complete `## 0.2.0` entry in place of `## Unreleased`: for `flutter_mapigrade`, the change from 0.1.0; for `mapigrade`, the whole package. It has no part for the change from 0.2.0-beta.6. The beta entries stay below it, unchanged.
- Both READMEs drop the instructions to add a prerelease by its version.
- Both packages have version 0.2.0, and `flutter_mapigrade` depends on `mapigrade` `>=0.2.0 <0.2.1`.
- `docs/releasing.md` states that a stable release is prepared on a release branch and merged into `main` through a pull request, and how to write the CHANGELOG entry of a stable release that follows prereleases.
- A pull request from `release/0.2.0` to `main`. The user publishes both packages by hand, and we tag the published commit `v0.2.0`.

No public API, behavior or requirement changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. No spec states requirements for the CHANGELOGs, the READMEs' installation instructions or the release procedure, so the change sets `skip_specs: true`.

## Impact

- `packages/mapigrade/CHANGELOG.md`, `packages/flutter_mapigrade/CHANGELOG.md`
- `packages/mapigrade/README.md`, `packages/flutter_mapigrade/README.md`
- `packages/mapigrade/pubspec.yaml`, `packages/flutter_mapigrade/pubspec.yaml` (through `scripts/set_version.sh`)
- `docs/releasing.md`
- pub.dev: `mapigrade` 0.2.0 and `flutter_mapigrade` 0.2.0, published by the user
