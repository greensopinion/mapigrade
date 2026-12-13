## ADDED Requirements

### Requirement: Size changes of a map with terrain
While a pitched map that displays terrain gets a new size in each Flutter frame, as when an application animates the height of the map widget, the system SHALL keep rendering the map, the application SHALL NOT crash, and the system SHALL NOT report a render error. After the last size change, the system SHALL display a frame of the last size. This applies on every platform, including Android devices with an Adreno GPU, whose driver crashed in `eglSwapBuffers` during such an animation.

#### Scenario: Height animation of a pitched map with terrain
- **WHEN** a map that displays terrain at a pitch of 60° gets a new height in each Flutter frame of an animation of 320 ms, first larger and then smaller
- **THEN** the application doesn't crash, no render error is reported, and after the animation the map displays a frame of the last size that shows the terrain

#### Scenario: Route playback on a Galaxy Z Flip8
- **WHEN** on a Galaxy Z Flip8 with Android 17 a map with terrain and hillshade at a pitch of 65° shrinks from the height of the page to 400 logical pixels in 320 ms, with a new size in each Flutter frame, 30 times in succession
- **THEN** the application doesn't crash
