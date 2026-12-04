## MODIFIED Requirements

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
