## MODIFIED Requirements

### Requirement: Map widget
`mapigrade` SHALL provide `MapigradeMap`, a widget that displays a map style in its full size through a Flutter `Texture`, as the `map-texture` capability describes. It SHALL take a `StyleSource`, an initial camera, camera limits, gesture options, an optional `MapigradeController`, an optional `MapigradeCameraController`, header rules, an optional `MapigradeMetrics`, callbacks for a loaded style and for failures, the tap callbacks of the `map-gestures` capability, and children drawn above the map. It SHALL NOT depend on `flutter_map`. Header rules, `asset://` URLs and the Android network security configuration SHALL behave as the `map-layer` requirements "HTTP headers", "Flutter assets" and "Android network security configuration" describe for `MapigradeLayer`. Failures SHALL be reported as the `map-layer` requirement "Failure reporting" describes, with the types `MapigradeLoadException`, `MapigradeRenderException`, `MapigradeCreateException` and `MapigradeOverlayException`. The metrics object SHALL behave as the `map-layer` requirement "Metrics" describes for the layer.

#### Scenario: Map displayed
- **WHEN** an application places a `MapigradeMap` with a style URL and an initial camera
- **THEN** the widget shows the style at that camera once the style has loaded, and `onStyleLoaded` is called once

#### Scenario: Style changed
- **WHEN** the application rebuilds the widget with a different style URL
- **THEN** the map keeps its camera and shows the new style, and `onStyleLoaded` is called again

#### Scenario: Style fails to load
- **WHEN** the style URL can't be loaded
- **THEN** the failure callback receives one `MapigradeLoadException`, and the application keeps running

#### Scenario: No flutter_map
- **WHEN** an application that depends only on `mapigrade` places a `MapigradeMap`
- **THEN** `flutter_map` isn't in the application's dependency graph

#### Scenario: Overlay failure in a MapigradeMap
- **WHEN** a `MapigradeMap` has a style overlay in its children with a layer that names a source that neither the style nor a style overlay has
- **THEN** the failure callback receives one `MapigradeOverlayException` with the failure `sourceMissing`
