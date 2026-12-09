## ADDED Requirements

### Requirement: Style access on web
On web, `MapigradeController` SHALL meet the requirements "Style access", "Root properties", "Layer properties", "Global-state properties", "Lifetime of style changes" and "Style failures" as on the other platforms, for a `MapigradeMap`.

#### Scenario: Layer property on web
- **WHEN** in Chrome the application sets the `visibility` of a style layer to `none` and reads it back
- **THEN** the map no longer draws the layer, and the value read back is `none`

#### Scenario: Rejected property on web
- **WHEN** in Chrome the application sets a property that the layer doesn't have
- **THEN** the call fails with the same exception type as on the other platforms
