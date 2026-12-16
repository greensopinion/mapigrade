# package-api Specification

## Purpose

Defines the Dart API that the package offers to applications: which names the main library exports, the rule for naming them, how applications may use the exported types, and how the package's own tests reach internal code without making it API.

## Requirements

### Requirement: Exported names
The repository SHALL publish two packages, each with one public library:

- `package:mapigrade/mapigrade.dart`, for applications that display a MapLibre map without depending on `flutter_map`. It SHALL export exactly these names:
  - shared with `flutter_mapigrade`: `MapigradeController`, `MapigradeAttribution`, `MapigradeException`, `MapigradeLoadException`, `MapigradeRenderException`, `MapigradeCreateException`, `MapigradeQueryException`, `MapigradeOverlayException`, `MapigradeOverlayFailure`, `MapigradeStyle`, `MapigradeStyleException`, `MapigradeStyleFailure`, `HttpHeaderRule`, `MapigradeMetrics`, `MapigradeMetricsSnapshot`, `QueriedFeature`, `MapigradePolyline`, `MapigradePolylineLayer`, `MapigradeStyleOverlay`, `OverlayPlacement`, `OverlaySource`, `OverlayStyleImage` and `StyleSource`;
  - for `MapigradeMap`: `MapigradeMap`, `Mapigrade`, `MapigradeCameraController`, `MapigradeCamera`, `CameraChange`, `CameraChangeSource`, `CameraTransitionOutcome`, `CameraLimits`, `GeoBounds`, `MapigradeGestures`, `MapigradeTap`, `MapigradeFrame`, `MapigradeMarkers`, `MapigradeMarker` and `MarkerAlignment`;
  - re-exported from `package:latlong2/latlong.dart`: `LatLng`, the type of the coordinates in the API, so that an application that imports only this library can name it.
- `package:flutter_mapigrade/flutter_mapigrade.dart`, for applications that display the map in a `flutter_map` map. It SHALL export exactly `MapigradeLayer` and `LayerAlignment`, and the twenty-three names that `mapigrade` shares with it, which it re-exports from `mapigrade`. It SHALL NOT export `LatLng`.

Every export directive of either library SHALL list the names it exports. Neither package SHALL contain another library outside `lib/src/`, except its experimental library, which the requirement "Experimental libraries" describes.

#### Scenario: Export namespace
- **WHEN** the API test of `mapigrade` resolves its main library
- **THEN** the names the library exports are exactly the thirty-nine names above, and each export directive lists the names it exports

#### Scenario: Export namespace of flutter_mapigrade
- **WHEN** the API test of `flutter_mapigrade` resolves its main library
- **THEN** the names the library exports are exactly the twenty-five names above, and each of the twenty-three shared names is the declaration that `mapigrade` exports

#### Scenario: Declaration added to an exported file
- **WHEN** a developer adds a top-level declaration to a source file that a main library exports from, without adding its name to that export's list
- **THEN** the name is not exported, and the API test passes

#### Scenario: No other public library
- **WHEN** the API test of each package lists the Dart files under `lib/` outside `lib/src/`
- **THEN** the only files are `lib/mapigrade.dart` and `lib/experimental.dart` in `mapigrade`, and `lib/flutter_mapigrade.dart` and `lib/experimental.dart` in `flutter_mapigrade`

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

### Requirement: Internal library for the package's tests
Each package SHALL provide what its test harness and tests need, and the main library doesn't export, through one library under `lib/src/`: `mapigrade` the map controller, the view and the test hooks, and `flutter_mapigrade` the internal layer widget and the measurement helpers of the layer. These libraries SHALL NOT be API: the naming rule doesn't apply to them, and they MAY change in any version. The test harness SHALL import each package's internals only through that package's one library.

#### Scenario: Test harness imports internals
- **WHEN** the test harness needs the map controller, the internal layer widget, a test hook or a measurement helper
- **THEN** it imports `package:mapigrade/src/testing.dart` or `package:flutter_mapigrade/src/testing.dart`, and no other library under `src/` of either package

