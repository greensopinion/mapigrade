# MapLibre Native FFI builds

This document describes how to change the MapLibre Native FFI build that Mapigrade uses: switch the pin, make a hosted build, or build the FFI locally. Run every command from the repository root.

## Release pins and hosted pins

`packages/mapigrade/maplibre_ffi.lock` pins the MapLibre Native FFI in one of two ways (design D269 of the hosted-ffi-builds change):

- a *release pin* names an upstream FFI release; Android builds take the FFI's runtime AAR from Maven Central, and the browser modules come from the release's npm packages;
- a *hosted pin* names a *hosted build*: the FFI built by us at one commit, with the artifacts that an upstream release at that commit has for Apple platforms and Android, uploaded as the assets of a GitHub prerelease `maplibre-native-ffi-<short commit>` of `greensopinion/mapigrade`. Android builds download its Android archives. A hosted build also has the browser archives `maplibre-native-ffi-web-webgpu.tar.gz` and `maplibre-native-ffi-web-webgl.tar.gz`. With either pin, the package has a map on web (see "Browser modules").

Any version of the packages may have either pin. A hosted pin must state the Android archives; `ffi_pins_test.dart` fails without them. Never replace or delete a hosted asset once a commit or a published package references it: Swift Package Manager and Gradle check the checksums in the lock, so a new build of the same commit gets a new tag (`…-2`, `…-3`). The repository's releases are immutable, so GitHub refuses such a change once the release is published.

## Switch the pin

```sh
scripts/pin_ffi.sh hosted maplibre-native-ffi-<short commit>   # a hosted build
scripts/pin_ffi.sh release v0.202612.0                         # an upstream release
```

The script writes the lock from the release's `SHA256SUMS` (and, for a hosted build, its `ffi-build.json`), writes the xcframework URL and checksum into `Package.swift`, downloads the pinned build's tarballs and `MaplibreNativeC.xcframework.zip` into `third_party/maplibre-native-ffi-release/<version or tag>/`, unpacks the framework there for the native tests, and copies the notices of the tarballs into `packages/mapigrade/notices/`. It doesn't build the FFI, so switching back to an earlier hosted build is as fast as switching to a release. When a step fails, it restores the files it changed. Then:

1. Run the unit tests of both packages.
2. Build the test harness for macOS, and for Android without `mapigrade.ffiDir`, so that the build uses the pinned artifacts.
3. Run the command `android_symbols` for the library of that Android build, as in "Names for Android crash reports". Stop when it fails: don't commit the pin before we know why.
4. If you keep a local build ("Local builds"), run `scripts/build_maplibre_ffi.sh` to rebuild it at the new commit.
5. Commit `packages/mapigrade/maplibre_ffi.lock`, `packages/mapigrade/darwin/mapigrade/Package.swift`, `packages/mapigrade/notices/`, `packages/mapigrade/pubspec.yaml` and `packages/mapigrade/lib/src/texture/web/browser_modules.dart` together. The script writes the last two with `scripts/fetch_web_ffi.sh`.

## Checks of the npm packages

MapLibre publishes the browser modules of each FFI release as the npm packages `@maplibre/native-ffi`, `@maplibre/native-ffi-runtime-webgl` and `@maplibre/native-ffi-runtime-webgpu`. Our scripts download the package archives with `curl` and never run an npm client or code of the packages. Before `scripts/pin_ffi.sh release` changes a file, `scripts/check_ffi_npm_packages.py` checks for each package (design D480 of the adopt-ffi-0-202612-3 change) that:

1. the npm registry has it at the release's version;
2. the archive has the registry's SHA-512 hash;
3. its provenance names the repository `maplibre/maplibre-native-ffi`, the release's tag and the release's commit; `gh attestation verify` checks this;
4. it has no install scripts and no dependencies, and its peer dependencies are only the FFI's runtime packages;
5. the registry published it at least 21 days ago.

When a check fails, the script names the package and changes nothing. The pin script writes the hashes into `MAPLIBRE_FFI_NPM_INTEGRITY` in the lock, and `scripts/fetch_web_ffi.sh` compares each download with them.

