# Releasing mapigrade and flutter_mapigrade

This runbook publishes a new version of `mapigrade` and `flutter_mapigrade` to pub.dev. We publish by hand, not from CI. The packages belong to the verified publisher [greensopinion.com](https://pub.dev/publishers/greensopinion.com/packages), so the account that publishes must be a member of that publisher.

Both packages always have the same version, and `flutter_mapigrade` depends on `mapigrade` with the range from that version to the next patch version, such as `>=0.2.0 <0.2.1`, which allows no other release of `mapigrade` (design D231 of the split-mapigrade-package change). A release of one package is unusable without a release of the other, so every release publishes both. `packages/flutter_mapigrade/test/version_test.dart` fails while the versions and the constraint differ.

## Before the release

Check that `main` can be released:

- `packages/mapigrade/maplibre_ffi.lock` has a release pin of a MapLibre Native FFI release, not `unstable-native-snapshot` or a hosted build; `packages/mapigrade/test/ffi_pins_test.dart` fails for a stable version with a hosted pin. With a hosted pin, only a prerelease can be published; see "Hosted FFI builds". To update the pin, follow "Update the FFI" in [CONTRIBUTING.md](../CONTRIBUTING.md).
- Neither `packages/mapigrade/pubspec.yaml` nor `packages/flutter_mapigrade/pubspec.yaml` has `publish_to: none`.
- The last pull request that changed `mapigrade`'s native code passed the `consumer-build` workflow. That workflow builds an application from the published archives of both packages.

## Prepare the release

1. Choose the version. While the version is below 1.0.0, increase the minor version for a change that breaks the API of either package and the patch version for everything else.
2. Make a branch `release/<version>` from `main`.
3. Run `scripts/set_version.sh <version>` at the repository root. It sets the `version` in both `pubspec.yaml` files and `flutter_mapigrade`'s constraint on `mapigrade` to the range from that version.
4. In `packages/mapigrade/CHANGELOG.md` and `packages/flutter_mapigrade/CHANGELOG.md`, rename `## Unreleased` to the version, and replace `<release>` with the FFI release that the lock pins. Keep only what a user of the package needs to know: changes to the API, to its behavior, to supported platforms and versions, and to the FFI version. Leave out internal changes, and details that the API documentation states. When a package has no such change, give it the entry "No changes; released with `<other package>` <version>."

   When prereleases of the version came before it, such as 0.2.0-beta.1 to 0.2.0-beta.6 before 0.2.0, replace `## Unreleased` with one entry that describes the change from the previous stable release, or the package if it has none. Leave the prerelease entries below it unchanged. Leave out fixes of defects that only a prerelease had, and describe a change to a feature that a prerelease added as part of that feature.
5. Commit the release as the last commit of the branch, with the message `release <version>`. When you add a commit later, rebase so that the release commit stays last.
6. Push the branch and open a pull request to `main`. The `Tests` and `consumer-build` workflows must pass on it.

## Check the packages

Before you merge the pull request, run pana on `mapigrade` in a clean clone of the release branch, so that it checks only committed files:

```sh
git clone --branch release/<version> https://github.com/greensopinion/mapigrade.git /tmp/mapigrade-release
cd /tmp/mapigrade-release
flutter pub get
dart pub global activate pana
dart pub global run pana packages/mapigrade
```

pana resolves `flutter_mapigrade`'s dependency on `mapigrade` from pub.dev, so it can check `flutter_mapigrade` only after the new version of `mapigrade` is published (see Publish).

When the release changes code in `packages/mapigrade/darwin/` or `packages/mapigrade/src/`, also build the example for iOS in release mode in that clone (`flutter build ios --no-codesign` in `packages/mapigrade/example`): a macOS build doesn't find code that the iOS SDK can't compile, as in 0.2.0-beta.4.

Fix what pana and the build report on the release branch before you merge.

## Publish

After the pull request is merged, publish from a clean clone of `main`. `flutter pub publish` resolves `mapigrade` from pub.dev, so publish `mapigrade` first:

```sh
git clone https://github.com/greensopinion/mapigrade.git /tmp/mapigrade-publish
cd /tmp/mapigrade-publish
flutter pub get
```

Then:

```sh
cd packages/mapigrade
flutter pub publish --dry-run
flutter pub publish
```

When the new version of `mapigrade` is listed on pub.dev, run pana on `flutter_mapigrade`, fix what it reports, and publish it:

```sh
cd ../flutter_mapigrade
dart pub global run pana .
flutter pub publish --dry-run
flutter pub publish
```

Each dry run must report no warnings. After publishing, check each package's page on pub.dev: the version, the changelog and, after pub.dev finishes its analysis, the score and the platforms. Both packages must list Android, iOS and macOS. Tag the published commit `v<version>` and push the tag.

Add a `## Unreleased` section at the top of each `CHANGELOG.md` with the first change after the release.

## Hosted FFI builds

`packages/mapigrade/maplibre_ffi.lock` pins the MapLibre Native FFI in one of two ways (design D269 of the hosted-ffi-builds change):

- a *release pin* names an upstream FFI release; Android builds take the FFI's runtime AAR from Maven Central;
- a *hosted pin* names a *hosted build*: the FFI built by us at one commit, with the artifacts that an upstream release at that commit has for Apple platforms and Android, uploaded as the assets of a GitHub prerelease `maplibre-native-ffi-<short commit>` of `greensopinion/mapigrade`. Android builds download its Android archives.

Only a prerelease of the packages may have a hosted pin; `ffi_pins_test.dart` fails for a stable version with one. Never replace or delete a hosted asset once a commit or a published package references it: Swift Package Manager and Gradle check the checksums in the lock, so a new build of the same commit gets a new tag (`…-2`, `…-3`).

### Make a hosted build

1. Set `MAPLIBRE_FFI_REPO` and `MAPLIBRE_FFI_COMMIT` in the lock. To build an mln-rs commit that the FFI commit doesn't record, first make a commit on `greensopinion/maplibre-native-ffi` that contains the FFI commit with its `third_party/mln-rs` submodule at that mln-rs commit (design D276), and set those two values to it.
2. Run `scripts/build_hosted_ffi.sh`. It checks out the commit, builds and packages the presets of the FFI's xcframework and Android runtime with the FFI's own tasks, checks every library with `scripts/check_ffi_artifacts.sh` (exports, dependencies, `libicucore` imports, 16 KB alignment), and writes the assets and release notes into `third_party/maplibre-native-ffi-hosted/<tag>/`. It writes nothing when a check fails. A full build takes about 40 minutes on an M-series Mac, and needs the tvOS and visionOS platforms installed in Xcode, and Homebrew's `vulkan-loader` and `molten-vk` for the macOS presets' Vulkan backend, which the FFI's `.config/mise.macos.toml` lists.
3. Create the prerelease and upload the assets:

   ```sh
   gh release create <tag> --repo greensopinion/mapigrade --prerelease \
     --title <tag> --notes-file third_party/maplibre-native-ffi-hosted/<tag>/release-notes.md \
     third_party/maplibre-native-ffi-hosted/<tag>/assets/*
   ```

4. Pin it, as below.

### Switch the pin

```sh
scripts/pin_ffi.sh hosted maplibre-native-ffi-<short commit>   # a hosted build
scripts/pin_ffi.sh release v0.202612.0                         # an upstream release
```

The script writes the lock from the release's `SHA256SUMS` (and, for a hosted build, its `ffi-build.json`), writes the xcframework URL and checksum into `Package.swift`, fetches the tarballs, and copies the notices. It doesn't build the FFI, so switching back to an earlier hosted build is as fast as switching to a release. When a step fails, it restores the files it changed. Then:

1. Run the unit tests of both packages. On a branch with a stable version and a hosted pin, `the package can be released with its FFI pin` fails, as intended.
2. Build the test harness for macOS, and for Android without `mapigrade.ffiDir`, so that the build uses the pinned artifacts.
3. Commit `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift` and `packages/mapigrade/notices/` together.

`copy_ffi_notices.sh` merges a notice whose versions differ between the presets of one platform family, such as `rust.md`, whose crates Cargo resolves per target (design D278).

### Publish a prerelease with a hosted pin

Publish from a branch `release/<version>` made from the commit with the hosted pin:

1. Run `scripts/set_version.sh <version>`. For a prerelease, whose suffix must end with a number, it sets `flutter_mapigrade`'s constraint on `mapigrade` to the range up to the next prerelease, such as `'>=0.2.0-beta.2 <0.2.0-beta.3'`.
2. At the top of both CHANGELOG entries, state that the prerelease uses a build of the FFI that MapLibre didn't publish, and name its commits. In "Native libraries" of both READMEs, describe what the build downloads, without the version or the hosted build's name: the CHANGELOG is the one place that states which FFI build a version uses.
3. Check that `ffi_pins_test.dart` and `version_test.dart` pass, commit, and push the branch.

Check and publish the packages as above, from a clean clone of the branch (`git clone --branch release/<version> …`), and tag the published commit `v<version>`. A hosted build has Android archives, so the prerelease declares Android; `0.2.0-beta.1`, whose hosted build had only the xcframework, didn't. After publishing, fast-forward the branch that the release branch was made from to it, so that its CHANGELOGs match pub.dev's; the release branch changes only the version, the CHANGELOGs and the READMEs. Add later changes to each CHANGELOG under a new `## Unreleased` heading. When an FFI release contains the pinned commit, pin it with `scripts/pin_ffi.sh release` and release from `main` as above.
