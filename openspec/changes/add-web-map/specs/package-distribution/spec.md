## MODIFIED Requirements

### Requirement: Published archive contents
The archive that `flutter pub publish` creates for either package SHALL NOT contain a MapLibre Native FFI library, framework or xcframework for macOS, iOS or Android. `mapigrade`'s archive SHALL contain the browser modules that the requirement "Browser modules from the hosted build" describes, and no other FFI build. `flutter_mapigrade`'s archive SHALL contain no native code, no platform directories and no build hook. Every file that an application's build of `mapigrade` reads SHALL be in `mapigrade`'s archive or SHALL be a download that the requirement "Native libraries from the pinned release" names. Each package's pubspec SHALL name the repository and the issue tracker, and SHALL NOT prevent publishing. A dry run of `flutter pub publish` from a clean checkout SHALL report no warnings for either package.

#### Scenario: Dry run
- **WHEN** a developer runs `flutter pub publish --dry-run` in each package directory of a clean checkout
- **THEN** each command reports no warnings, and the file lists it prints contain no file with the extension `.so`, `.a`, `.dylib`, `.framework` or `.xcframework`, and only `mapigrade`'s list contains files under `assets/web/`

#### Scenario: flutter_mapigrade without native code
- **WHEN** a developer runs `flutter pub publish --dry-run` in `packages/flutter_mapigrade`
- **THEN** the file list contains no file under `android/`, `darwin/`, `ios/`, `macos/`, `src/` or `hook/`

#### Scenario: Dry run with a local FFI build
- **WHEN** the checkout also contains a local FFI build that the repository's builds use
- **THEN** the file lists of the dry runs are the same as in a checkout without it

### Requirement: Hosted FFI build
A *hosted build* SHALL be the MapLibre Native FFI built by this repository's maintainers at one commit of an FFI repository, published as the assets of a GitHub prerelease of this repository, with the tag `maplibre-native-ffi-<short commit>`.

The assets SHALL be:

- `MaplibreNativeC.xcframework.zip`, the *framework archive*;
- one `maplibre-native-c-<preset>.tar.gz` for each preset of the hosted build, with the layout of an upstream release's tarball; an *Android archive* is the tarball of an Android preset;
- one `maplibre-native-ffi-web-<backend>.tar.gz` for each of the backends `webgpu` and `webgl`, the *browser archive*, with the FFI's browser preset of that backend built by the FFI's own task, its TypeScript binding bundled into one ES module, and the preset's notice files in `licenses/`;
- `SHA256SUMS`, with the checksum of each other asset;
- `ffi-build.json`, which states the FFI repository, the FFI commit and the mln-rs commit that the build contains.

The presets of a hosted build SHALL be those whose tarballs an upstream release at the same commit combines into its framework archive and into its Android runtime, as the FFI's own preset lists at that commit state them. The framework archive SHALL have the same slices as an upstream release's at that commit. A script SHALL build and package the presets and the framework archive with the FFI's own build and packaging tasks, and write the assets. A hosted build SHALL differ from an upstream release at the same commit only in the framework archive's code signature, in timestamps, in the release's separate attestation and SBOM assets, and in the browser archives, which an upstream release doesn't have.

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


## ADDED Requirements

### Requirement: Browser modules from the hosted build
A script SHALL download the browser archives of the pinned hosted build, check them against `SHA256SUMS`, unpack each into `packages/mapigrade/assets/web/<backend>/`, where `<backend>` is `webgpu` or `webgl`, and write their notice files into `packages/mapigrade/assets/web/licenses/`, as the `third-party-notices` requirement "Notices on web" describes. Pinning a hosted build SHALL run the script. With a release pin, the script SHALL remove `packages/mapigrade/assets/web/`. Git SHALL NOT track the unpacked files, and `flutter pub publish` SHALL include them. The script SHALL write into `mapigrade`'s pubspec one asset entry for web only for each directory under `assets/web/` that contains files, and no entry when there are none, so that builds for macOS, iOS and Android SHALL NOT contain the browser modules. A checkout without the browser modules SHALL build for every platform.

#### Scenario: Pin a hosted build
- **WHEN** a developer pins a hosted build
- **THEN** `packages/mapigrade/assets/web/webgpu/` and `packages/mapigrade/assets/web/webgl/` contain the modules of that build, and `git status` shows no change under `assets/web/`

#### Scenario: Checksum mismatch
- **WHEN** a downloaded browser archive doesn't match its checksum in `SHA256SUMS`
- **THEN** the script fails, names the archive, and leaves `assets/web/` unchanged

#### Scenario: Mobile build without browser modules
- **WHEN** an application that depends on `mapigrade` with a hosted pin is built for iOS and for Android
- **THEN** neither application contains a `.wasm` file

#### Scenario: Release pin
- **WHEN** a developer pins an FFI release
- **THEN** `packages/mapigrade/assets/web/` doesn't exist, and the package's web build reports the map as unsupported
