## Context

See proposal.md for the motivation. The current state:

- `maplibre_ffi.lock` pins FFI commit `b8074e8` with an empty `MAPLIBRE_FFI_VERSION`, and names the xcframework of the hosted prerelease `maplibre-native-ffi-b8074e8` of `greensopinion/mapigrade` (D251, D252 of `apple-only-beta-release`). `0.2.0-beta.1` is published from `release/0.2.0-beta`, without Android (D253).
- `android/build.gradle.kts` has a release mode, which uses the runtime AAR from Maven Central, and a local mode, which uses the Gradle property `mapigrade.ffiDir`. With neither a release nor `mapigrade.ffiDir`, it fails, so an application with a path dependency on `mapigrade`, such as the Epic Ride Weather app, doesn't build for Android.
- `scripts/build_maplibre_ffi.sh` checks out `MAPLIBRE_FFI_COMMIT` in `third_party/maplibre-native-ffi-src`, whose `origin` is `maplibre/maplibre-native-ffi`, and runs the FFI's `mise run build <preset>`. That task checks out the `third_party/mln-rs` submodule at the commit that the FFI commit records, and builds mln-rs with Cargo. `BUILD_INFO` records the FFI commit and the preset.
- `fetch_ffi_release.sh` downloads a release's tarballs and checks them against `SHA256SUMS`. `copy_ffi_notices.sh` copies the notices from those tarballs, or from the local build when the lock names no release (D219).
- The FFI's Android library sends HTTP through `HttpURLConnection` over JNI, so the APK needs only `libmaplibre-native-c.so` from the FFI (docs/packaging.md).
- The local `b8074e8` builds export 211 `mln_*` functions on `android-arm64` and `ios-arm64`. The Android library depends on `libandroid`, `libdl`, `libm` and `libc` only, and is stripped with 16 KB-aligned segments. The iOS slice imports nothing from `libicucore`. FFI main (`0023712`) records mln-rs `1be00f9`. mln-rs main (`34f4215`) adds #1181, which removes the `libicucore` imports that App Store Connect refuses.

## Goals / Non-Goals

**Goals:**
- Run one command to change the pin in either direction, with no FFI build when the target already exists.
- Build an application with a path dependency on `mapigrade` for the App Store and Google Play with any hosted pin, without Gradle properties or a local FFI build.
- Detect a hosted build that would fail at link time, at run time or in store review before its assets are uploaded, because assets can't be replaced afterwards.

**Non-Goals:**
- Building hosted builds in CI. The FFI's release workflow uses runners that a fork doesn't have, and we build on the Mac, as for the current hosted xcframework.
- Publishing the FFI's Dart package or the Android AAR anywhere. `mapigrade` doesn't use the Dart package.
- Changing FFI or mln-rs source. The skills stop when a fork commit doesn't build.
- Building the FFI's presets for platforms that `mapigrade` doesn't use (Linux, Windows, web and others), and its packages for other languages.
- Signing the xcframework with upstream's Apple certificate, which we don't have.
- Reproducible archives. A rebuild gets a new tag.

## Decisions

### D269. The lock states the kind of pin

The lock gets `MAPLIBRE_FFI_PIN`, which is `release` or `hosted`. Its keys:

| Key | Release pin | Hosted pin |
|---|---|---|
| `MAPLIBRE_FFI_VERSION` | the release version | empty |
| `MAPLIBRE_FFI_HOSTED_TAG` | empty | `maplibre-native-ffi-<short commit>` |
| `MAPLIBRE_FFI_REPO`, `MAPLIBRE_FFI_COMMIT` | upstream, the release's `gitSha` | the repository and commit of `ffi-build.json` |
| `MAPLIBRE_MLN_RS_COMMIT` | the mln-rs commit that `MAPLIBRE_FFI_COMMIT` records | from `ffi-build.json` |
| `MAPLIBRE_FFI_XCFRAMEWORK_URL`, `_CHECKSUM` | the release's | the hosted build's |
| `MAPLIBRE_FFI_ANDROID_CHECKSUMS` | empty | `<preset>:<sha256>` for each Android archive, space-separated |
| `MAPLIBRE_FFI_ASSETS_URL` | `https://github.com/maplibre/maplibre-native-ffi/releases/download/<tag>` | `https://github.com/greensopinion/mapigrade/releases/download/<tag>` |
| `MAPLIBRE_FFI_PINNED_PRESETS` | the release's presets whose libraries applications contain: the tarballs of the Apple and Android presets that the release's xcframework and runtime AAR are made from | the Apple and Android presets of `ffi-build.json` |
| `MAPLIBRE_FFI_PRESETS`, `MAPLIBRE_FFI_ANDROID_PRESETS` | the presets that local builds install by default, which a developer sets | same |

