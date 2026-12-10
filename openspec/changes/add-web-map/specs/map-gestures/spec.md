## MODIFIED Requirements

### Requirement: Touch gestures
With every part of the gesture options on, touch input SHALL pan the map with one or two fingers, zoom with a pinch, turn the bearing with a twist, change the pitch with two fingers moving up or down together, zoom in by one level with a double tap, and zoom out by one level with a two-finger tap. A release while panning, zooming, turning or tilting fast enough SHALL glide on. The glide SHALL decay as the platform's scroll views do: on iOS, macOS and web by friction with a half-life of 346 ms, and on Android by the FFI's curve model with Android's fling defaults. A bearing within 7 degrees of north when a gesture ends SHALL snap to north.

#### Scenario: Pitch with two fingers
- **WHEN** the user moves two fingers up together on the map
- **THEN** the camera's pitch increases, up to the maximum pitch of the camera limits

#### Scenario: Fling
- **WHEN** the user flings the map
- **THEN** the map keeps panning after the finger lifts and slows down until it stops

#### Scenario: Snap to north
- **WHEN** the user twists the map to a bearing of 5 degrees and lifts the fingers
- **THEN** the bearing eases to 0


## ADDED Requirements

### Requirement: Browser input
On web, `MapigradeMap` SHALL take the input that the browser reports to Flutter: touch as the requirement "Touch gestures" describes, a mouse drag with the left button SHALL pan the map, and the mouse wheel, the right-button drag, the Shift-drag box zoom, the Shift-double-click and the keyboard SHALL act as the requirement "Desktop input" describes for macOS. A mouse wheel SHALL NOT scroll the page while the pointer is over the map. A right click or a Ctrl-click over the map SHALL NOT open the browser's context menu. A two-finger scroll on a trackpad SHALL zoom the map as the mouse wheel does, because Flutter web can't reliably tell the two apart, and a trackpad pinch SHALL zoom it around the pinch in every browser. In Safari, which reports a pinch's rotation to the page, a trackpad pinch SHALL also turn the map; Chrome and Firefox don't report it, and there a pinch doesn't turn the map. Every input that moves the camera in Chrome or Firefox SHALL also move it in Safari.

#### Scenario: Mouse drag in a browser
- **WHEN** in Chrome, Safari or Firefox on the reference Mac the user drags the map with the left mouse button
- **THEN** the map pans, and the coordinate under the pointer when it went down is under the pointer after the drag, within 1 logical pixel

#### Scenario: Wheel zoom in a browser
- **WHEN** in a browser the user turns a mouse wheel by three detents toward zooming in, with the pointer over a coordinate
- **THEN** the zoom increases by one level, the coordinate stays under the pointer, and the page doesn't scroll

#### Scenario: Trackpad pinch in a browser
- **WHEN** in Chrome, Safari or Firefox on the reference Mac the user pinches on the trackpad over the map
- **THEN** the map zooms around the pinch, and the page doesn't zoom

#### Scenario: Trackpad twist in Safari
- **WHEN** in Safari on the reference Mac the user turns two fingers on the trackpad over the map
- **THEN** the map's bearing turns with the fingers

#### Scenario: Trackpad scroll in a browser
- **WHEN** in Chrome, Safari or Firefox on the reference Mac the user scrolls up or down with two fingers on the trackpad over the map
- **THEN** the map zooms around the pointer, and the page doesn't scroll

#### Scenario: Keyboard in a browser
- **WHEN** in a browser the user clicks the map and presses the right arrow key
- **THEN** the map pans by 100 logical pixels
