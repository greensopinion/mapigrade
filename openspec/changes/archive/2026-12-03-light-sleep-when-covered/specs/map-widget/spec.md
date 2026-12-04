## ADDED Requirements

### Requirement: Map hidden in the application
`MapigradeMap` SHALL tell the system that its map is hidden in the application while Flutter disables tickers for the widget, as for a route that an opaque route covers, or while `Visibility.of` reports the widget's context as not visible, as for a child of an `IndexedStack` that the stack doesn't show. It SHALL tell the system that its map is shown when neither applies. The map then sleeps and wakes as the `map-texture` requirement "Maps hidden in a shown application sleep" describes. The widget SHALL NOT have an option that turns this off. A route that doesn't cover the widget's route opaquely, such as a dialog, SHALL NOT make the map hidden.

#### Scenario: Page pushed over the map
- **WHEN** the application pushes an opaque page over the route that contains a `MapigradeMap`, and the push transition ends
- **THEN** the map sleeps, and when the page is popped the widget displays the frame it displayed before the push until the map displays a frame with the most recent camera

#### Scenario: Dialog over the map
- **WHEN** the application shows a dialog over the route that contains a `MapigradeMap`
- **THEN** the map doesn't sleep

#### Scenario: Tab not shown
- **WHEN** a `MapigradeMap` is a child of an `IndexedStack`, and the application shows another child of the stack
- **THEN** the map sleeps, and wakes when the application shows its child again
