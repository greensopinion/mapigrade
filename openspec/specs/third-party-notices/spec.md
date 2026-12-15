# third-party-notices Specification

## Purpose

Defines the package's own license, the third-party notices that apps built with the package show in Flutter's license registry on each platform, and how the notices in the package stay equal to the notices of the MapLibre Native FFI build that the package links.

## Requirements

### Requirement: Package license
Both packages SHALL be licensed under the BSD 3-Clause License. The `LICENSE` file of each SHALL contain the BSD 3-Clause license text with the copyright line `Copyright (c) 2026 David Green`, and SHALL NOT contain other license texts. The repository root SHALL contain a `LICENSE` file identical to the packages', which covers the repository's files outside the packages.

#### Scenario: License shown for the package
- **WHEN** an application that depends on `flutter_mapigrade` opens `showLicensePage` and selects `flutter_mapigrade`, and then `mapigrade`
- **THEN** each page shows the BSD 3-Clause license text with the copyright line `Copyright (c) 2026 David Green`, and no placeholder text

#### Scenario: Repository license
- **WHEN** a reader opens the repository's root `LICENSE`
- **THEN** it has the same content as `packages/mapigrade/LICENSE` and `packages/flutter_mapigrade/LICENSE`

### Requirement: Native notices in the license registry
An application that depends on `mapigrade`, directly or through `flutter_mapigrade`, SHALL list, in Flutter's license registry, one license entry for each notice file of the MapLibre Native FFI that applies to the platform the application runs on, without calling any code of either package. A notice file applies to Android when the tarball of an Android preset of the pinned build contains it, and to macOS and iOS when the tarball of an Apple preset of the pinned build contains it. The pinned build is the release or hosted build that the `package-distribution` requirement "Native libraries from the pinned release" defines. Each entry SHALL contain the text of `mapigrade`'s copy of the notice file, as the requirement "Notices equal to the FFI build" defines it, and SHALL name the component that the file covers, or the notice file's name when the package doesn't know the component. `mapigrade` SHALL provide the entries; `flutter_mapigrade` SHALL NOT provide entries of its own for the FFI.
Applications for macOS and iOS SHALL NOT list a notice file that only the tarballs of Android presets contain, and SHALL NOT contain it. A notice file that only the tarballs of Apple presets contain MAY also be listed on Android.
A notice file that a pinned build adds or removes SHALL NOT require a change to the package's code or tests for the entries to follow the pinned build.
The package SHALL NOT read the notice files before an application reads the license registry.

#### Scenario: License page on Android
- **WHEN** an application that depends on `flutter_mapigrade` and contains no code that refers to licenses opens `showLicensePage` on Android
- **THEN** the page lists one entry for each notice file of the pinned build's Android tarballs, once, and each entry shows the text of its notice file

#### Scenario: License page with mapigrade only
- **WHEN** an application that depends on `mapigrade` and not on `flutter_mapigrade` opens `showLicensePage`
- **THEN** the page lists the same entries for the FFI's notice files as for an application that depends on `flutter_mapigrade`

#### Scenario: License page on macOS and iOS
- **WHEN** such an application opens `showLicensePage` on macOS or iOS
- **THEN** the page lists one entry for each notice file of the pinned build's Apple tarballs, and no entry for a notice file that only the Android tarballs contain

#### Scenario: Apple app bundle
- **WHEN** an application that depends on `mapigrade` is built for macOS or iOS
- **THEN** the application bundle contains the notice files of the pinned build's Apple tarballs, and no notice file that only the Android tarballs contain

#### Scenario: Release removes a notice file
- **WHEN** a developer pins an FFI release or hosted build whose Android tarball no longer contains a notice file, and runs the script that copies the notice files
- **THEN** the package no longer contains the file, applications no longer list its entry, and the package's tests pass without other changes

#### Scenario: Release adds a notice file
- **WHEN** a developer pins an FFI release or hosted build whose tarballs contain a notice file that no earlier pinned build contained, and runs the script
- **THEN** the package contains the file, applications on the platforms it applies to list an entry for it, and the package's tests pass without other changes

#### Scenario: Registry not read
- **WHEN** an application starts and never reads the license registry
- **THEN** the package doesn't load any notice file

### Requirement: Notices equal to the FFI build
The notice files of the MapLibre Native FFI are the files that the tarballs of the pinned build contain as `share/maplibre-native-c/LICENSE` and in `share/maplibre-native-c/licenses/`, for the presets whose libraries applications built with the package contain. Other files in `share/maplibre-native-c/`, such as `artifact.json`, are not notice files. These presets SHALL include every Android preset whose library the Android build contains: with a release pin, every ABI of the runtime AAR, and with a hosted pin, every Android preset of the hosted build.

