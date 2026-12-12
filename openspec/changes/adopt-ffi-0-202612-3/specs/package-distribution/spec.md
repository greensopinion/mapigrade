## RENAMED Requirements

- FROM: `### Requirement: Browser modules from the hosted build`
- TO: `### Requirement: Browser modules of the pinned build`

## MODIFIED Requirements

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
