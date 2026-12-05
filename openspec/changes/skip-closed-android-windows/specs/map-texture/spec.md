## MODIFIED Requirements

### Requirement: Surface replacement and removal on Android
On Android, when the application's Flutter activity stops, the system SHALL stop rendering into the surface whose buffers Flutter displays and release it, before the activity's stop callback returns. While the activity is stopped, the system SHALL NOT render. When the activity starts again, the system SHALL render the next frame into a new surface with the most recent camera, without recreating the map or loading its style again. After a resize, the system SHALL render the next frame into a surface of the new physical size, without recreating the map, its style or its loaded tiles. When a later resize or start replaces a surface before the system renders into it, the system SHALL NOT report a render error for the replaced surface.

#### Scenario: Surface removed under memory pressure
- **WHEN** Android reports a trim memory level of `TRIM_MEMORY_BACKGROUND` while the application is in the background, and the application then returns to the foreground
- **THEN** the application does not crash, no render error is reported, and after the return a frame with the most recent camera is displayed without the style being loaded again

#### Scenario: Activity stops and starts
- **WHEN** on Android the application's Flutter activity stops and starts again while the map shows a loaded style
- **THEN** no render error is reported, and after the start a frame with the most recent camera is displayed without the style being loaded again

#### Scenario: Resize replaces the surface
- **WHEN** the map widget is resized on Android
- **THEN** the map renders into a surface of the new physical size, and frames after the resize fill the widget without stretching

#### Scenario: Resizes in quick succession
- **WHEN** on Android Dart resizes the map several times in a row, without waiting for a frame between the resizes
- **THEN** no render error is reported, and the map renders the next frame into a surface of the last physical size