`mapigrade` SHALL contain one copy for every notice file of every such preset, and no other. Where every preset of one platform family, the Apple presets or the Android presets, that has a notice file has the same bytes for it, the copy SHALL be byte-identical to it. Where those presets' versions of a notice file differ, the copy SHALL be their *merge*:

- the versions merge when each has the same text before its first section, and consists of sections, each a heading line starting with `## `, one line starting with `Used by: ` that lists components separated by `, `, and a license text;
- two sections of different versions are the same section when they have the same heading and license text and are the same occurrence of that heading and license text in their versions;
- the merge has every section of every version, the first version's in its order and then each section that only a later version has, and the `Used by: ` line of a section lists the union of the components that the versions list for it, sorted;
- when the versions don't merge, the script SHALL fail and name the notice file and the presets. `flutter_mapigrade` SHALL contain no notice file of the FFI. A script SHALL update the notice files in `mapigrade` from the pinned build's tarballs, without a list of expected notice files. A test SHALL fail when a notice file in `mapigrade` differs from the copy that this requirement defines, or is missing for a notice file of the pinned build, or has no notice file in the pinned build, and SHALL be skipped when the pinned build's tarballs aren't available to it.

#### Scenario: FFI update changes a notice
- **WHEN** a developer changes the pin of `mapigrade` and runs the script, and the newly pinned build adds a Rust crate
- **THEN** the package's `rust.md` contains the new crate's notice, and the diff of the change shows it

#### Scenario: Notice files out of date
- **WHEN** a tarball of the pinned build has a notice file that differs from the package's copy, or that the package doesn't contain, or the package contains a notice file that no tarball of the pinned build has
- **THEN** the package's tests fail and name the file

#### Scenario: No FFI build present
- **WHEN** the package's tests run where the pinned build's tarballs aren't available
- **THEN** the comparison test is skipped and the other tests run

#### Scenario: Local FFI build at another commit
- **WHEN** a developer builds the FFI locally at a commit other than the pinned build's
- **THEN** the notice files in the package don't change

#### Scenario: Notices that differ between ABIs
- **WHEN** the `rust.md` of the pinned build's `android-x64` tarball lists other crates for a license than its `android-arm64` tarball, with the same license texts
- **THEN** the script writes one `rust.md` for Android whose `Used by: ` lines list the crates of both, and the test passes

#### Scenario: Notices that don't merge
- **WHEN** two Android presets of the pinned build have versions of a notice file with different text before the first section, or a section without a `Used by: ` line
- **THEN** the script fails, names the file and the preset, and changes no notice file

#### Scenario: Switch to a hosted build
- **WHEN** a developer switches `mapigrade` from a release pin to a hosted pin with the pin script
- **THEN** the notice files in `mapigrade` equal those of the hosted build's tarballs, and the comparison test passes

### Requirement: Notices on web
On web, an application that depends on `mapigrade` SHALL list, in Flutter's license registry, one license entry for each notice file of the package's browser modules, without calling any code of either package. The notice files of the browser modules are the files in the `licenses/` directories of the pinned hosted build's browser archives or, with a release pin, of the release's npm packages `@maplibre/native-ffi-runtime-webgpu` and `@maplibre/native-ffi-runtime-webgl`. The package SHALL contain one copy of each: the file as it is when only one archive or npm package has it or both have the same bytes, and the merge of the two versions, as the requirement "Notices equal to the FFI build" defines it, when they differ. Each entry SHALL contain the text of the package's copy, and SHALL name the component that the file covers, or the notice file's name when the package doesn't know the component. The package SHALL NOT read the notice files before an application reads the license registry. The script that unpacks the browser modules SHALL fail and name the file when its versions don't merge. With no browser modules in the package, the application SHALL list no entry for the FFI on web.

#### Scenario: License page on web
- **WHEN** an application that depends on `mapigrade` and contains no code that refers to licenses opens `showLicensePage` on web
- **THEN** the page lists one entry for each notice file of the browser modules, once, and each entry shows the text of its notice file

#### Scenario: Backends with different notices
- **WHEN** the `rust.md` of the WebGPU archive or npm package lists crates that the WebGL2 one's doesn't
- **THEN** the package's copy of `rust.md` lists the crates of both, and the license page on web shows that copy once

#### Scenario: Notices that don't merge
- **WHEN** the two browser archives or npm packages have versions of a notice file that don't merge
- **THEN** the script that unpacks them fails, names the file, and leaves the package's browser modules unchanged
