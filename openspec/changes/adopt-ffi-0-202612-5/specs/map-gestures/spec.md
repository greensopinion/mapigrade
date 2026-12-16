## ADDED Requirements

### Requirement: Glide decay
On iOS and macOS a glide SHALL decay by friction with a half-life of 346 ms, as the platform's scroll views do. On Android and on web a glide SHALL decay as the FFI's default does. A pan released slower than 200 logical pixels per second SHALL NOT glide.

#### Scenario: Glide on iOS
- **WHEN** on iOS a pan is released at 1,000 logical pixels per second
- **THEN** the map glides on between 450 and 520 logical pixels before it stops

#### Scenario: Glide on Android
- **WHEN** on Android a pan is released at 1,000 logical pixels per second
- **THEN** the map glides on between 180 and 220 logical pixels before it stops

#### Scenario: Slow release
- **WHEN** a pan is released at 150 logical pixels per second
- **THEN** the map stops where the finger lifted

## MODIFIED Requirements

### Requirement: Touch gestures
With every part of the gesture options on, touch input SHALL pan the map with one or two fingers, zoom with a pinch, turn the bearing with a twist, change the pitch with two fingers moving up or down together, zoom in by one level with a double tap, and zoom out by one level with a two-finger tap. A release while panning, zooming, turning or tilting fast enough SHALL glide on. The glide SHALL decay as the requirement "Glide decay" describes. A bearing within 7 degrees of north when a gesture ends SHALL snap to north. While the snap to north is on, a twist SHALL turn the bearing by less than the angle of the fingers when the bearing is within 12 degrees of north, and without a jump where this resistance begins and ends.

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
