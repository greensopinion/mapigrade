## MODIFIED Requirements

### Requirement: Touch gestures
With every part of the gesture options on, touch input SHALL pan the map with one or two fingers, zoom with a pinch, turn the bearing with a twist, change the pitch with two fingers moving up or down together, zoom in by one level with a double tap, and zoom out by one level with a two-finger tap. A release while panning, zooming, turning or tilting fast enough SHALL glide on. The glide SHALL decay as the platform's scroll views do: on iOS, macOS and web by friction with a half-life of 346 ms, and on Android by the FFI's curve model with Android's fling defaults. A bearing within 7 degrees of north when a gesture ends SHALL snap to north. While the snap to north is on, a twist SHALL turn the bearing by less than the angle of the fingers when the bearing is within 12 degrees of north, and without a jump where this resistance begins and ends.

#### Scenario: Pitch with two fingers
- **WHEN** the user moves two fingers up together on the map
- **THEN** the camera's pitch increases, and is at most the maximum pitch of the camera limits when the camera has come to rest

#### Scenario: Fling
- **WHEN** the user flings the map
- **THEN** the map keeps panning after the finger lifts and slows down until it stops

#### Scenario: Snap to north
- **WHEN** the user twists the map to a bearing of 5 degrees and lifts the fingers
- **THEN** the bearing eases to 0

#### Scenario: Resistance near north
- **WHEN** the user twists the map across north with the snap to north on, and then the same twist is made with the snap to north off
- **THEN** within 12 degrees of north the bearing changes by less per degree of the twist in the first case than in the second

### Requirement: Gesture options
`MapigradeMap` SHALL take `MapigradeGestures`, which turns each of these on or off: pan, zoom, rotate, pitch, glides, double-tap zoom, two-finger-tap zoom, the snap to north and the keyboard. All are on by default. The snap to north also turns the resistance near north on or off, which the requirement "Touch gestures" describes. A part that is off SHALL NOT move the camera, and its input SHALL go to other recognizers. When the application rebuilds the widget with different options, the new options SHALL apply from the next input.

#### Scenario: Rotation off
- **WHEN** rotate is off and the user twists two fingers on the map
- **THEN** the bearing doesn't change

#### Scenario: Double-tap zoom off
- **WHEN** double-tap zoom is off and the user double-taps the map
- **THEN** the zoom doesn't change, and `onTap` is called for each tap

#### Scenario: Snap to north off
- **WHEN** the snap to north is off and the user twists the map from a bearing of 10 degrees to 5 degrees and lifts the fingers
- **THEN** the bearing follows the twist without resistance and stays at 5 degrees, within 0.5 degrees
