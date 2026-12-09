## MODIFIED Requirements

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
- **WHEN** an application that depends on the package with a release pin runs on web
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

## ADDED Requirements

### Requirement: Base layer on web
On web, `MapigradeLayer` SHALL meet the requirements "Base layer of a flutter_map map", "Map follows the flutter_map camera", "Alignment at rest", "Camera prediction", "Failure reporting", "HTTP headers", "Flutter assets", "Metrics", "Children aligned with the displayed map frame" and "Map hidden in the application" in desktop Chrome, Safari and Firefox, with the behavior of the default `User-Agent` and of header rules that the `map-widget` requirement "Map widget" states for web. The layer's default lead of camera prediction on web SHALL be the lead, 0 or 1, with the smaller median offset in the alignment measurement in those browsers.

#### Scenario: Layer in a browser
- **WHEN** in Chrome, Safari or Firefox on the reference Mac an application places `MapigradeLayer` as the base layer of a `flutter_map` map with a marker layer above it, and pans the map
- **THEN** the map follows the `flutter_map` camera, and the markers stay on their coordinates within 1 logical pixel at rest

#### Scenario: Alignment measured on web
- **WHEN** the alignment measurement runs in Chrome, Safari and Firefox with leads of 0 and 1
- **THEN** the report states the median and p95 offsets for each browser and lead, and the layer's default lead on web is the lead with the smaller median offset
