## ADDED Requirements

### Requirement: Polylines on web
On web, a `MapigradePolylineLayer` in the children of a `MapigradeMap` SHALL meet the requirements "Polyline model", "How a polyline is drawn", "Draw order of polylines", "Placement among the style's layers", "Order of several polyline layers", "Polylines across style loads", "Polyline updates" and "Polylines in MapigradeMap" as on the other platforms.

#### Scenario: Route below the labels on web
- **WHEN** in Chrome an application places a `MapigradePolylineLayer` with one polyline in the children of a `MapigradeMap`, with the default placement
- **THEN** the map draws the polyline below the style's first symbol layer

#### Scenario: Polyline kept across a style load on web
- **WHEN** in Chrome the application changes the style of a `MapigradeMap` that has a polyline layer
- **THEN** the polyline is drawn in the new style once it has loaded