`MAPLIBRE_FFI_PINNED_PRESETS` is the list that `fetch_ffi_release.sh` downloads and `copy_ffi_notices.sh` reads the notices of, for both kinds of pin. For a release, `pin_ffi.sh` takes it from the release's `SHA256SUMS`: every `maplibre-native-c-<preset>.tar.gz` whose preset starts with `macos-`, `ios-`, `tvos-`, `visionos-` or `android-`, and that either has no backend suffix or has the suffix `-metal` (Apple) or `-egl` (Android), which are the backends of the xcframework and the runtime AAR. Local builds keep their own two keys, because a developer builds only the presets of the devices at hand.

An Android archive's URL is `$MAPLIBRE_FFI_ASSETS_URL/maplibre-native-c-<preset>.tar.gz`. Only `pin_ffi.sh` writes these keys, except `MAPLIBRE_FFI_REPO` and `MAPLIBRE_FFI_COMMIT`, which a developer sets before a hosted build (D273).

Alternative: infer the kind from which keys are empty. With an explicit key, a test can name the inconsistent value, and Gradle and the scripts branch on one value.

### D270. A hosted build has the layout of an upstream release

The tag is `maplibre-native-ffi-<short FFI commit>`. A rebuild of the same commit appends `-2`, `-3` and so on. The short commit identifies the mln-rs commit too, because a fork commit records the submodule. The assets are those of the `package-distribution` requirement "Hosted FFI build":

- The presets are those that the FFI's preset plan at the pinned commit names for the xcframework and for the Android runtime: `python3 -m tools.ci.plan --package-inputs apple-xcframework` and `--package-inputs android-multi`, which the FFI's release workflow also uses. At `b8074e8` the Apple list is `macos-arm64`, `macos-x64`, `ios-arm64`, `ios-simulator-arm64`, `ios-maccatalyst-arm64`, `tvos-arm64`, `visionos-arm64`, `tvos-simulator-arm64` and `visionos-simulator-arm64`.
- Each tarball is the FFI's own package of the preset: `mise run build <preset>`, then `mise run archive-native <preset>`, which runs CPack and writes `build/packages/native/dist/maplibre-native-c-<preset>.tar.gz` with the top-level directory `maplibre-native-c-<preset>/`, the layout that `copy_ffi_notices.sh` expects (task 1.4). CPack strips the Apple binaries into dSYMs.
- The xcframework zip is the FFI's own `mise run package-xcframework build/packages/native/dist`. It combines `macos-arm64` and `macos-x64` with `lipo`, includes the dSYMs, and checks every slice. The script then signs each framework of the xcframework ad hoc (`codesign --force --sign -`), as `build_maplibre_ffi.sh` does, because an iPhone refuses to install an application that embeds a framework whose signature has another identifier than the bundle's; upstream signs with its Apple certificate instead.
- `<preset>` is the name of the preset at the pinned commit. Upstream releases also name their tarballs after their commit's presets. v0.202611.0 has presets with a backend suffix, such as `android-arm64-egl`, and FFI main (`0023712`) and `b8074e8` have presets without one, such as `android-arm64`.
- `ffi-build.json` contains `tag`, `repository`, `commit`, `mlnRsCommit`, `applePresets`, `androidPresets` and `builtAt`. `SHA256SUMS` covers it too.
- The release notes go next to the assets, not among them, in `third_party/maplibre-native-ffi-hosted/<tag>/release-notes.md`.

Because the names equal an upstream release's, `fetch_ffi_release.sh` and `copy_ffi_notices.sh` take a base URL and a tag, and otherwise treat both kinds of pin the same way.

`copy_ffi_notices.sh` drops its fallback to the local build (D219). Each lock that a commit records now names published tarballs. Between setting `MAPLIBRE_FFI_COMMIT` and running `pin_ffi.sh`, the notices stay those of the previous pin, and that state isn't committed.

