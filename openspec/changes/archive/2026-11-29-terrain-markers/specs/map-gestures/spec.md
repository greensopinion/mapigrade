## MODIFIED Requirements

### Requirement: Taps
`MapigradeMap` SHALL call `onTap` for a tap, `onLongPress` for a press held still for 500 ms, and `onSecondaryTap` for a click of the right mouse button without a drag, each with a `MapigradeTap` that has the logical position relative to the widget's top-left corner and the coordinate at that position on the displayed frame's ground, terrain included. The FFI's gesture recognizer SHALL decide what is a tap, so that a press that pans the map is not a tap. When double-tap zoom is on, `onTap` SHALL be called only after the time for a second tap has passed without one, and a double tap SHALL NOT call `onTap`. When double-tap zoom is off, `onTap` SHALL be called when the tap lifts.

#### Scenario: Tap gives a coordinate
- **WHEN** the camera is at rest with pitch 45 and the user taps the map
- **THEN** `onTap` receives the tap's position and the coordinate that the displayed frame draws there, within 1 logical pixel

#### Scenario: Tap on terrain
- **WHEN** the style has terrain, the camera is at rest with pitch 60, and the user taps a mountainside
- **THEN** `onTap` receives the coordinate that the displayed frame draws at the tap on the mountainside, within the distance that 1 logical pixel covers there

#### Scenario: Double tap doesn't tap
- **WHEN** double-tap zoom is on and the user double-taps the map
- **THEN** the map zooms in and `onTap` isn't called

#### Scenario: Pan isn't a tap
- **WHEN** the user presses, drags the map and lifts
- **THEN** `onTap` isn't called
