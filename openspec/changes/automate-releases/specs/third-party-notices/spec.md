# Spec Delta

## MODIFIED Requirements

### Requirement: Native notices in the license registry
An application that depends on `mapigrade`, directly or through `flutter_mapigrade`, SHALL list, in Flutter's license registry, one license entry for each notice file of the MapLibre Native FFI that applies to the platform the application runs on, without calling any code of either package. A notice file applies to Android when the tarball of an Android preset of the pinned build contains it, and to macOS and iOS when the tarball of an Apple preset of the pinned build contains it. The pinned build is the release or hosted build that the `package-distribution` requirement "Native libraries from the pinned build" defines. Each entry SHALL contain the text of `mapigrade`'s copy of the notice file, as the requirement "Notices equal to the FFI build" defines it, and SHALL name the component that the file covers, or the notice file's name when the package doesn't know the component. `mapigrade` SHALL provide the entries; `flutter_mapigrade` SHALL NOT provide entries of its own for the FFI.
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