Alternative: one Android archive with every ABI. Per-preset tarballs match upstream, so a test or script that reads tarballs works for both kinds of pin.

### D271. `build_hosted_ffi.sh` checks the artifacts before it writes the assets

The script checks out the pinned commit as `build_maplibre_ffi.sh` does (D275), builds and packages the presets of D270 in the FFI's source checkout, unpacks each tarball into a work directory, runs the checks on each unpacked tarball, and only then writes the zip, the tarballs, `SHA256SUMS`, `ffi-build.json` and the release notes into the output directory. The checks:

- **Exports.** `clang -Xclang -ast-dump=json -fsyntax-only` on `maplibre_native_c.h` of the preset's install lists each function declaration from the FFI's headers. Each must be a defined global in `llvm-nm -D --defined-only` on Android, or in `nm -gU` on each Apple slice.
  - Alternative: a grep for `mln_*(`. It matched 236 names against 211 exports at `b8074e8`, because it also matches typedefs.
- **Android dependencies.** Each `DT_NEEDED` entry from `llvm-readelf -d` must be in a list of NDK system libraries: `libc`, `libm`, `libdl`, `liblog`, `libandroid`, `libEGL`, `libGLESv2`, `libGLESv3` and `libvulkan`. `libc++_shared.so` isn't on the list, because the APK wouldn't contain it.
- **Apple imports.** Every library that `otool -L` lists must be under `/System/Library/` or `/usr/lib/`. No symbol in `nm -um` may come from `libicucore`, which repeats mln-rs's CI check from #1183.
- **Android layout.** The library has no `.symtab` section, and for a 64-bit library (`Class: ELF64` in `llvm-readelf -h`) every `LOAD` segment in `llvm-readelf -lW` has an alignment of at least `0x4000`. 16 KB pages exist only on 64-bit Android, and the FFI builds `android-arm` and `android-x86` with 4 KB alignment, as the libraries of its releases have.

The script writes the assets only after every check passes.

### D272. Gradle's hosted mode downloads into a cache keyed by checksum

In `android/build.gradle.kts`, `mapigrade.ffiDir` keeps precedence. Without it, `MAPLIBRE_FFI_PIN` selects the mode: `release` uses the AAR as now, and `hosted` uses the hosted mode.

In the hosted mode, at configuration time, for each preset in `MAPLIBRE_FFI_ANDROID_CHECKSUMS`:

1. Gradle downloads the archive into `<Gradle user home>/caches/mapigrade-ffi/<sha256>/`, unless that directory already has the unpacked archive.
2. It checks the SHA-256 before it unpacks. On a mismatch, it deletes the file and fails with the URL and both checksums.
3. It unpacks the archive there.

The presets `android-arm`, `android-arm64`, `android-x86` and `android-x64` give the ABIs `armeabi-v7a`, `arm64-v8a`, `x86` and `x86_64`. The mode then sets the local-mode inputs (the directory per ABI) to these directories, so CMake, `jniLibs` and the ABI filter work as in local mode. The build output states `MapLibre Native FFI hosted build <tag>`.

- **Configuration time:** CMake's arguments need the header and library paths when the variant is configured, and local mode already resolves them then. A download task would need ordering against the `configureCMake*` tasks for every variant.
- **Cache location:** a cache keyed by the checksum is shared by every application on the machine, stays valid across `flutter clean`, and allows offline builds after the first download.
- **Hosted pin without Android archives:** with `MAPLIBRE_FFI_PIN=hosted` and empty `MAPLIBRE_FFI_ANDROID_CHECKSUMS`, Flutter never configures the Gradle project, because the pubspec doesn't declare Android (D274).

Alternative: a Maven or Ivy repository at the release URL. Gradle resolves a plugin's external dependencies with the application project's repositories, so every application would have to declare it.

### D273. Making a hosted build and switching the pin

To make a hosted build, a developer (or the `maplibre-ffi-pin` skill):

1. Sets `MAPLIBRE_FFI_REPO` and `MAPLIBRE_FFI_COMMIT`. When the commit needs another mln-rs, the `maplibre-ffi-fork` skill first creates the fork commit (D276).
2. Runs `build_hosted_ffi.sh`.
3. Asks you to create the prerelease from the release notes and upload the output directory.
4. Runs `pin_ffi.sh hosted <tag>`.

`pin_ffi.sh release <tag>` and `pin_ffi.sh hosted <tag>` work as follows:

