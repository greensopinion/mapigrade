## Why

Applications built with `mapigrade` need MapLibre Native FFI and mln-rs changes that no FFI release contains yet, for example mln-rs #1181, without which App Store Connect refuses an iOS application whose mln-rs imports `libicucore`. Today an unreleased pin works only on iOS and macOS: `maplibre_ffi.lock` names a hosted xcframework, but Android has no hosted equivalent, so an Android build without a local FFI build fails, and a prerelease can't declare Android (design D253 of `apple-only-beta-release`). We want to build applications for the App Store and Google Play from any FFI commit we choose, and to switch `mapigrade` between such a commit and an FFI release with one command, in either direction, for as long as we need unreleased changes.

## What Changes

- The lock pins the FFI in one of two ways:
  - A *release pin* names an upstream FFI release, as today.
  - A *hosted pin* names a *hosted build*: the FFI built by us at one commit of an FFI repository and uploaded as the assets of a GitHub prerelease `maplibre-native-ffi-<short commit>` of `greensopinion/mapigrade`.
- A hosted build contains the same artifacts as an upstream release at the same commit, for the platforms that `mapigrade` uses:
  - `MaplibreNativeC.xcframework.zip` with every slice of the upstream one;
  - one `maplibre-native-c-<preset>.tar.gz` for each preset that the xcframework and the Android runtime AAR are made from (at FFI main: 9 Apple presets, and `android-arm`, `android-arm64`, `android-x86` and `android-x64`);
  - `SHA256SUMS`, and `ffi-build.json`, which states the FFI repository, the FFI commit and the mln-rs commit.

  We build and package them with the FFI's own tasks and preset lists, so a hosted build differs from an upstream release only in the commits, the xcframework's code signature, timestamps, and upstream's separate attestation and SBOM assets.
- To use an mln-rs commit that FFI main doesn't record, we pin a commit on the fork `greensopinion/maplibre-native-ffi` that contains FFI main with its `third_party/mln-rs` submodule at that commit. The fork contains only source; the scripts stay in this repository.
- New script `scripts/build_hosted_ffi.sh` builds and packages those presets at the lock's repository and commit, checks the artifacts, and writes the assets and the release notes. You create the GitHub prerelease and upload the assets.
- `build_hosted_ffi.sh` checks every slice and ABI before it packages anything, and stops on the first failure:
  - every function that the FFI headers declare is an exported symbol;
  - an Android library depends only on NDK system libraries;
  - an Apple framework imports nothing from `libicucore` and nothing outside the system frameworks;
  - every Android library is stripped, and every 64-bit one has 16 KB-aligned `LOAD` segments, which Google Play requires; 32-bit Android uses 4 KB pages only.
- New script `scripts/pin_ffi.sh release <tag>` or `scripts/pin_ffi.sh hosted <tag>` writes the lock from the release's `SHA256SUMS` (and `ffi-build.json` for a hosted build), then updates `Package.swift`, fetches the tarballs and copies the notices. Switching back to an earlier hosted build needs no rebuild, because we never replace or delete a hosted asset.
- On Android, a hosted pin uses a new hosted mode in `android/build.gradle.kts`: Gradle downloads the Android tarballs from the lock's URLs, checks each against the lock's SHA-256 checksum, unpacks it, and builds as in local mode. A release pin still uses the runtime AAR from Maven Central, and `mapigrade.ffiDir` still takes precedence over both.
- A prerelease with a hosted pin declares Android. This replaces the rule of D253 that a prerelease without an FFI release doesn't declare Android.
- A version without a prerelease suffix still requires a release pin.
- `scripts/build_maplibre_ffi.sh` fetches the pinned commit from the lock's `MAPLIBRE_FFI_REPO` instead of the checkout's `origin`, so that a fork commit builds. It records in `BUILD_INFO` the mln-rs commit it built, and fails when that commit differs from the one the FFI commit records.
- `fetch_ffi_release.sh` and `copy_ffi_notices.sh` read a hosted build's tarballs as they read a release's, so the notices follow the pin of either kind. Both read the tarballs of every preset whose libraries applications contain, for both kinds of pin. Today a release pin's notices come only from `android-arm64`, although the AAR also ships `armeabi-v7a`, `x86` and `x86_64`.
- The presets' copies of a notice can differ: with mln-rs, the Rust crates differ per target, so `rust.md` of `android-x64` lists other crates than that of `android-arm64`. `copy_ffi_notices.sh` merges the copies of one platform family (Apple or Android): it keeps each license section and takes the union of the crates that use it. It fails on any other difference.
- Two new Claude Code skills in `.claude/skills/`. Each asks before every public action that it covers, and neither changes FFI source on its own.
- The skill `maplibre-ffi-fork` creates a commit on `greensopinion/maplibre-native-ffi` from a given FFI commit and a given mln-rs commit. When the FFI commit already records that mln-rs commit, it reports that no fork commit is needed. Otherwise it works in the FFI checkout:
  1. Fetch the FFI commit from `maplibre/maplibre-native-ffi`.
  2. Create a branch from it, named after both short commits, for example `ffi-0023712-mln-rs-34f4215`.
  3. Move the `third_party/mln-rs` submodule to the mln-rs commit. When that commit exists only on `greensopinion/mln-rs`, also set the submodule's URL in `.gitmodules` to the fork, so that the FFI's submodule sync fetches it from a repository that contains it.
  4. Run `mise run sync-c-headers` when mln-rs's headers changed, and commit the result.
  5. Build one preset to check that the commit builds. When the build fails because the FFI source needs a change for the new mln-rs, stop and report the failure.
  6. Ask before pushing the branch to the fork.

  The skill is also for trying an unmerged mln-rs change in the FFI without a hosted build.
