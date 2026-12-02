## MODIFIED Requirements

### Requirement: Desktop input
On macOS, a two-finger scroll on a trackpad SHALL pan the map, and a trackpad pinch SHALL zoom and turn it, each gliding on when the fingers lift. A mouse wheel SHALL zoom by a third of a level per wheel detent around the pointer, and SHALL NOT also scroll an enclosing scrollable. A drag with the right mouse button, or with the left button while Ctrl is held, SHALL turn the bearing with sideways movement and change the pitch with up and down movement. A drag while Shift is held SHALL draw a rectangle that the map shows, and the map SHALL zoom to the rectangle when the button is released. A double click while Shift is held SHALL zoom out by one level. While the map has keyboard focus, the arrow keys SHALL pan by 100 logical pixels, `+` and `-` SHALL zoom by one level, and Shift with the left and right arrows SHALL turn the bearing by 15 degrees and with the up and down arrows change the pitch by 10 degrees. A click on the map SHALL give it keyboard focus.

#### Scenario: Trackpad scroll
- **WHEN** the user scrolls with two fingers on a Mac trackpad over the map
- **THEN** the map pans and the zoom doesn't change

#### Scenario: Trackpad scroll glides
- **WHEN** the user scrolls with two fingers on a Mac trackpad over the map and lifts the fingers while they move
- **THEN** the map keeps panning in the direction of the scroll after the fingers lift, slows down and stops

#### Scenario: Mouse wheel
- **WHEN** the user turns a mouse wheel by three detents toward zooming in, with the pointer over a coordinate
- **THEN** the zoom increases by one level, and the coordinate stays under the pointer

#### Scenario: Box zoom
- **WHEN** the user drags a rectangle with Shift held and releases the button
- **THEN** the map shows the rectangle while dragging, and afterwards the camera shows the rectangle's area

#### Scenario: Keyboard
- **WHEN** the user clicks the map and presses the right arrow key
- **THEN** the map pans by 100 logical pixels
