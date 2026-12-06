## MODIFIED Requirements

### Requirement: Exported names
The repository SHALL publish two packages, each with one public library:

- `package:mapigrade/mapigrade.dart`, for applications that display a MapLibre map without depending on `flutter_map`. It SHALL export exactly these names:
  - shared with `flutter_mapigrade`: `MapigradeController`, `MapigradeAttribution`, `MapigradeException`, `MapigradeLoadException`, `MapigradeRenderException`, `MapigradeCreateException`, `MapigradeQueryException`, `MapigradeOverlayException`, `MapigradeOverlayFailure`, `MapigradeStyle`, `MapigradeStyleException`, `MapigradeStyleFailure`, `HttpHeaderRule`, `MapigradeMetrics`, `MapigradeMetricsSnapshot`, `QueriedFeature`, `MapigradePolyline`, `MapigradePolylineLayer`, `MapigradeStyleOverlay`, `OverlayPlacement`, `OverlaySource`, `OverlayStyleImage` and `StyleSource`;
  - for `MapigradeMap`: `MapigradeMap`, `Mapigrade`, `MapigradeCameraController`, `MapigradeCamera`, `CameraChange`, `CameraChangeSource`, `CameraTransitionOutcome`, `CameraLimits`, `GeoBounds`, `MapigradeGestures`, `MapigradeTap`, `MapigradeFrame`, `MapigradeMarkers`, `MapigradeMarker` and `MarkerAlignment`;
  - re-exported from `package:latlong2/latlong.dart`: `LatLng`, the type of the coordinates in the API, so that an application that imports only this library can name it.
- `package:flutter_mapigrade/flutter_mapigrade.dart`, for applications that display the map in a `flutter_map` map. It SHALL export exactly `MapigradeLayer` and `LayerAlignment`, and the twenty-three names that `mapigrade` shares with it, which it re-exports from `mapigrade`. It SHALL NOT export `LatLng`.

Every export directive of either library SHALL list the names it exports. Neither package SHALL contain another library outside `lib/src/`.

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
- **THEN** the only file is `lib/mapigrade.dart` in `mapigrade` and `lib/flutter_mapigrade.dart` in `flutter_mapigrade`

#### Scenario: Both packages imported
- **WHEN** an application imports both main libraries without a prefix or a `hide` combinator, and uses every shared name
- **THEN** the application compiles without an ambiguous import

#### Scenario: Application imports only mapigrade
- **WHEN** an application that doesn't depend on `latlong2` imports `package:mapigrade/mapigrade.dart` and creates a `MapigradeCamera` with a `LatLng` center
- **THEN** the application compiles
