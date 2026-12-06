## MODIFIED Requirements

### Requirement: Camera controller
`mapigrade` SHALL provide `MapigradeCameraController`, which an application creates and gives to `MapigradeMap`. It SHALL be attached to at most one `MapigradeMap` at a time, as the `feature-query` requirement "Map controller" describes for `MapigradeController`, and calls on a detached controller, or before the map exists, SHALL fail with a `StateError`. It SHALL NOT extend or be extended by `MapigradeController`. Its `camera` SHALL be the camera of the frame that the widget displayed in the last Flutter frame it built, and SHALL be the initial camera before the first displayed frame.

#### Scenario: Camera of the displayed frame
- **WHEN** a gesture moves the camera and the application reads `camera` in a build
- **THEN** it equals the camera of the frame that the widget displays in that build

#### Scenario: Detached controller
- **WHEN** an application calls a camera command on a controller that isn't given to a widget in the tree
- **THEN** the returned `Future` completes with a `StateError`

#### Scenario: Camera controller given to two widgets
- **WHEN** a release build places two `MapigradeMap` widgets with the same `MapigradeCameraController`
- **THEN** the widget that received the controller second throws a `StateError`, and Flutter reports it
