# package-distribution Specification

## Purpose

Defines what the published `flutter_mapigrade` package contains, where an application's build gets the MapLibre Native FFI libraries from, how one FFI release version applies to every platform, and how the repository checks that an application builds from the published archive alone.

## Requirements

### Requirement: Published archive contents
The archive that `flutter pub publish` creates for either package SHALL NOT contain a MapLibre Native FFI library, framework or xcframework for macOS, iOS or Android. `mapigrade`'s archive SHALL contain the browser modules that the requirement "Browser modules of the pinned build" describes, and no other FFI build. `flutter_mapigrade`'s archive SHALL contain no native code, no platform directories and no build hook. Every file that an application's build of `mapigrade` reads SHALL be in `mapigrade`'s archive or SHALL be a download that the requirement "Native libraries from the pinned release" names. Each package's pubspec SHALL name the repository and the issue tracker, and SHALL NOT prevent publishing. A dry run of `flutter pub publish` from a clean checkout SHALL report no warnings for either package.

#### Scenario: Dry run
- **WHEN** a developer runs `flutter pub publish --dry-run` in each package directory of a clean checkout
- **THEN** each command reports no warnings, and the file lists it prints contain no file with the extension `.so`, `.a`, `.dylib`, `.framework` or `.xcframework`, and only `mapigrade`'s list contains files under `assets/web/`

#### Scenario: flutter_mapigrade without native code
- **WHEN** a developer runs `flutter pub publish --dry-run` in `packages/flutter_mapigrade`
- **THEN** the file list contains no file under `android/`, `darwin/`, `ios/`, `macos/`, `src/` or `hook/`

#### Scenario: Dry run with a local FFI build
- **WHEN** the checkout also contains a local FFI build that the repository's builds use
- **THEN** the file lists of the dry runs are the same as in a checkout without it

### Requirement: Native libraries from the pinned release
`mapigrade` SHALL pin the MapLibre Native FFI in one of two ways:

- A *release pin* states the version of an upstream FFI release.
- A *hosted pin* states a hosted build, as the requirement "Hosted FFI build" defines it.

The *pinned build* is the release or the hosted build that `mapigrade` pins. An application's build of `mapigrade` SHALL get the FFI libraries for Android, iOS and macOS from the pinned build's published artifacts and from no other source.

- With a release pin, the Android build SHALL get the libraries for `arm64-v8a`, `armeabi-v7a` and `x86_64` from Maven Central.
- With a hosted pin, `mapigrade` SHALL state, for each Android preset of the hosted build, the URL and the SHA-256 checksum of its Android archive. The Android build SHALL download each Android archive and check it against its checksum, and SHALL contain the libraries for the ABIs of those presets. A hosted pin MAY state no Android archives.
- On iOS and macOS the build SHALL download one archive of the framework from a URL that `mapigrade` states, and SHALL check it against a SHA-256 checksum that `mapigrade` states.

The FFI headers, the FFI library that the plugin links against and the notice files in `mapigrade` SHALL come from the pinned build. With a hosted pin, `mapigrade` SHALL declare Android as a plugin platform if and only if it states Android archives. A version without a prerelease suffix SHALL NOT be published with a hosted pin, with one exception: a 1.0.x version MAY be published with the hosted pin of the build `maplibre-native-ffi-6d1a5ed-2`.

#### Scenario: Checksum mismatch
- **WHEN** the framework archive that the build downloads doesn't match the checksum in `mapigrade`
- **THEN** the build of the iOS or macOS application fails with an error that names the archive, and the application isn't built

#### Scenario: Android archive checksum mismatch
- **WHEN** `mapigrade` has a hosted pin, and an Android archive that the build downloads doesn't match its checksum in `mapigrade`
- **THEN** the Android build fails with an error that names the archive's URL, the expected checksum and the actual checksum, and the application isn't built

#### Scenario: Pins disagree
- **WHEN** the release version, the framework URL or the checksum that one platform's build uses differs from the version or the values that `mapigrade` states for it
- **THEN** a unit test of `mapigrade` fails and names the value that differs

#### Scenario: Stable version without an FFI release
- **WHEN** the packages' version has no prerelease suffix, and `mapigrade` has a hosted pin, and the version isn't a 1.0.x version or the hosted build isn't `maplibre-native-ffi-6d1a5ed-2`
- **THEN** a unit test of `mapigrade` fails and states that a stable version needs a release pin

#### Scenario: Version 1.0.x with its hosted build
- **WHEN** the packages' version is a 1.0.x version, and `mapigrade` has a hosted pin of the build `maplibre-native-ffi-6d1a5ed-2` that otherwise meets this requirement
- **THEN** the unit tests of `mapigrade` pass

