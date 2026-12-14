---
name: maplibre-ffi-pin
description: Switch mapigrade's MapLibre Native FFI pin to an upstream release or to a hosted build, or make a new hosted build from an FFI commit and an mln-rs commit. Use when the user wants mapigrade (or an app built with it) to use an FFI release, an unreleased FFI or mln-rs commit, or an earlier hosted build.
---

# Pin the MapLibre Native FFI

`docs/ffi-builds.md` states the procedure's reasons and details; design D269 to D278 of the hosted-ffi-builds change state the decisions. Run every command from the repository root.

Decide which task the user wants:

- an upstream release: **Switch to a release**;
- a hosted build that exists (a prerelease `maplibre-native-ffi-*` of `greensopinion/mapigrade`, see `gh release list --repo greensopinion/mapigrade`): **Switch to a hosted build**;
- FFI or mln-rs changes that no release or hosted build has: **Make a hosted build**, then **Switch to a hosted build**.

## Switch to a release

1. `scripts/pin_ffi.sh release v<version>`. Before it changes a file, it checks the npm packages with the release's browser modules: their hashes, provenance, install scripts and dependencies, and that the registry published them at least 21 days ago. `docs/ffi-builds.md`, "Checks of the npm packages", states the checks.
2. When only the age check fails, tell the user the date on which the packages are 21 days old, and ask whether to wait or to accept the version. After a yes for this version, run the script with `--accept-npm-age <version>`, and record the exception and its reason in `docs/ffi-builds.md`. The exception for 0.202612.3 applies to no other version.
3. When another check fails, report it and stop. Don't work around it.
4. Do **After a switch**.

## Switch to a hosted build

1. `scripts/pin_ffi.sh hosted <tag>`
2. Do **After a switch**.

## Make a hosted build

1. Get the FFI commit and the mln-rs commit from the user. When the FFI commit doesn't record that mln-rs commit (`git ls-tree <commit> third_party/mln-rs` in an FFI checkout), use the `maplibre-ffi-fork` skill first; it gives a commit on `greensopinion/maplibre-native-ffi`.
2. In `packages/mapigrade/maplibre_ffi.lock`, set `MAPLIBRE_FFI_REPO` and `MAPLIBRE_FFI_COMMIT` to that commit's repository and full hash. Leave the other values; `pin_ffi.sh` writes them.
3. Run `scripts/build_hosted_ffi.sh` in the background, wrapped in `caffeinate -i`; it takes about 40 minutes. When the tag `maplibre-native-ffi-<short commit>` exists, it refuses; pass `--tag <tag>-2` (or the next free suffix). Never reuse a tag.
4. When it fails, report the check or build error, and stop. Don't change FFI source; a missing Xcode platform or Rust target is for the user to install.
5. Show the user `third_party/maplibre-native-ffi-hosted/<tag>/release-notes.md` and the asset list, and ask: "Create the prerelease `<tag>` of greensopinion/mapigrade with these assets?". The user creates it, or after a yes, run:

   ```sh
   gh release create <tag> --repo greensopinion/mapigrade --prerelease --title <tag> \
     --notes-file third_party/maplibre-native-ffi-hosted/<tag>/release-notes.md \
     third_party/maplibre-native-ffi-hosted/<tag>/assets/*
   ```

6. Check the upload: download `SHA256SUMS` and the assets into a new empty directory in the scratchpad and run `shasum -a 256 -c SHA256SUMS` there.
7. Do **Switch to a hosted build**.

## After a switch

1. Run the unit tests of `packages/mapigrade` and `packages/flutter_mapigrade` (`flutter test`). With a hosted pin and a stable version in the pubspec, `the package can be released with its FFI pin` fails, as intended; report it, don't fix it.
2. Build the test harness for macOS (`flutter build macos` in `packages/test_harness`), and for Android without the local FFI build (`flutter build apk` with `mapigrade.ffiDir` removed from `packages/test_harness/android/gradle.properties` for that build only, then restored). The Android build output names the hosted tag or the release version.
3. Name the functions of that Android build's library, in `packages/test_harness`:

   ```sh
   dart run mapigrade:android_symbols \
     --library build/app/intermediates/merged_native_libs/release/mergeReleaseNativeLibs/out/lib/arm64-v8a/libmaplibre-native-c.so \
     --output build/libmaplibre-native-c.named.so
   ```

   When it fails, report its message, and stop: don't commit the pin. `docs/ffi-builds.md`, "Names for Android crash reports", states how it works.
4. Show the user `git status` and `git diff --stat`, and commit `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift`, `packages/mapigrade/notices/`, `packages/mapigrade/pubspec.yaml` and `packages/mapigrade/lib/src/texture/web/browser_modules.dart` together when the user asks for a commit.

## Rules

- Never run an npm client for the FFI's packages; the scripts download the archives and check them.
- Never replace or delete a hosted asset, and never move a tag: the lock's checksums and SwiftPM's and Gradle's caches depend on them.
- Ask before every public action: a push, a GitHub prerelease, or a pub.dev publication. The user publishes to pub.dev by hand.
- A stable version of the packages needs a release pin; don't change the version to make the test pass.
