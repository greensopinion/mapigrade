## MODIFIED Requirements

### Requirement: Map controller
`mapigrade` SHALL provide `MapigradeController`, which controls everything about a map except its camera: in this version, the feature queries, the feature state, the properties of the loaded style through its `style`, as the `style-properties` capability describes, and the attribution of the loaded style through its `attribution`, as the `attribution` capability describes. An application creates it and gives it to `MapigradeLayer` or to `MapigradeMap` through its `controller` parameter. A `MapigradeMap` SHALL take it alongside a `MapigradeCameraController`, without either controller extending the other. A controller SHALL be attached to at most one map widget at a time: it is attached while a widget that was given it is in the tree, and detached when that widget is removed from the tree or rebuilt with another controller or none. Giving one controller to a second widget while it is attached SHALL make the second widget throw a `StateError` from its build in the frame after the one in which it was inserted into the tree or rebuilt with the controller, when the first widget is still in the tree at the end of that frame, in every build. A controller that the application moves from one widget to another in one rebuild SHALL NOT make either widget throw. A query, feature-state or style call on a controller that is detached, or whose widget has no map because the map is not created yet or couldn't be created, SHALL fail with a `StateError`; a query or a style call SHALL fail by completing its `Future` with the error, and a feature-state call SHALL throw it. The `attribution` of such a controller SHALL be an empty list. A controller that is detached SHALL be attachable to a widget again.

#### Scenario: Query through the controller
- **WHEN** an application gives a controller to a `MapigradeLayer` whose map has displayed a frame, and calls a query on the controller
- **THEN** the query completes with the features of that layer's map

#### Scenario: Controller not attached
- **WHEN** an application calls a query on a controller that it hasn't given to a widget in the tree
- **THEN** the returned `Future` completes with a `StateError`

#### Scenario: Layer removed
- **WHEN** the layer that a controller is attached to is removed from the tree, and the application then calls a feature-state method on the controller
- **THEN** the call throws a `StateError`

#### Scenario: Controller moved to a new layer
- **WHEN** the application removes a layer and places a new layer with the same controller
- **THEN** queries on the controller return the features of the new layer's map

#### Scenario: Query through the controller of a MapigradeMap
- **WHEN** an application gives a controller to a `MapigradeMap` whose map has displayed a frame, and calls a query on the controller
- **THEN** the query completes with the features of that map

#### Scenario: Controller moved in one rebuild
- **WHEN** the application rebuilds the tree so that a `MapigradeMap` with a new key replaces one with the same controller
- **THEN** neither widget throws, and queries on the controller return the features of the new widget's map

#### Scenario: Controller given to two widgets
- **WHEN** a release build places two `MapigradeMap` widgets with the same controller
- **THEN** the widget that received the controller second throws a `StateError`, and Flutter reports it
