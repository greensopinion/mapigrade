## ADDED Requirements

### Requirement: Queries and feature state on web
On web, `MapigradeController` SHALL meet the requirements "Query at a point", "Query in a screen rectangle", "Queries aligned with the displayed map frame", "Query options", "Query results" and "Feature state" as on the other platforms, for a `MapigradeMap`.

#### Scenario: Tap query on web
- **WHEN** in Chrome the user taps a POI of the style, and the application queries the features at the tap's position
- **THEN** the result contains the POI's feature with its source and source layer

#### Scenario: Feature state kept across a style load on web
- **WHEN** in Chrome the application sets a feature state and the style is loaded again
- **THEN** a query of the feature reports the state, and the style draws the feature with it