The 21 days give others time to find a compromised package. The checks don't detect malicious code in the upstream source or in a Rust crate that it uses. The option `--accept-npm-age <version>` skips the age check, and only for the version that it names:

```sh
scripts/pin_ffi.sh release v0.202612.3 --accept-npm-age 0.202612.3
```

We used the option twice, each time for a version that was younger than 21 days when we pinned it:

- 0.202612.3. We accepted it after we had examined its three packages: their hashes, provenance, scripts, dependencies, JavaScript and the checksums of the Rust crates of the web build. Without it, 1.1.0 would have had to wait or to have no map on web.
- 0.202612.5, on the day the registry published it. We examined its packages in the same way and compared them with those of 0.202612.3: the web build has the same Rust crates with the same checksums, the only added notice is that of the crate `hashlink`, and the JavaScript changes are generated code with no new use of network APIs or `eval`. We took it for fixes that apps observe, among them slow map loads on Android on networks with broken IPv6.

The exceptions apply to no other version. For a later version, wait until it is 21 days old, or ask the maintainer.

## Names for Android crash reports

The Android library of every FFI build is stripped, so crash reports show no names for its functions. `packages/mapigrade/bin/android_symbols.dart` writes a *named copy* of the `arm64-v8a` library: the library with a symbol table, for `llvm-symbolizer` and other ELF tools. The [README](../packages/mapigrade/README.md#android-crash-reports) of `mapigrade` describes its use in an application. For the test harness, after `flutter build apk`:

```sh
cd packages/test_harness
dart run mapigrade:android_symbols \
  --library build/app/intermediates/merged_native_libs/release/mergeReleaseNativeLibs/out/lib/arm64-v8a/libmaplibre-native-c.so \
  --output build/libmaplibre-native-c.named.so
```

The command downloads the package `maplibre-native-c-android-arm64.tar.gz` of the pinned build, and compares the loaded segments of the library in it with those of the application's library. It accepts the library from an APK too, which Gradle strips again: that changes only the file's section tables. For a library of another FFI build, pass that build's package with `--archive`:

```sh
dart run mapigrade:android_symbols --library <libmaplibre-native-c.so> --output <file> \
  --archive third_party/maplibre-native-ffi-release/<version or tag>/maplibre-native-c-android-arm64.tar.gz
```

The names come from the package's static archive, which has the same compiled functions as the library, with their names (design D497 and D498 of the name-android-ffi-frames change):

1. `.eh_frame_hdr` and `.eh_frame` of the library give the address and the size of each function.
2. The command compares the code of each function with the functions of the same size in the static archive. It ignores the instructions that have a relocation, because the linker changes them.
3. A function that matches one function of the static archive gets that function's name. Where several functions have the same code, the command uses the order of the functions, which the linker keeps.
4. Exported functions get their names from `.dynsym`.

A function that this doesn't identify gets the symbol `unknown_<address>`. The command fails when it names less than 95% of the code. It named 98.2% for `maplibre-native-ffi-6d1a5ed-2` and 98.5% for v0.202612.3. A lower share can mean that the FFI's build makes the static archive in another way than before, for example without the names of local functions.

## Notices

Commit `packages/mapigrade/notices/` with every change to `packages/mapigrade/maplibre_ffi.lock`, so that the review of an FFI update shows its changes to the notices. The package's test `test/notices/ffi_notices_test.dart` fails when the committed notices differ from those of the fetched tarballs of the pinned build. A notice that the Apple and the Android presets have with the same content is in `notices/common/`; otherwise the Apple presets' copy is in `notices/darwin/`, which only macOS and iOS builds contain, and the Android presets' copy in `notices/android/`, which only Android builds contain. When the presets of one family have different versions of a notice, such as `rust.md`, whose crates Cargo resolves per target, `scripts/copy_ffi_notices.sh` writes their merge with `scripts/merge_notices.py` (design D278). The script copies an HTML notice, such as `rust-std.html`, as its text in a `.txt` file, which `scripts/html_notice_to_text.py` writes, so that the license page shows no markup. The script copies every notice file of the tarballs, and the package lists the notice files that an app's build contains, so a release that adds or removes a notice file needs no change to the code or the tests. Review such a change in the diff of `notices/`: check that a removed notice's component is gone from the release's libraries, and what an added notice covers. To give a new notice's entry a name other than its file name, add the file to `noticeNames` in `lib/src/notices/third_party_notices.dart`.

## Make a hosted build

1. Set `MAPLIBRE_FFI_REPO` and `MAPLIBRE_FFI_COMMIT` in the lock. To build an mln-rs commit that the FFI commit doesn't record, first make a commit on `greensopinion/maplibre-native-ffi` that contains the FFI commit with its `third_party/mln-rs` submodule at that mln-rs commit (design D276), and set those two values to it.
2. Run `scripts/build_hosted_ffi.sh`. It checks out the commit, builds and packages the presets of the FFI's xcframework and Android runtime with the FFI's own tasks, checks every library with `scripts/check_ffi_artifacts.sh` (exports, dependencies, `libicucore` imports, 16 KB alignment), and writes the assets and release notes into `third_party/maplibre-native-ffi-hosted/<tag>/`. It writes nothing when a check fails. A full build takes about 40 minutes on an M-series Mac, and needs the tvOS and visionOS platforms installed in Xcode, and Homebrew's `vulkan-loader` and `molten-vk` for the macOS presets' Vulkan backend, which the FFI's `.config/mise.macos.toml` lists.
3. Create the prerelease and upload the assets:

   ```sh
   gh release create <tag> --repo greensopinion/mapigrade --prerelease \
     --title <tag> --notes-file third_party/maplibre-native-ffi-hosted/<tag>/release-notes.md \
     third_party/maplibre-native-ffi-hosted/<tag>/assets/*
   ```

4. Pin it, as in "Switch the pin".

We haven't run `scripts/build_hosted_ffi.sh` for an FFI commit with the API of 0.202612.3 or later. Expect to update the script before the next hosted build: the upstream package tasks that it runs may have changed, as may the files of the browser modules.

The script also builds the browser presets `web-wasm32-webgpu` and `web-wasm32-webgl`, bundles the FFI's TypeScript binding into `binding.js` with `deno bundle`, and writes one browser archive per backend with the wasm modules, the bundle and their notices. Apple's clang can't build the browser presets: install Homebrew's `llvm`, which the script uses unless `CC_wasm32_unknown_unknown` and `AR_wasm32_unknown_unknown` are set. To test the browser archives before the upload, run `scripts/fetch_web_ffi.sh --from third_party/maplibre-native-ffi-hosted/<tag>/assets`.

## Browser modules

On web, the package loads the browser modules of its pin from its Flutter assets in `packages/mapigrade/assets/web/` (design D452 of the add-web-map change). Git ignores that directory; `flutter pub publish` includes it. `scripts/fetch_web_ffi.sh`, which `scripts/pin_ffi.sh` runs, fills it:

- with a hosted pin, it downloads the two browser archives into `third_party/maplibre-native-ffi-release/<tag>/`, checks them against `SHA256SUMS`, unpacks them into `assets/web/webgpu/` and `assets/web/webgl/`, and writes their notices into `assets/web/licenses/`, merged with `scripts/merge_notices.py` where the backends' versions differ, and an HTML notice as its text, as `scripts/copy_ffi_notices.sh` writes it;
- with a release pin, it downloads the release's npm packages into `third_party/maplibre-native-ffi-release/<version>/`, checks them against `MAPLIBRE_FFI_NPM_INTEGRITY`, and writes the same files and notices from them (design D481 of the adopt-ffi-0-202612-3 change). The binding's entry module is `binding.js` with either pin;
- with a hosted build without browser archives, it removes `assets/web/`, and `Mapigrade.isSupported` is false on web.

It also writes the web-only asset entries between the `BEGIN browser modules` and `END browser modules` lines of `packages/mapigrade/pubspec.yaml`, and `browserModulesBundled` in `lib/src/texture/web/browser_modules.dart`. It fails, and leaves `assets/web/` unchanged, when an archive doesn't match its checksum or the backends' versions of a notice file don't merge.

In a fresh clone, run it once before you build or test for web:

```sh
scripts/fetch_web_ffi.sh
cd packages/mapigrade
flutter test --platform chrome test/web test/map
```

The tests in `test/web/` load the modules through the link `test/web/modules`, which points to `assets/web/`.

## Local builds

The package and the repository's apps use the pinned build, so they build without a local FFI build. A local build is optional: build one to test an FFI commit that has no release or hosted build, after setting `MAPLIBRE_FFI_COMMIT` in the lock file. While it exists, the apps of the repository use it in place of the pinned build on every platform; delete `third_party/maplibre-native-ffi/` and the manifest cache (below) to use the pinned build again.

```sh
scripts/build_maplibre_ffi.sh                  # all presets, about 10 minutes
scripts/build_maplibre_ffi.sh ios-arm64        # one preset
```

`scripts/build_maplibre_ffi.sh` builds the FFI at the commit and presets pinned in `packages/mapigrade/maplibre_ffi.lock`: the Apple presets in `MAPLIBRE_FFI_PRESETS` and the Android presets in `MAPLIBRE_FFI_ANDROID_PRESETS`. A preset name as argument builds only that preset; an unknown name fails with the list of known ones.

The script:

1. clones the repository in `MAPLIBRE_FFI_REPO` into `third_party/maplibre-native-ffi-src/` and checks out the pinned commit;
2. trusts the checkout's mise configuration and runs `mise bootstrap --yes --only tools`, which installs the tools that the FFI pins, including Rust and its targets, CMake and Ninja. It leaves out the rest of the FFI's bootstrap, which installs Homebrew packages for bindings that this build doesn't use;
3. for each preset, runs the FFI's `mise run build <preset>` (`mise -E android run build <preset>` for an Android preset), which syncs the FFI's submodules, compiles mln-rs with Cargo and installs the library, and copies the install tree into `third_party/maplibre-native-ffi/<preset>/`;
4. combines the `Frameworks/MaplibreNativeC.framework` that the install of each Apple preset creates into `MaplibreNativeC.xcframework` for the Flutter plugin; Android presets are not part of it. An xcframework has one slice per platform, so the script first combines the `macos-arm64` and `macos-x64` frameworks with `lipo` into one universal framework, which release macOS builds need, because they build for arm64 and x86_64;
5. deletes Swift Package Manager's manifest cache, `~/Library/Caches/org.swift.swiftpm/manifests/manifest.db*`.

`darwin/mapigrade/Package.swift` uses `MaplibreNativeC.xcframework` when the symlink `Frameworks/MaplibreNativeC.xcframework` resolves, and otherwise downloads the xcframework zip that `packages/mapigrade/maplibre_ffi.lock` names. Swift Package Manager caches its choice by the manifest's contents, so after you remove or rename `third_party/maplibre-native-ffi/MaplibreNativeC.xcframework`, delete `~/Library/Caches/org.swift.swiftpm/manifests/manifest.db*` before the next build. Otherwise the build fails with "does not contain a binary artifact". After you change the zip's URL or checksum in the lock file, run `scripts/update_ffi_pins.sh`, which writes them into `Package.swift`.

Output in `third_party/maplibre-native-ffi/` (gitignored):

- `<preset>/lib/libmaplibre-native-c.dylib`, `<preset>/include/maplibre_native_c.h` and `<preset>/share/maplibre-native-c/` (the FFI license and third-party notices)
- `android-arm64/lib/libmaplibre-native-c.so`, with the same `include/` and `share/maplibre-native-c/` as the Apple presets; the plugin's Gradle build links it and packages it in the APK
- `MaplibreNativeC.xcframework` with three slices: `macos-arm64_x86_64`, `ios-arm64` and `ios-arm64-simulator`

Measured on an Apple M2 Max, macOS 26.6.2, Xcode 26.6, from an empty `third_party/` (2026-11-27): the four presets took about 10 minutes, including the clone and the tool installation. Configure and build: `macos-arm64` 159 s, `ios-arm64` 131 s, `ios-simulator-arm64` 137 s, `android-arm64` 160 s. `libmaplibre-native-c.dylib` is about 13 MB per Apple preset, and `libmaplibre-native-c.so` 15 MB. The `macos-x64` preset, added later, wasn't part of that measurement.
