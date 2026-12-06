## MODIFIED Requirements

### Requirement: Exported names
The repository SHALL publish two packages, each with one public library:

- `package:mapigrade/mapigrade.dart`, for applications that display a MapLibre map without depending on `flutter_map`. It SHALL export exactly these names:
  - shared with `flutter_mapigrade`: `MapigradeController`, `MapigradeAttribution`, `MapigradeException`, `MapigradeLoadException`, `MapigradeRenderException`, `MapigradeCreateException`, `MapigradeQueryException`, `MapigradeStyle`, `MapigradeStyleException`, `MapigradeStyleFailure`, `HttpHeaderRule`, `MapigradeMetrics`, `MapigradeMetricsSnapshot`, `QueriedFeature`, `MapigradePolyline`, `MapigradePolylineLayer`, `OverlayPlacement` and `StyleSource`;
  - for `MapigradeMap`: `MapigradeMap`, `Mapigrade`, `MapigradeCameraController`, `MapigradeCamera`, `CameraChange`, `CameraChangeSource`, `CameraTransitionOutcome`, `CameraLimits`, `GeoBounds`, `MapigradeGestures`, `MapigradeTap`, `MapigradeFrame`, `MapigradeMarkers`, `MapigradeMarker` and `MarkerAlignment`;
  - re-exported from `package:latlong2/latlong.dart`: `LatLng`, the type of the coordinates in the API, so that an application that imports only this library can name it.
- `package:flutter_mapigrade/flutter_mapigrade.dart`, for applications that display the map in a `flutter_map` map. It SHALL export exactly `MapigradeLayer` and `LayerAlignment`, and the eighteen names that `mapigrade` shares with it, which it re-exports from `mapigrade`. It SHALL NOT export `LatLng`.

Every export directive of either library SHALL list the names it exports. Neither package SHALL contain another library outside `lib/src/`.

#### Scenario: Export namespace
- **WHEN** the API test of `mapigrade` resolves its main library
- **THEN** the names the library exports are exactly the thirty-four names above, and each export directive lists the names it exports

#### Scenario: Export namespace of flutter_mapigrade
- **WHEN** the API test of `flutter_mapigrade` resolves its main library
- **THEN** the names the library exports are exactly the twenty names above, and each of the eighteen shared names is the declaration that `mapigrade` exports

#### Scenario: Declaration added to an exported file
- **WHEN** a developer adds a top-level declaration to a source file that a main library exports from, without adding its name to that export's list
- **THEN** the name is not exported, and the API test passes

#### Scenario: No other public library
- **WHEN** the API test of each package lists the Dart files under `lib/` outside `lib/src/`
- **THEN** the only file is `lib/mapigrade.dart` in `mapigrade` and `lib/flutter_mapigrade.dart` in `flutter_mapigrade`

#### Scenario: Both packages imported
- **WHEN** an application imports both main libraries without a prefix or a `hide` combinator, and uses every shared name
- **THEN** the application compiles without an ambiguous import

#### Scenario: Application imports only mapigrade
- **WHEN** an application that doesn't depend on `latlong2` imports `package:mapigrade/mapigrade.dart` and creates a `MapigradeCamera` with a `LatLng` center
- **THEN** the application compiles

### Requirement: Naming rule for exported names
Names that `flutter_mapigrade`'s main library exports, including the names it re-exports from `mapigrade`, SHALL NOT start with `Map`, `Camera`, `Tile`, `Marker`, `Polyline` or `Polygon`, except names that start with `Mapigrade`, and SHALL NOT equal a name exported by `package:flutter_map/flutter_map.dart`. Names that either main library exports SHALL NOT equal a name exported by `package:latlong2/latlong.dart`, `package:flutter/widgets.dart` or `package:flutter/material.dart`, except a name with which the main library re-exports the declaration that the listed library exports under that name. The libraries are checked at the versions each package resolves. Names that a package doesn't export MAY equal names in those libraries. Every widget that either main library exports SHALL have a name that starts with `Mapigrade`.

#### Scenario: Exported name breaks the rule
- **WHEN** `flutter_mapigrade`'s main library exports a name that starts with one of the listed words and not with `Mapigrade`, or that equals a name exported by one of the listed libraries
- **THEN** the API test of `flutter_mapigrade` fails and states the name and the rule it breaks

#### Scenario: mapigrade export equals a widgets name
- **WHEN** `mapigrade`'s main library exports a declaration of its own whose name equals a name exported by `latlong2`, `flutter/widgets` or `flutter/material`
- **THEN** the API test of `mapigrade` fails and states the name and the library

#### Scenario: mapigrade re-exports a latlong2 declaration
- **WHEN** `mapigrade`'s main library exports `LatLng`, and the declaration is the one that `package:latlong2/latlong.dart` exports as `LatLng`
- **THEN** the API test of `mapigrade` passes

#### Scenario: mapigrade-only name with a listed prefix
- **WHEN** `mapigrade`'s main library exports a name that starts with `Camera`, that `flutter_mapigrade` doesn't re-export, and that equals no name of `latlong2`, `flutter/widgets` or `flutter/material`
- **THEN** the API tests of both packages pass

#### Scenario: Name with the Mapigrade prefix
- **WHEN** a main library exports `MapigradePolyline`
- **THEN** the API test passes

#### Scenario: Internal name equals a flutter_map name
- **WHEN** a library under `lib/src/` declares a name that `flutter_map` also exports, and no main library exports it
- **THEN** the API tests pass

#### Scenario: Application imports without hiding names
- **WHEN** an application imports `flutter_mapigrade`'s main library, `flutter_map`, `latlong2` and `flutter/material.dart` without a prefix or a `hide` combinator, and uses every name the main library exports
- **THEN** the application compiles without an ambiguous import

#### Scenario: Application imports mapigrade and latlong2
- **WHEN** an application imports `mapigrade`'s main library, `latlong2` and `flutter/material.dart` without a prefix or a `hide` combinator, and uses every name the main library exports, including `LatLng`
- **THEN** the application compiles without an ambiguous import

#### Scenario: Exported widget without the prefix
- **WHEN** a main library exports a subclass of `Widget` whose name doesn't start with `Mapigrade`
- **THEN** the API test of that package fails and states the name

### Requirement: Exported types are closed to applications
Applications SHALL NOT be able to extend, implement or mix in a type that either package declares and its main library exports. A type that a main library re-exports from a package outside this repository, such as `LatLng`, keeps the modifiers that its package gives it. The packages MAY add members to the exported types that they declare, and subclasses of `MapigradeException`, without breaking an application that compiled before. Neither package SHALL extend, implement or mix in a type that the other package declares.

#### Scenario: Application extends an exported type
- **WHEN** application code declares a class that extends or implements `MapigradeLayer`, `LayerAlignment`, `MapigradeController` or `MapigradeException`
- **THEN** the code doesn't compile

#### Scenario: A new kind of failure
- **WHEN** a later version of `mapigrade` adds a subclass of `MapigradeException`
- **THEN** application code that switches over the type of a `MapigradeException` must already handle other types, so it compiles and runs unchanged

#### Scenario: Re-exported type of another package
- **WHEN** the API test of `mapigrade` checks that the exported classes are final, and the main library exports `LatLng`, which `latlong2` declares without `final`
- **THEN** the API test passes
