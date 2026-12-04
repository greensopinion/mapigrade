## ADDED Requirements

### Requirement: Complete frames after a wake
A complete frame is a frame for which MapLibre reports that every source the frame's camera needs has finished loading, including sources whose data failed to load. After a map wakes, the system SHALL NOT display a frame that is not complete, until it has displayed the first complete frame after the wake, or until 2 s have passed since the wake. After either, the system SHALL display frames as it renders them. Until the system displays the first frame after the wake, Flutter SHALL display the kept frame of a map that was hidden in its shown application, and no map frame otherwise. A feature query that Dart sends after the wake SHALL read a frame that the system displays.

#### Scenario: Overlay in the first frame after the wake
- **WHEN** a map with a polyline overlay sleeps and wakes, on a device on which laying out the overlay again takes longer than rendering a frame
- **THEN** the first frame that Flutter displays after the wake draws the overlay

#### Scenario: Kept frame until the first complete frame
- **WHEN** a map that is hidden in its shown application is shown again
- **THEN** Flutter displays the kept frame until the first complete frame after the wake, and displays no frame that the map rendered between the two

#### Scenario: Source that doesn't finish loading
- **WHEN** a map wakes, and a tile that its camera needs doesn't finish loading within 2 s after the wake
- **THEN** about 2 s after the wake, Flutter displays a frame with the most recent camera, drawn with the data the map has loaded

#### Scenario: Feature query right after the wake
- **WHEN** Dart sends a feature query at the position of a polyline overlay immediately after the map wakes
- **THEN** the result includes the overlay's feature