#### Scenario: Version 1.0.x with another hosted build
- **WHEN** the packages' version is a 1.0.x version, and `mapigrade` has a hosted pin of a build other than `maplibre-native-ffi-6d1a5ed-2`
- **THEN** a unit test of `mapigrade` fails and states that a stable version needs a release pin

#### Scenario: Prerelease with a self-hosted framework
- **WHEN** the packages' version has a prerelease suffix, and `mapigrade` has a hosted pin that states the framework archive and the Android archives of a hosted build, and declares Android
- **THEN** the unit tests of `mapigrade` pass, an iOS build downloads the framework archive and checks it, and an Android build downloads the Android archives and checks them

#### Scenario: Prerelease that declares Android
- **WHEN** `mapigrade` has a hosted pin that states no Android archives, and declares Android as a plugin platform
- **THEN** a unit test of `mapigrade` fails and names the Android platform

#### Scenario: Android archives without the Android platform
- **WHEN** `mapigrade` has a hosted pin that states Android archives, and doesn't declare Android as a plugin platform
- **THEN** a unit test of `mapigrade` fails and names the Android platform

### Requirement: Application build from the published archive
An application that depends on `flutter_mapigrade`, with the files of `flutter_mapigrade` and of `mapigrade` exactly as their published archives contain them, SHALL build on a machine that has no checkout of this repository and no local FFI build. The release Android build SHALL contain the FFI library and the plugin's native library:

- with a release pin, for each of `arm64-v8a`, `armeabi-v7a` and `x86_64`;
- with a hosted pin that states Android archives, for each ABI of the hosted build's Android presets.

With a hosted pin that states no Android archives, the release Android build SHALL succeed and contain neither library, and on Android `Mapigrade.isSupported` and `MapigradeLayer.isSupported` SHALL be false. The iOS and macOS builds SHALL contain the FFI framework and the plugin's framework. The build SHALL need network access only until the downloads that the requirement "Native libraries from the pinned release" names are cached on the machine.

On iOS and macOS, an application created with `flutter create` SHALL build, and SHALL archive with `xcodebuild archive`, when its only changes for the plugin are the macOS deployment target 14.3 and, to load styles and tiles over the network on macOS, the network client entitlement. In particular, the application SHALL NOT need to set a strip setting, an architecture setting or an excluded-architecture setting. In an archived application, Dart SHALL resolve every native function of the plugin. iOS simulator builds SHALL be supported for the active architecture of an Apple silicon Mac; a simulator build that includes x86_64 MAY fail.

#### Scenario: Consumer build in CI
- **WHEN** CI copies the files that the dry runs of both packages list to directories outside the checkout, creates a new Flutter application that depends on the `flutter_mapigrade` directory, with `mapigrade` resolved from its directory, changes only the application's macOS deployment target and network client entitlement, and builds a release APK, an iOS simulator build for arm64, an iOS device build without code signing, a macOS release build, and a macOS archive without code signing on a runner without an FFI build
- **THEN** every build succeeds, the APK's `lib/` directory contains `libmaplibre-native-c.so` and `libmapigrade.so` for each ABI that the pin provides, the iOS and macOS applications contain `MaplibreNativeC.framework` and `mapigrade.framework`, and the `mapigrade.framework` of the archived macOS application exports every native function that the plugin's Dart code binds

#### Scenario: Archived application without a strip setting
- **WHEN** an application with Xcode's default strip settings is archived for macOS, and the archived application places a map
- **THEN** the map appears with the style and tiles loaded

#### Scenario: Archived iOS application on an iPhone
- **WHEN** an application with Xcode's default strip settings is archived for iOS with code signing and installed on an iPhone from the archive
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears

#### Scenario: Simulator run on an Apple silicon Mac
- **WHEN** a developer runs an application that depends on the package with `flutter run` on an iOS simulator on an Apple silicon Mac, without an excluded-architecture setting
- **THEN** the application builds, starts and loads the plugin's framework

#### Scenario: Build reads a file outside the package
- **WHEN** a change makes `mapigrade`'s Android or Apple build read a file through a path outside the package directory
- **THEN** the CI consumer build fails

#### Scenario: Release build on each Android ABI
- **WHEN** a release build of the consumer application, with a release pin, loads a style over HTTPS on an `arm64-v8a` device, on an `x86_64` emulator and as an `armeabi-v7a` installation
- **THEN** the map appears with the style and tiles loaded

