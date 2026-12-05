## ADDED Requirements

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

## MODIFIED Requirements

### Requirement: Naming rule for exported names
Names that `flutter_mapigrade`'s main library exports, including the names it re-exports from `mapigrade`, SHALL NOT start with `Map`, `Camera`, `Tile`, `Marker`, `Polyline` or `Polygon`, except names that start with `Mapigrade`, and SHALL NOT equal a name exported by `package:flutter_map/flutter_map.dart`. Names that either main library exports SHALL NOT equal a name exported by `package:latlong2/latlong.dart`, `package:flutter/widgets.dart` or `package:flutter/material.dart`. The libraries are checked at the versions each package resolves. Names that a package doesn't export MAY equal names in those libraries. Every widget that either main library exports SHALL have a name that starts with `Mapigrade`.

#### Scenario: Exported name breaks the rule
- **WHEN** `flutter_mapigrade`'s main library exports a name that starts with one of the listed words and not with `Mapigrade`, or that equals a name exported by one of the listed libraries
- **THEN** the API test of `flutter_mapigrade` fails and states the name and the rule it breaks

#### Scenario: mapigrade export equals a widgets name
- **WHEN** `mapigrade`'s main library exports a name that equals a name exported by `latlong2`, `flutter/widgets` or `flutter/material`
- **THEN** the API test of `mapigrade` fails and states the name and the library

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

#### Scenario: Exported widget without the prefix
- **WHEN** a main library exports a subclass of `Widget` whose name doesn't start with `Mapigrade`
- **THEN** the API test of that package fails and states the name
