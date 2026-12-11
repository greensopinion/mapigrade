## MODIFIED Requirements

### Requirement: Native libraries from the pinned release
`mapigrade` SHALL pin the MapLibre Native FFI in one of two ways:

- A *release pin* states the version of an upstream FFI release.
- A *hosted pin* states a hosted build, as the requirement "Hosted FFI build" defines it.

The *pinned build* is the release or the hosted build that `mapigrade` pins. An application's build of `mapigrade` SHALL get the FFI libraries for Android, iOS and macOS from the pinned build's published artifacts and from no other source.

- With a release pin, the Android build SHALL get the libraries for `arm64-v8a`, `armeabi-v7a` and `x86_64` from Maven Central.
- With a hosted pin, `mapigrade` SHALL state, for each Android preset of the hosted build, the URL and the SHA-256 checksum of its Android archive. The Android build SHALL download each Android archive and check it against its checksum, and SHALL contain the libraries for the ABIs of those presets. A hosted pin MAY state no Android archives.
- On iOS and macOS the build SHALL download one archive of the framework from a URL that `mapigrade` states, and SHALL check it against a SHA-256 checksum that `mapigrade` states.

The FFI headers, the FFI library that the plugin links against and the notice files in `mapigrade` SHALL come from the pinned build. With a hosted pin, `mapigrade` SHALL declare Android as a plugin platform if and only if it states Android archives. A version without a prerelease suffix SHALL NOT be published with a hosted pin, with one exception: version 1.0.0 SHALL be published with the hosted pin of the build `maplibre-native-ffi-6d1a5ed-2`.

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
- **WHEN** the packages' version has no prerelease suffix, and `mapigrade` has a hosted pin, and the version and the hosted build aren't 1.0.0 and `maplibre-native-ffi-6d1a5ed-2`
- **THEN** a unit test of `mapigrade` fails and states that a stable version needs a release pin

#### Scenario: Version 1.0.0 with its hosted build
- **WHEN** the packages' version is 1.0.0, and `mapigrade` has a hosted pin of the build `maplibre-native-ffi-6d1a5ed-2` that otherwise meets this requirement
- **THEN** the unit tests of `mapigrade` pass

#### Scenario: Version 1.0.0 with another hosted build
- **WHEN** the packages' version is 1.0.0, and `mapigrade` has a hosted pin of a build other than `maplibre-native-ffi-6d1a5ed-2`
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

