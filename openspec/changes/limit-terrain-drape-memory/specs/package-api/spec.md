## ADDED Requirements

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

## MODIFIED Requirements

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