#### Scenario: Release build from a hosted pin on Android
- **WHEN** a release build of the consumer application, with a hosted pin that states Android archives, loads a style over HTTPS on an `arm64-v8a` device and on an `x86_64` emulator
- **THEN** the map appears with the style and tiles loaded

#### Scenario: Consumer build of a prerelease without an FFI release
- **WHEN** CI runs the consumer build with a hosted pin that states no Android archives
- **THEN** the release APK, the iOS builds and the macOS builds succeed, the APK's `lib/` directory contains neither `libmaplibre-native-c.so` nor `libmapigrade.so`, and the iOS and macOS applications contain `MaplibreNativeC.framework`

#### Scenario: Android application of a prerelease without an FFI release
- **WHEN** an application that depends on `mapigrade` with a hosted pin that states no Android archives runs on an Android device and places a `MapigradeMap`
- **THEN** the application starts, `Mapigrade.isSupported` is false, the map reports one `MapigradeCreateException`, and the map's children are built

### Requirement: Local FFI build for repository development
When this repository's checkout contains a local FFI build, builds of the examples, the test harness and the demo SHALL use the local FFI build in place of the pinned build's artifacts, for every platform that the local build installed. A build SHALL NOT combine libraries of the local build and of the pinned build. The Android build output SHALL state which of the two the build uses. Builds from the published archives SHALL use the pinned build's artifacts.

#### Scenario: Local FFI build present
- **WHEN** a developer runs `scripts/build_maplibre_ffi.sh` and then builds the test harness for Android and macOS
- **THEN** the builds use the libraries of the local build, and the Android build output states that it uses the local FFI build

#### Scenario: No local FFI build
- **WHEN** the checkout has no local FFI build and a developer builds the test harness for Android and macOS
- **THEN** the builds use the pinned build's artifacts, and the Android build output states the release version for a release pin, or the hosted build's release tag for a hosted pin

### Requirement: Hosted FFI build
A *hosted build* SHALL be the MapLibre Native FFI built by this repository's maintainers at one commit of an FFI repository, published as the assets of a GitHub prerelease of this repository, with the tag `maplibre-native-ffi-<short commit>`.

The assets SHALL be:

- `MaplibreNativeC.xcframework.zip`, the *framework archive*;
- one `maplibre-native-c-<preset>.tar.gz` for each preset of the hosted build, with the layout of an upstream release's tarball; an *Android archive* is the tarball of an Android preset;
- one `maplibre-native-ffi-web-<backend>.tar.gz` for each of the backends `webgpu` and `webgl`, the *browser archive*, with the FFI's browser preset of that backend built by the FFI's own task, its TypeScript binding bundled into one ES module, and the preset's notice files in `licenses/`;
- `SHA256SUMS`, with the checksum of each other asset;
- `ffi-build.json`, which states the FFI repository, the FFI commit and the mln-rs commit that the build contains.

The presets of a hosted build SHALL be those whose tarballs an upstream release at the same commit combines into its framework archive and into its Android runtime, as the FFI's own preset lists at that commit state them. The framework archive SHALL have the same slices as an upstream release's at that commit. A script SHALL build and package the presets and the framework archive with the FFI's own build and packaging tasks, and write the assets. A hosted build SHALL differ from an upstream release at the same commit only in the framework archive's code signature, in timestamps, in the release's separate attestation and SBOM assets, and in the browser archives, in whose place an upstream release has npm packages.

Before it writes any asset, the script SHALL check each Apple slice and Android library. It SHALL fail, name the slice or library and the offending symbol, library or segment, and write no asset when any check fails:

- every function that the FFI's public headers declare is a defined, exported symbol of the library;
- an Android library depends only on libraries of the Android NDK's system;
- an Apple slice imports only from system frameworks and system libraries, and nothing from `libicucore`;
- every Android library is stripped, and every 64-bit Android library has `LOAD` segments aligned to at least 16 KB.

The script SHALL also fail when the mln-rs commit it built differs from the commit that the FFI commit records for mln-rs.

An asset SHALL NOT be replaced or deleted after a commit on a branch of this repository, or a published package, references it. A new build of the same FFI commit SHALL get a new tag.

#### Scenario: Hosted build of a fork commit
- **WHEN** a developer runs the script with the lock naming a commit of `greensopinion/maplibre-native-ffi` that no upstream branch contains
- **THEN** the script builds that commit, and `ffi-build.json` names the fork, the commit and the mln-rs commit of its `third_party/mln-rs` submodule

