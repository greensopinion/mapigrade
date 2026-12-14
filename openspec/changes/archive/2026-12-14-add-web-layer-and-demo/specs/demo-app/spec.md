## MODIFIED Requirements

### Requirement: Demo app
The repository SHALL contain a demo app in `packages/demo/` that is a member of the pub workspace and is not published. The demo SHALL run on Android, iOS, macOS and web, on the versions, architectures and browsers the package supports. Its Dart code SHALL import only the main library of the package, `package:flutter_mapigrade/flutter_mapigrade.dart`, and no library under `package:flutter_mapigrade/src/`. Each showcase screen SHALL display the map with `MapigradeLayer` as the base layer of a `flutter_map` map, with the `flutter_map` gestures for panning, zooming and rotating enabled.

#### Scenario: Demo imports
- **WHEN** the demo's Dart files are inspected
- **THEN** they import `package:flutter_mapigrade/flutter_mapigrade.dart` and no other library of the package

#### Scenario: Demo runs on each platform
- **WHEN** the demo is built and run on macOS, on the iOS simulator and on the Android emulator, and each showcase is opened from the gallery
- **THEN** on each platform and on each showcase screen the map appears, and dragging, pinching and rotating with two fingers (or the equivalent mouse and trackpad input on macOS) move, zoom and rotate the map

#### Scenario: Device without the native library
- **WHEN** the demo runs where `MapigradeLayer.isSupported` is false
- **THEN** the demo states that the map isn't supported on this device instead of the gallery, and continues to run

#### Scenario: Map failure
- **WHEN** the layer reports a failure on a showcase screen, for example because a style can't be loaded
- **THEN** the demo shows the failure's message and continues to run

#### Scenario: Demo in a browser
- **WHEN** a developer runs the demo with `flutter run -d chrome` from `packages/demo` with a hosted pin, and opens each showcase
- **THEN** each showcase displays its map and overlays as on macOS