### Requirement: Example uses the public library only
Each package SHALL include an example app that imports only the package's main library and runs on each supported platform. `packages/flutter_mapigrade/example/` SHALL display the map as the base layer of a `flutter_map` map with a marker above it, and SHALL show the style's attribution from `MapigradeController.attribution` with `flutter_map`'s `RichAttributionWidget`, each entry with a link opening that link. `packages/mapigrade/example/` SHALL display a `MapigradeMap` with a pitched initial camera and a `MapigradeMarker`, and SHALL NOT depend on `flutter_map`.

#### Scenario: Example imports
- **WHEN** the examples' Dart files are inspected
- **THEN** the `flutter_mapigrade` example imports `package:flutter_mapigrade/flutter_mapigrade.dart` and no other library of either package, and the `mapigrade` example imports `package:mapigrade/mapigrade.dart` and no other library of `mapigrade`

#### Scenario: Example runs
- **WHEN** each example is built and run on macOS, on the iOS simulator and on the Android emulator
- **THEN** on each platform the map appears below the marker, and the marker is at the coordinate it is placed at

#### Scenario: Example shows the attribution
- **WHEN** the `flutter_mapigrade` example has loaded its style
- **THEN** its attribution shows the entries of the style's sources

### Requirement: Integration library for flutter_mapigrade
`mapigrade` SHALL provide what `flutter_mapigrade` needs and `mapigrade`'s main library doesn't export, such as the map controller that the internal layer widget drives and attaching a `MapigradeController` to a map, through one library under `lib/src/`. That library SHALL NOT be API: the naming rule doesn't apply to it, it MAY change in any version, and `mapigrade`'s README SHALL state that applications must not import it. `flutter_mapigrade` SHALL import `mapigrade`'s internals only through that library, and MAY also import `mapigrade`'s experimental library, and SHALL depend on `mapigrade` with the range from its own version to the next patch version, such as `>=0.2.0 <0.2.1`, which allows no other release of `mapigrade`. Both packages SHALL always have the same version.

#### Scenario: flutter_mapigrade imports mapigrade internals
- **WHEN** the Dart files of `flutter_mapigrade` under `lib/` are inspected
- **THEN** they import `package:mapigrade/mapigrade.dart`, `package:mapigrade/experimental.dart` and `package:mapigrade/src/integration.dart`, and no other library of `mapigrade`

#### Scenario: Version constraint
- **WHEN** `flutter_mapigrade`'s `pubspec.yaml` is read
- **THEN** its constraint on `mapigrade` is the range from the version of `flutter_mapigrade` to the next patch version, and the version of `mapigrade` equals the version of `flutter_mapigrade`

#### Scenario: Versions disagree
- **WHEN** the version of either package, or `flutter_mapigrade`'s constraint on `mapigrade`, differs from the others
- **THEN** a unit test fails and names the value that differs

### Requirement: Argument errors
Every exported API SHALL report an error that the application's code causes as follows:
- Where a Dart type can rule an error out, the API SHALL use that type instead of a runtime check, for example separate constructors instead of a parameter of type `Object`.
- An error that Dart can detect when the call is made or the widget is built SHALL throw in every build, debug, profile and release, and SHALL NOT be checked only by an assertion. A constructor SHALL throw an `ArgumentError` that names the argument when its own arguments are enough to detect the error. A constructor that is `const` SHALL stay `const`; the widget that receives the value SHALL throw the `ArgumentError`, naming the argument, when it is inserted into the tree or rebuilt with the value. A widget SHALL throw a `StateError` when it is inserted into the tree or rebuilt and its position in the tree or the state of another widget makes the call invalid, such as a widget that must be below a map widget; a controller that another map widget has is the exception, which the `feature-query` requirement "Map controller" describes. A method SHALL throw, or SHALL complete its `Future` with, an `ArgumentError` or a `StateError`, as its class documents for all its methods.
- An error that depends on what the map loaded or on MapLibre's response, and that Dart can't detect when the call is made, SHALL be reported through the map widget's failure handler, as the `map-layer` requirement "Failure reporting" describes, or through the `Future` of the call that caused it.

Checks that the first two items require SHALL cost no more than linear time in the number of arguments, IDs or list entries; they SHALL NOT decode or walk JSON values or data. Assertions SHALL be used only for invariants of the package's own code.

#### Scenario: Invalid argument in a release build
- **WHEN** a release build creates a `MapigradePolyline` with a negative `strokeWidth`
- **THEN** the constructor throws an `ArgumentError` that names `strokeWidth`