#### Scenario: Same presets as an upstream release
- **WHEN** a developer makes a hosted build of an FFI commit
- **THEN** its tarballs are named after exactly the presets that the FFI's preset lists at that commit name for the framework archive and the Android runtime, and its framework archive has the slices that the FFI's packaging task makes from them

#### Scenario: Missing export
- **WHEN** a library that the script built doesn't export a function that the FFI's public headers declare
- **THEN** the script fails, names the library and the function, and writes no asset

#### Scenario: Forbidden import
- **WHEN** an Apple slice imports a symbol from `libicucore`
- **THEN** the script fails, names the slice and the symbol, and writes no asset

#### Scenario: Unaligned Android library
- **WHEN** a 64-bit Android library has a `LOAD` segment aligned to less than 16 KB, or an Android library isn't stripped
- **THEN** the script fails, names the library, and writes no asset

#### Scenario: Asset referenced
- **WHEN** a commit on a branch of this repository has a lock that names a hosted build, and that build turns out to be defective
- **THEN** the maintainers publish a new hosted build under a new tag, and the existing assets stay unchanged

#### Scenario: Browser archives
- **WHEN** a developer makes a hosted build of an FFI commit that has the browser presets
- **THEN** the release has one browser archive for each backend, each with the wasm modules, one ES module of the binding and `licenses/`, and `SHA256SUMS` lists both

### Requirement: Switching the FFI pin
One script SHALL switch `mapigrade` to a release pin, given the release's tag, or to a hosted pin, given the hosted build's tag. It SHALL read the checksums from the release's `SHA256SUMS`, and for a hosted build the commits from `ffi-build.json`. It SHALL write the lock, the framework URL and checksum in the Swift package manifest, the notice files of the pinned build and, for a release, the SHA-512 hashes of its npm packages, and SHALL NOT commit them. Switching to a hosted build that exists already SHALL NOT build the FFI. When an asset that the pin needs is missing or doesn't match `SHA256SUMS`, the script SHALL fail, name the asset, and change no file.

For a release, the script SHALL check each npm package that the requirement "Browser modules of the pinned build" names, and SHALL fail, name the package and the failed check, and change no file when one of these doesn't hold:

- the npm registry has the package at the release's version;
- the package's archive has the SHA-512 hash that the registry states;
- the package's provenance attestation names the FFI's upstream repository, the release's tag and the release's commit;
- the package has no script that npm runs at installation, and no dependency other than optional peer dependencies on the FFI's own runtime packages;
- the registry published the package at least 21 days ago, unless the developer gives the script an option that names exactly this version. The option SHALL NOT skip any other check.

#### Scenario: Switch to a release
- **WHEN** a developer runs the script for an upstream release tag, and then runs the unit tests of `mapigrade`
- **THEN** the lock has a release pin of that version, the tests that compare the pins pass, and the notice files equal the release's

#### Scenario: Switch back to an earlier hosted build
- **WHEN** a developer runs the script for the tag of a hosted build that an earlier lock pinned
- **THEN** the lock, the Swift package manifest and the notice files equal those of that earlier lock, and no FFI build runs

#### Scenario: Missing asset
- **WHEN** a developer runs the script for a hosted build tag whose prerelease has no `ffi-build.json`, or an asset that doesn't match `SHA256SUMS`
- **THEN** the script fails, names the asset, and no file in the checkout changes

#### Scenario: npm package from another source
- **WHEN** a developer runs the script for a release, and the provenance attestation of one of its npm packages names another repository, tag or commit, or the package has no attestation
- **THEN** the script fails, names the package, and no file in the checkout changes

#### Scenario: npm package with an install script
- **WHEN** a developer runs the script for a release, and one of its npm packages has a `postinstall` script or a dependency on a package that isn't the FFI's
- **THEN** the script fails, names the package and the script or the dependency, and no file in the checkout changes

#### Scenario: npm package younger than 21 days
- **WHEN** a developer runs the script for a release whose npm packages were published 5 days ago, without the option for young packages or with the option naming another version
- **THEN** the script fails, states each package's publication date, and no file in the checkout changes

#### Scenario: Accepted young version
- **WHEN** a developer runs the script for the release 0.202612.3 with the option naming 0.202612.3, and every other check passes
- **THEN** the script pins the release

### Requirement: Package screenshots
Each of `mapigrade` and `flutter_mapigrade` SHALL contain its README screenshots in `screenshots/`, and its `pubspec.yaml` SHALL list each of them under `screenshots`, each with a description of what the image shows, so that pub.dev shows them on the package page. The screenshots SHALL be square, so that the thumbnail that pub.dev makes from the first one shows the whole image. `mapigrade`'s pubspec SHALL list `globe.jpg` first.

