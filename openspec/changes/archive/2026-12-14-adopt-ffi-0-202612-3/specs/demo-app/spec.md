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
- **WHEN** a developer runs the demo with `flutter run -d chrome` from `packages/demo` in a checkout with the browser modules of the pinned build, and opens each showcase
- **THEN** each showcase displays its map and overlays as on macOS

### Requirement: Public web demo
A build of the demo for web SHALL be published at `https://greensopinion.github.io/mapigrade/demo/` from the newest release tag whose pinned build has browser modules, or from `main` when a maintainer deploys by hand. A workflow SHALL build and deploy it on each push of a release tag, and SHALL fail without changing the published demo when it can't get the browser modules of the tag's pinned build. The page SHALL NOT be cross-origin isolated. The demo SHALL use only tile and style hosts whose terms allow a public demo and that answer its requests from the page's origin. The READMEs of `mapigrade`, `flutter_mapigrade` and the demo SHALL link to it and name the browsers it supports.

#### Scenario: Release deploys the demo
- **WHEN** a maintainer pushes a release tag, with a release pin or a hosted pin, whose pinned build has browser modules
- **THEN** the workflow deploys the demo of that tag, and the page opens the gallery in desktop Chrome, Safari and Firefox

#### Scenario: Release without browser modules
- **WHEN** a maintainer pushes a release tag whose pinned build has no browser modules
- **THEN** the workflow fails with a message that the pinned build has no browser modules, and the published demo doesn't change

#### Scenario: Markers aligned in the public demo
- **WHEN** a user pans the pitch-and-markers showcase of the public demo in Chrome
- **THEN** the markers stay on their coordinates while the map moves
