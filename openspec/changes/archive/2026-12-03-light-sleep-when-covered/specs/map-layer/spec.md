## ADDED Requirements

### Requirement: Map hidden in the application
The layer SHALL tell the system that its map is hidden in the application while Flutter disables tickers for the layer, as for a route that an opaque route covers, or while `Visibility.of` reports the layer's context as not visible, as for a child of an `IndexedStack` that the stack doesn't show. It SHALL tell the system that its map is shown when neither applies. The map then sleeps and wakes as the `map-texture` requirement "Maps hidden in a shown application sleep" describes. The layer SHALL NOT have an option that turns this off. A route that doesn't cover the layer's route opaquely, such as a dialog, SHALL NOT make the map hidden.

#### Scenario: Page pushed over the flutter_map map
- **WHEN** the application pushes an opaque page over the route that contains a `flutter_map` map with the layer, and the push transition ends
- **THEN** the map sleeps, and when the page is popped the layer displays the frame it displayed before the push until the map displays a frame with the most recent camera

#### Scenario: Dialog over the flutter_map map
- **WHEN** the application shows a dialog over the route that contains a `flutter_map` map with the layer
- **THEN** the map doesn't sleep

#### Scenario: Children while the map is hidden
- **WHEN** the map of a layer with children wakes after it was hidden in the application
- **THEN** the layer draws its children at the camera of the frame it displays, including the kept frame