1. Download `SHA256SUMS` and, for a hosted build, `ffi-build.json` into a temporary directory.
2. For a release, read the release's `gitSha` from `artifact.json` of a tarball, and read the mln-rs commit from the GitHub API's contents of `third_party/mln-rs` at that commit.
3. Write the new lock to a temporary file.
4. Run `fetch_ffi_release.sh` and check every tarball and the zip against `SHA256SUMS`.
5. Only then replace the lock, and run `update_ffi_pins.sh` and `copy_ffi_notices.sh`.

A failure before step 5 changes no file. The script prints the files to commit and doesn't commit them.

The checksums come from `SHA256SUMS` at the time of the switch, and the lock fixes them from then on. Both release kinds come from repositories that we trust.

### D274. Rules of `ffi_pins_test.dart`

These rules replace D252's:

- With `release`: as before D252. `MAPLIBRE_FFI_HOSTED_TAG` and `MAPLIBRE_FFI_ANDROID_CHECKSUMS` are empty.
- With `hosted`:
  - the version has a prerelease suffix;
  - `MAPLIBRE_FFI_ASSETS_URL` and the xcframework URL are under `github.com/greensopinion/mapigrade/releases/download/<MAPLIBRE_FFI_HOSTED_TAG>/`;
  - each Android preset of `MAPLIBRE_FFI_PINNED_PRESETS` has one checksum in `MAPLIBRE_FFI_ANDROID_CHECKSUMS`, and no other preset has one;
  - the pubspec declares `android` if and only if `MAPLIBRE_FFI_ANDROID_CHECKSUMS` isn't empty.

The test fails on a branch with a hosted pin and a stable version, as it does on `mapigrade-map` today. We accept that red test while the app uses a hosted pin, because it prevents publishing a stable version with a hosted pin. `release/0.2.0-beta` stays as published. Its lock has no `MAPLIBRE_FFI_PIN`, and we don't publish from it again.