#### Scenario: Value of a const constructor checked by its widget
- **WHEN** a release build places a `MapigradeMarkers` with a `const MapigradeMarker` whose altitude is `double.infinity`
- **THEN** the `MapigradeMarkers` throws an `ArgumentError` that names `altitude` when it is inserted into the tree, and Flutter reports it at the `MapigradeMarkers`

#### Scenario: Widget in the wrong place in a release build
- **WHEN** a release build places a `MapigradeMarkers` that isn't below a `MapigradeMap`
- **THEN** it throws a `StateError` when it is inserted into the tree, and Flutter reports it at the `MapigradeMarkers`

#### Scenario: Error that depends on the loaded style
- **WHEN** an overlay's placement names a layer that the loaded style doesn't have
- **THEN** nothing throws, and the map widget's failure handler receives the failure

### Requirement: Style JSON values
An exported API that takes a whole MapLibre style document SHALL take it as a `String` of JSON text. An exported API that takes a part of a style, such as a source, a layer, a property value, a filter or an expression, SHALL take it as a Dart JSON value: null, a `bool`, a `num`, a `String`, a `List` of JSON values, or a `Map` with `String` keys and JSON values. An API SHALL NOT take a part of a style as JSON text.

#### Scenario: Style document
- **WHEN** an application gives a map widget a style document that it loaded from an asset
- **THEN** it passes the text to `StyleSource.json`

#### Scenario: Filter
- **WHEN** an application queries features with a filter
- **THEN** it passes the filter as a `List`, for example `['==', ['get', 'class'], 'primary']`

### Requirement: Change detection of application data
When a widget is rebuilt, it SHALL decide whether a value that the application gave it changed as follows: a value whose size depends on the application's data, such as GeoJSON data, a byte list or an image's bytes, SHALL be compared by identity, so that the application passes a new object to change it; any other value SHALL be compared with `==`, and an exported type of such values SHALL implement `==` and `hashCode` as value equality. The documentation of each parameter that is compared by identity SHALL state that a change made to the object in place isn't detected.

#### Scenario: Equal values rebuilt
- **WHEN** an application rebuilds a `MapigradePolylineLayer` with a new list of new `MapigradePolyline` values that are equal to the values it had
- **THEN** the polyline layer sends nothing to the map

### Requirement: Experimental libraries
Each package SHALL have one experimental library: `package:mapigrade/experimental.dart` SHALL export exactly `ExperimentalMapOptions`, and `package:flutter_mapigrade/experimental.dart` SHALL re-export exactly that declaration from `mapigrade`. The rules of the requirements "Naming rule for exported names" and "Exported types are closed to applications" SHALL apply to the names that the experimental libraries export. The main libraries SHALL NOT export these names.

#### Scenario: Export namespace of the experimental libraries
- **WHEN** the API test of each package resolves its experimental library
- **THEN** the library exports exactly `ExperimentalMapOptions`, and in `flutter_mapigrade` it is the declaration that `mapigrade` exports

#### Scenario: Application uses only the main library
- **WHEN** an application imports only `package:mapigrade/mapigrade.dart` and places a `MapigradeMap` without `experimental`
- **THEN** the application compiles, and the map has the default experimental options

#### Scenario: Application extends the options
- **WHEN** application code declares a class that extends or implements `ExperimentalMapOptions`
- **THEN** the code doesn't compile

### Requirement: Stability of experimental APIs
Each experimental library and `ExperimentalMapOptions` SHALL document that their names and fields can change or be removed in any release. A CHANGELOG entry for such a change SHALL be marked as experimental and SHALL NOT be marked **BREAKING**. `ExperimentalMapOptions` SHALL implement `==` and `hashCode` as value equality.

#### Scenario: Field removed in a later release
- **WHEN** a later release removes a field of `ExperimentalMapOptions`
- **THEN** its CHANGELOG entry is marked as experimental and not **BREAKING**, and the version follows the package's rules for a release without a breaking change

#### Scenario: Equal options
- **WHEN** an application compares two `ExperimentalMapOptions` with the same `terrainDrapeMemoryLimitBytes`
- **THEN** they are equal and have the same `hashCode`
