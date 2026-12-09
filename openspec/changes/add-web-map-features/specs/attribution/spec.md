## ADDED Requirements

### Requirement: Attribution on web
On web, `MapigradeController.attribution` SHALL meet the requirements "Attribution of the loaded style", "Attribution entries parsed from HTML" and "Attribution changes" as on the other platforms, for a `MapigradeMap`.

#### Scenario: Attribution of the style on web
- **WHEN** in Chrome a `MapigradeMap` loads a style whose sources have attribution
- **THEN** `MapigradeController.attribution` lists the sources' attribution in the order in which the map lists its sources
