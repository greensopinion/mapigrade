## MODIFIED Requirements

### Requirement: Supported platforms
The system SHALL support macOS 14.3 or later on arm64, iOS 15.0 or later on arm64 devices, the iOS simulator on arm64 Macs, Android 10 (API level 29) or later on devices and emulators with the ABI `arm64-v8a`, `armeabi-v7a` or `x86_64`, and, when the package contains browser modules as the `package-distribution` requirement "Browser modules of the pinned build" describes, the current desktop versions of Chrome, Safari and Firefox with WebGPU or WebGL2. A package without browser modules SHALL NOT support web. With a hosted pin, as the `package-distribution` requirement "Native libraries from the pinned release" defines it, the system SHALL support Android only on the ABIs of the hosted build's Android presets, and only macOS and iOS when the hosted pin states no Android archives. The same Dart API SHALL work on every supported platform without platform-specific calls from the application.

#### Scenario: Example runs on each platform
- **WHEN** the test harness is built and run on macOS, on an iPhone, on the iOS simulator, on an Android device, on an arm64 Android emulator and on an x86_64 Android emulator, using the same Dart code
- **THEN** on each platform the map appears in the widget, and style, camera, resize and dispose work as specified

#### Scenario: Release build on iPhone
- **WHEN** the test harness is built in release mode and installed on an iPhone
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears

#### Scenario: Release build on Android
- **WHEN** the test harness is built in release mode and installed on the reference Android device
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: Release build on 32-bit ARM
- **WHEN** the test harness is built in release mode with a release pin and installed with the ABI `armeabi-v7a` on a device that runs 32-bit ARM applications
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: App that targets iOS 15.0
- **WHEN** an app whose iOS deployment target is 15.0 depends on the package and is built for an iPhone
- **THEN** the build succeeds, and the `ios-arm64` slice of the FFI xcframework that the app embeds has the minimum OS version 15.0

#### Scenario: Prerelease without an FFI release on iOS
- **WHEN** an application that depends on a prerelease of `mapigrade` with a hosted pin is built in release mode and installed on an iPhone
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears

#### Scenario: Hosted pin on Android
- **WHEN** an application that depends on `mapigrade` with a hosted pin that states Android archives is built in release mode and installed on the reference Android device
- **THEN** the app starts, Dart resolves every native function of the plugin, and the map appears with a style and tiles loaded over HTTPS

#### Scenario: Test harness in a browser
- **WHEN** the test harness is built for web, with a release pin or a hosted pin, and opened in Chrome, Safari and Firefox on the reference Mac
- **THEN** in each browser the map appears in the widget, and style, camera, resize and dispose work as specified

#### Scenario: Web with a release pin
- **WHEN** an application that depends on `mapigrade` with a release pin and its browser modules is built for web and creates a map in desktop Chrome
- **THEN** `Mapigrade.isSupported` is true, and the map appears

#### Scenario: Web without browser modules
- **WHEN** an application that depends on a `mapigrade` without browser modules is built for web and creates a map
- **THEN** `Mapigrade.isSupported` is false, and the map reports a `MapigradeCreateException`

## ADDED Requirements

### Requirement: Render again after the GPU device is lost
When the operating system or the browser rejects a map's GPU work or takes its GPU device or context away, so that the map's render session can't render again, the system SHALL end that render session and attach a new one that doesn't use the lost GPU device, without recreating the map or loading its style again. While the map sleeps, the system SHALL attach the new render session when the map wakes. The map SHALL keep its camera, style, overlays and feature state. The application SHALL NOT crash.

#### Scenario: GPU work rejected in the background on iOS
- **WHEN** on an iPhone the system rejects the GPU work that a map submitted before the application went to the background, and the application is shown again
- **THEN** the map displays a frame with its most recent camera, and later camera changes are displayed, without the style being loaded again

#### Scenario: GPU device lost while the map is shown
- **WHEN** the render session of a shown map fails because its GPU device is lost
- **THEN** the map displays its next frame through a new render session on a GPU device that isn't the lost one

#### Scenario: WebGL2 context lost in a browser
- **WHEN** in a browser a map renders with WebGL2, and its canvas element loses its context and the browser restores it
- **THEN** the map displays a frame with its most recent camera
