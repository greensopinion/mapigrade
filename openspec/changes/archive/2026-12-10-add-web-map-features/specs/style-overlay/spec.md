## ADDED Requirements

### Requirement: Style overlays on web
On web, a `MapigradeStyleOverlay` in the children of a `MapigradeMap` SHALL meet the requirements "Overlay sources", "Overlay style images", "Overlay style layers", "Overlay IDs", "Collisions with the loaded style", "Sources that layers name", "Placement and order of style overlays", "Style overlays across style loads", "Style overlay updates", "Overlay failures" and "Values that can't be encoded as JSON" as on the other platforms.

#### Scenario: GeoJSON overlay on web
- **WHEN** in Chrome an application places a style overlay with a GeoJSON source and a circle layer in the children of a `MapigradeMap`, and then replaces the source's data
- **THEN** the map draws the circles of the new data, without removing the source

#### Scenario: Overlay failure on web
- **WHEN** in Chrome a style overlay has a layer that names a source that neither the style nor a style overlay has
- **THEN** the failure callback receives one `MapigradeOverlayException` with the failure `sourceMissing`
