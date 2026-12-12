# Releasing mapigrade and flutter_mapigrade

This runbook publishes a new version of `mapigrade` and `flutter_mapigrade` to pub.dev. We publish by hand, not from CI. The packages belong to the verified publisher [greensopinion.com](https://pub.dev/publishers/greensopinion.com/packages), so the account that publishes must be a member of that publisher.

Both packages always have the same version, and `flutter_mapigrade` depends on `mapigrade` with the range from that version to the next patch version, such as `>=0.2.0 <0.2.1`, which allows no other release of `mapigrade` (design D231 of the split-mapigrade-package change). A release of one package is unusable without a release of the other, so every release publishes both. `packages/flutter_mapigrade/test/version_test.dart` fails while the versions and the constraint differ.

## Before the release

Check that `main` can be released:

- `packages/mapigrade/maplibre_ffi.lock` has a release pin of a MapLibre Native FFI release, not `unstable-native-snapshot` or a hosted build; `packages/mapigrade/test/ffi_pins_test.dart` fails for a stable version with a hosted pin. With a hosted pin, only a prerelease can be published; see "Publish a prerelease with a hosted pin". The one exception is 1.0.x with the hosted build `maplibre-native-ffi-6d1a5ed-2`. We published 1.0.0 with that build so that it has a map on web (design D468 of the release-1-0-0 change), and a patch release must not remove that map. The test accepts no other hosted build for 1.0.x, and no hosted build for a later stable version. To update the pin, follow "Switch the pin" in [ffi-builds.md](ffi-builds.md#switch-the-pin).
- Neither `packages/mapigrade/pubspec.yaml` nor `packages/flutter_mapigrade/pubspec.yaml` has `publish_to: none`.
- The last pull request that changed `mapigrade`'s native code passed the `consumer-build` workflow. That workflow builds an application from the published archives of both packages.

## Prepare the release

1. Choose the version. Within 1.x, increase the minor version for a change that breaks the API of either package and the patch version for everything else (design D471 of the release-1-0-0 change). Mark each breaking change **BREAKING** in the CHANGELOG with its migration.
2. Make a branch `release/<version>` from `main`.
3. Run `scripts/set_version.sh <version>` at the repository root. It sets the `version` in both `pubspec.yaml` files and `flutter_mapigrade`'s constraint on `mapigrade` to the range from that version.
4. In `packages/mapigrade/CHANGELOG.md` and `packages/flutter_mapigrade/CHANGELOG.md`, rename `## Unreleased` to the version, and replace `<release>` with the FFI release that the lock pins. Keep only what a user of the package needs to know: changes to the API, to its behavior, to supported platforms and versions, and to the FFI version. Write only what changed since the previous version: when the FFI build or the browser modules are the same, don't mention them. Leave out internal changes, and details that the API documentation states. When a package has no such change, give it the entry "No changes; released with `<other package>` <version>."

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

With a hosted pin, the published archive contains the browser modules of `packages/mapigrade/assets/web/`, which git ignores. In the clean clone, run `scripts/fetch_web_ffi.sh` before `flutter pub publish --dry-run`, and check that the file list contains `assets/web/webgpu/` and `assets/web/webgl/`, and that `packages/mapigrade/lib/src/texture/web/browser_modules.dart` sets `browserModulesBundled` to true. With a release pin, the archive has no browser modules: state in the CHANGELOG entry that the version has no map on web, because the README refers to it.

When the release changes code in `packages/mapigrade/darwin/` or `packages/mapigrade/src/`, also build the example for iOS in release mode in that clone (`flutter build ios --no-codesign` in `packages/mapigrade/example`): a macOS build doesn't find code that the iOS SDK can't compile, as in 0.2.0-beta.4.

Run the [device tests](../CONTRIBUTING.md#device-tests) on the release branch, in the checkout that has the Terraform state: on a connected iPhone or iPad, and on the cloud devices of both lists. The cloud runs cost money.

```sh
cd packages/device_tests
./run.sh local -d <iPhone or iPad id>
./run.sh cloud -f devices.txt
./run.sh cloud -f devices-extended.txt
```

Fix what pana, the build and the device tests report on the release branch before you merge.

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

The tag starts the `Deploy the web demo` workflow (`.github/workflows/deploy-demo.yml`). When it has finished, open https://greensopinion.github.io/mapigrade/demo/ in Chrome, open a showcase, and check that the map shows and moves when you drag it. With a release pin, the workflow fails because the release has no browser modules, and the deployed demo stays as it was.

Add a `## Unreleased` section at the top of each `CHANGELOG.md` with the first change after the release.

## Publish a prerelease with a hosted pin

A hosted pin is a pin to an FFI build that we host ([ffi-builds.md](ffi-builds.md)). Publish from a branch `release/<version>` made from the commit with the hosted pin:

1. Run `scripts/set_version.sh <version>`. For a prerelease, whose suffix must end with a number, it sets `flutter_mapigrade`'s constraint on `mapigrade` to the range up to the next prerelease, such as `'>=0.2.0-beta.2 <0.2.0-beta.3'`.
2. At the top of both CHANGELOG entries, state that the prerelease uses a build of the FFI that MapLibre didn't publish, and name its commits. In "Native libraries" of both READMEs, describe what the build downloads, without the version or the hosted build's name: the CHANGELOG is the one place that states which FFI build a version uses.
3. Check that `ffi_pins_test.dart` and `version_test.dart` pass, commit, and push the branch.

Check and publish the packages as in "Check the packages" and "Publish", from a clean clone of the branch (`git clone --branch release/<version> …`), and tag the published commit `v<version>`. A hosted build has Android archives, so the prerelease declares Android; `0.2.0-beta.1`, whose hosted build had only the xcframework, didn't. After publishing, fast-forward the branch that the release branch was made from to it, so that its CHANGELOGs match pub.dev's; the release branch changes only the version, the CHANGELOGs and the READMEs. Add later changes to each CHANGELOG under a new `## Unreleased` heading. When an FFI release contains the pinned commit, pin it with `scripts/pin_ffi.sh release` and release from `main` as above.