#### Scenario: Publish check
- **WHEN** `dart pub publish --dry-run` runs in either package
- **THEN** it reports no problem with the screenshots, and the archive contains the files that the pubspec lists: four for `mapigrade` and three for `flutter_mapigrade`

#### Scenario: Thumbnail
- **WHEN** pub.dev shows the package's thumbnail
- **THEN** the thumbnail shows the whole first screenshot without empty bars, and for `mapigrade` the first screenshot is the globe

### Requirement: Release Android build with code shrinking
An Android release build of an application that depends on `mapigrade`, shrunk by R8 with the application's default settings and no keep rule of the application for the package, SHALL contain, with their names and signatures unchanged, every method of the package's Android classes that the package's native library looks up by name, and every method that the native library implements. The package's published archive SHALL contain the keep rules that this needs. The keep rules SHALL NOT state the signature of a method that the native library looks up, so that a change to a signature can't make a rule match nothing.

#### Scenario: Consumer build checks the shrunk APK
- **WHEN** CI builds the release APK of the consumer application from the published archives, with a pin that provides Android libraries
- **THEN** the build's check passes only if R8 shrank the APK and the APK's classes contain each method that the native library looks up, with the name and signature of the lookup, and each method that the native library implements

#### Scenario: Keep rule that matches nothing
- **WHEN** a change makes the package's keep rules no longer keep a method that the native library looks up
- **THEN** the consumer build's check fails and names the method

#### Scenario: Lookup that names no method
- **WHEN** a change makes the native library look up a method with a name or signature that no method of the class has
- **THEN** the consumer build's check fails and names the lookup

#### Scenario: APK that R8 did not shrink
- **WHEN** the consumer application's release APK is built without R8
- **THEN** the consumer build's check fails and states that R8 did not shrink the APK

### Requirement: Browser modules of the pinned build
A script SHALL put the browser modules of the pinned build into `packages/mapigrade/assets/web/<backend>/`, where `<backend>` is `webgpu` or `webgl`, and their notice files into `packages/mapigrade/assets/web/licenses/`, as the `third-party-notices` requirement "Notices on web" describes. Pinning a build SHALL run the script.

- With a hosted pin, the script SHALL download the browser archives of the hosted build and check them against `SHA256SUMS`.
- With a release pin, the script SHALL download from the npm registry the archives of the packages `@maplibre/native-ffi`, `@maplibre/native-ffi-runtime-webgpu` and `@maplibre/native-ffi-runtime-webgl` at the release's version, and SHALL check each against the SHA-512 hash that `mapigrade` states for it. It SHALL NOT run an npm client or any code of the packages.

Both pins SHALL give the same directories, with the binding's entry module under the same name, so that the package's code doesn't depend on the kind of pin. Every file name of a JavaScript module SHALL end in `.js`. The script SHALL take from the packages only the modules that the map loads and the notice files.

Git SHALL NOT track the unpacked files, and `flutter pub publish` SHALL include them. The script SHALL write into `mapigrade`'s pubspec one asset entry for web only for each directory under `assets/web/` that contains files, and no entry when there are none, so that builds for macOS, iOS and Android SHALL NOT contain the browser modules. A checkout without the browser modules SHALL build for every platform.

#### Scenario: Pin a hosted build
- **WHEN** a developer pins a hosted build
- **THEN** `packages/mapigrade/assets/web/webgpu/` and `packages/mapigrade/assets/web/webgl/` contain the modules of that build, and `git status` shows no change under `assets/web/`

#### Scenario: Release pin
- **WHEN** a developer pins an FFI release whose npm packages pass the checks of the requirement "Switching the FFI pin"
- **THEN** `packages/mapigrade/assets/web/webgpu/` and `packages/mapigrade/assets/web/webgl/` contain the modules of that release, the package's web build displays a map, and `git status` shows no change under `assets/web/`

#### Scenario: Checksum mismatch
- **WHEN** a downloaded browser archive doesn't match its checksum in `SHA256SUMS`, or a downloaded npm package doesn't match its hash in `mapigrade`
- **THEN** the script fails, names the archive or the package, and leaves `assets/web/` unchanged

#### Scenario: Fresh checkout with a release pin
- **WHEN** a developer or CI runs the script in a fresh checkout that has a release pin, on a machine without npm
- **THEN** the script writes the browser modules of the release

#### Scenario: Mobile build without browser modules
- **WHEN** an application that depends on `mapigrade` is built for iOS and for Android
- **THEN** neither application contains a `.wasm` file