`consumer_build.sh` expects the APK libraries for the ABIs that the pin provides (the spec's "Application build from the published archive").

### D275. `build_maplibre_ffi.sh` builds fork commits and records mln-rs

- The script fetches `MAPLIBRE_FFI_COMMIT` from the URL `MAPLIBRE_FFI_REPO`, not from `origin`, and fails when the fetch fails (no `|| true`).
- After the first preset's build, it compares `git -C third_party/mln-rs rev-parse HEAD` with `git ls-tree <commit> third_party/mln-rs`, and with `MAPLIBRE_MLN_RS_COMMIT` when the lock states it. It fails on a difference.
- `BUILD_INFO` becomes `<FFI commit> <preset> <mln-rs commit>`. The script's own up-to-date check and `package_xcframework.sh --local` compare the first two fields.

Alternative: a second file for the mln-rs commit. One file keeps the build's identity in one place.

### D276. Fork commits

The `maplibre-ffi-fork` skill makes a fork commit:

1. In an FFI checkout that has a remote for `greensopinion/maplibre-native-ffi`, it fetches the FFI commit from `origin` and creates the branch `ffi-<short FFI commit>-mln-rs-<short mln-rs commit>` from it.
2. It sets the submodule to the mln-rs commit. When that commit isn't an ancestor of `maplibre/mln-rs` main, that is, when `gh api repos/maplibre/mln-rs/compare/main...<commit>` reports a status other than `behind` or `identical`, it sets the submodule's URL in `.gitmodules` to `https://github.com/greensopinion/mln-rs`. GitHub also serves such a commit through the upstream URL, because forks share one object network (task 1.2), but that only holds while the fork exists and isn't documented as a guarantee, so the fork URL states where the commit comes from.
3. It runs `mise run sync-c-headers`, and commits the submodule, `.gitmodules` and `include/` together.
4. It builds one preset with `mise run build`. On failure, it stops and reports.
5. It asks before it runs `git push fork <branch>`.

A pushed branch that a lock references is never force-pushed, rebased or deleted, because `build_maplibre_ffi.sh` fetches the commit by its hash. A newer FFI or mln-rs gets a new branch.

The FFI's `tools/deps/sync-submodules` runs `git submodule sync` and then `git submodule update --depth 1`, so it checks out the submodule from the URL that `.gitmodules` states (task 1.2).

### D277. Two skills

`.claude/skills/maplibre-ffi-fork/SKILL.md` and `.claude/skills/maplibre-ffi-pin/SKILL.md` hold the procedures of D276, and of D273 and the commit and test steps. Both refer to `docs/releasing.md` and `docs/packaging.md` for the reasons, so that each fact stays in one place. `maplibre-ffi-pin` names `maplibre-ffi-fork` as its first step for a new hosted build, instead of repeating it.

Each skill lists the public actions it may take: the fork push, the GitHub prerelease, and a pub.dev publication. Each asks before every such action. `docs/releasing.md` gets a section "Hosted FFI builds" that replaces "Prerelease without an FFI release".

After a switch, `maplibre-ffi-pin` runs:

- the unit tests of `mapigrade` and `flutter_mapigrade`;
- a macOS build of the test harness from the pin;
- an Android build of the test harness without `mapigrade.ffiDir`, which needs the property to be absent for that command.

### D278. Merging the presets' notices

`copy_ffi_notices.sh` collects each notice file per platform family, as before (D227). When the presets of a family have different bytes for a notice file, it merges them as the `third-party-notices` requirement "Notices equal to the FFI build" defines; `scripts/merge_notices.py` does the merge, and the notices test calls it to compute the expected copy. For `rust.md` of `b8074e8`, the Android copies differ only in the `Used by: ` lines of the sections, because Cargo resolves the crates per target (task 1.4 and the `android-x64` build). `rust.md` has several sections with one heading, such as 27 for `Apache License 2.0 (Apache-2.0)`, and even sections with the same heading and license text for separate crates, so the merge identifies a section by its heading, its license text and its occurrence. Some license texts have CRLF line ends, which the merge keeps.

- A merge lists a crate on every platform of the family, also on an ABI whose library doesn't contain it. Listing a notice that doesn't apply is harmless; leaving out one that applies isn't.
- Alternative: a notice file per ABI, under `notices/android-<abi>/`, and a license registry that chooses the ABI at run time. It shows exact notices, at the cost of a registry change, and the copies would repeat each license text four times.
- Alternative: read notices only from `android-arm64`, as release pins did. Applications then ship libraries whose notices `mapigrade` doesn't contain.

## Risks / Trade-offs

- **[GitHub or the asset is unavailable when Gradle first configures]** → The build fails with the URL. After the first download, the cache keyed by checksum is enough, as SwiftPM's cache is for the xcframework.
- **[The Mac lacks an SDK or Rust target that a preset needs, such as tvOS or visionOS]** → `build_hosted_ffi.sh` fails at that preset before it writes an asset; install the platform in Xcode, which the FFI's `mise run build` names.
- **[An ad hoc signature on the xcframework]** → Xcode accepts unsigned and ad hoc signed xcframeworks; App Store Connect checks the application's signature, which Xcode applies when it embeds the framework.
- **[A pinned fork commit becomes unreachable]** → Never force-push or delete a referenced branch (D276). The hosted assets still build applications without the source.
- **[The export check's header parse misses a declaration form]** → The linker of an application build still fails on a missing symbol. The check moves that failure before the upload, which matters because assets are immutable.
- **[The dependency allow-lists are too strict for a later FFI]** → The script fails and names the library. We extend the list in the change that needs it, after checking that the APK or the OS provides the library.
- **[Applications depend on FFI builds that MapLibre didn't publish]** → The release notes state the commits and that the build isn't an official MapLibre release. A stable pub.dev version can't have a hosted pin.
- **[An unpacked cache directory is modified]** → Gradle checks the archive before it unpacks, not the unpacked files. Deleting `caches/mapigrade-ffi/` makes the next build download and check again.

## Migration Plan

1. Archive `apple-only-beta-release`, so that this change's deltas apply to its spec text.
2. Implement the scripts, the Gradle mode and the tests on `mapigrade-map`.
3. Create the fork commit for FFI main and mln-rs main, make the first hosted build, and pin it.
4. Build the Epic Ride Weather app for both stores from the pin.

To return to the current state, revert the commits of step 2 and later. `maplibre-native-ffi-b8074e8` has neither `ffi-build.json` nor tarballs, so `pin_ffi.sh` can't pin it, and we don't add them.

## Open Questions

- Whether App Store Connect accepts the first hosted build's iOS application. The `libicucore` check covers the refusal we know of. The first submission of the app shows whether there are others.