- The skill `maplibre-ffi-pin` states how to use the scripts in this repository for three tasks:
  - switch to a release pin;
  - switch to an existing hosted build;
  - make a new hosted build from a given FFI commit and mln-rs commit, using `maplibre-ffi-fork` first when the FFI commit doesn't record that mln-rs commit.

  It states the order of the steps, and the files to commit and the tests to run after a switch. It also states that a hosted asset is never replaced. Claude prepares the assets and release notes, and asks before creating a GitHub prerelease or publishing to pub.dev. You create the prerelease and upload the assets.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-distribution`:
  - "Native libraries from the pinned release" allows a hosted pin, from which the Android, iOS and macOS builds download and check the FFI.
  - "Application build from the published archive" requires the Android libraries for the ABIs of a hosted build.
  - "Local FFI build for repository development" names the pinned artifacts instead of only the release artifacts.
  - New requirements cover the hosted build (its assets, its checks and that its assets are never replaced) and switching the pin.
- `map-texture`: "Supported platforms" states that a prerelease with a hosted pin supports Android on the ABIs of the hosted build.
- `third-party-notices`: the notice files come from the tarballs of the pinned release or hosted build, for every preset whose libraries applications contain, and the presets' differing copies of a notice are merged.

## Impact

- `packages/mapigrade/maplibre_ffi.lock`: the kind of pin, the hosted tag, and the Android tarball URLs and checksums.
- `packages/mapigrade/android/build.gradle.kts`: the hosted mode.
- `packages/mapigrade/darwin/mapigrade/Package.swift`, through `update_ffi_pins.sh`.
- `packages/mapigrade/test/ffi_pins_test.dart` and `third_party_notices_test.dart`.
- `scripts/`: the new `build_hosted_ffi.sh` and `pin_ffi.sh`, and changes to `build_maplibre_ffi.sh`, `fetch_ffi_release.sh`, `copy_ffi_notices.sh`, `package_xcframework.sh` and `consumer_build.sh`.
- `docs/releasing.md` and `docs/packaging.md`; the skills refer to them for the rationale instead of repeating it.
- `.claude/skills/maplibre-ffi-fork/SKILL.md` and `.claude/skills/maplibre-ffi-pin/SKILL.md`, new.
- Public actions, each with your approval:
  - a branch on `greensopinion/maplibre-native-ffi`;
  - a GitHub prerelease of `greensopinion/mapigrade` for each hosted build;
  - any later pub.dev publication.
- The change modifies requirements that the `apple-only-beta-release` deltas also modify. Archive that change first, so that this change's deltas apply to its text.
- Applications that use a path dependency on `mapigrade`, such as the Epic Ride Weather app, build for Android from a hosted pin without a local FFI build and without Gradle properties.
