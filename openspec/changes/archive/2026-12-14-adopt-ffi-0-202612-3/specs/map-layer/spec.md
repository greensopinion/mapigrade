## MODIFIED Requirements

### Requirement: Map follows the flutter_map camera
The system SHALL set the map camera from the `flutter_map` camera whenever the `flutter_map` camera changes. The MapLibre zoom SHALL be the `flutter_map` zoom minus 1, the MapLibre bearing SHALL be the negated `flutter_map` rotation at every zoom, and the map viewport SHALL be the size of the `flutter_map` viewport before rotation. Pitch SHALL be 0. In the camera prediction mode the system SHALL set the predicted camera instead (requirement "Camera prediction").

#### Scenario: Camera change
- **WHEN** the `flutter_map` camera changes through a gesture or a camera controller call
- **THEN** a later displayed map frame reports the converted camera

#### Scenario: Camera jump larger than the viewport
- **WHEN** the `flutter_map` camera moves in one step by more than the viewport
- **THEN** a later displayed map frame reports the new camera, and the map shows it

#### Scenario: Rotated map
- **WHEN** the `flutter_map` rotation is 30 degrees
- **THEN** the map is rotated by the same angle in the same direction as the overlays, and fills the viewport without empty corners when the camera is at rest

#### Scenario: Rotated map at low zoom
- **WHEN** the `flutter_map` zoom is 4 and its rotation is 30 degrees
- **THEN** a later displayed map frame reports the MapLibre zoom 3 and the bearing -30 degrees or the equivalent 330 degrees

### Requirement: Unsupported platforms and architectures
An application that depends on the package SHALL build, start and run where the package's native library isn't available: on an Android device whose process can't load the native library, for example because the device has none of the ABIs `arm64-v8a`, `armeabi-v7a` and `x86_64`, on Android below API level 29, and on web where `Mapigrade.isSupported` is false, as the `map-widget` requirement "Process-wide settings" describes. An Android application with a `minSdk` of 24 or later SHALL build with the package. An application built for web SHALL build with the package with both web compilers, to JavaScript and to WebAssembly. The package SHALL then not call native code for the life of the process. The layer SHALL offer a static property, `MapigradeLayer.isSupported`, that is true when a map can be created in the process, as `Mapigrade.isSupported` is, and false otherwise, and that an application can read before it places the layer. When the native library isn't available and an application places the layer, the layer SHALL report a creation failure whose message states that the native library isn't available, as the requirement "Failure reporting" describes, and SHALL NOT throw into the application's code.

#### Scenario: App starts without the native library
- **WHEN** an application that depends on the package starts on an Android device whose process can't load the native library
- **THEN** the application starts and runs, and the package logs a warning that names the device's ABIs

#### Scenario: Android application with Flutter's default minSdk
- **WHEN** an Android application with `minSdk` 24 that depends on the package and places `MapigradeLayer` is built, and runs on Android below API level 29
- **THEN** the build succeeds, and the application starts and runs with `MapigradeLayer.isSupported` false

#### Scenario: Application built for web
- **WHEN** an application that depends on the package and places `MapigradeLayer` is built for web, once compiled to JavaScript and once to WebAssembly
- **THEN** both builds succeed

#### Scenario: Application runs on web
- **WHEN** an application that depends on a package without browser modules, as the `package-distribution` requirement "Browser modules of the pinned build" describes, runs on web
- **THEN** the application starts and runs, and `MapigradeLayer.isSupported` is false

#### Scenario: Application chooses another layer
- **WHEN** an application reads `MapigradeLayer.isSupported` in a process without the native library
- **THEN** the value is false, and the application can place another layer, such as a raster tile layer, in place of `MapigradeLayer`

#### Scenario: Layer placed without the native library
- **WHEN** an application places `MapigradeLayer` with a failure handler in a process without the native library, including on web
- **THEN** the handler receives one creation failure that states that the native library isn't available, the layer occupies the viewport without drawing anything, and the overlays after it are still drawn

#### Scenario: Supported device
- **WHEN** an application reads `MapigradeLayer.isSupported` on an Android device or emulator running the application with the ABI `arm64-v8a`, `armeabi-v7a` or `x86_64`, on an iPhone or on an Apple-silicon Mac, in an app built with the package's native library
- **THEN** the value is true
