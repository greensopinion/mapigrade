## RENAMED Requirements

- FROM: `### Requirement: No rendering while the application is in the background`
- TO: `### Requirement: Maps sleep while the application is hidden`

## MODIFIED Requirements

### Requirement: Maps sleep while the application is hidden
A map SHALL sleep while its application is hidden: on iOS while the application is in the background, on Android while the Flutter activity of the engine that created the map is stopped, and on macOS while the application is hidden or the window of the engine that created the map is minimized. While a map sleeps, the system SHALL NOT submit GPU work for it, and SHALL release its render session, its display buffers and, on macOS and iOS, its Flutter texture registrations. On iOS, the system SHALL also make Flutter release the display buffers that Flutter's texture cache keeps for the map; on macOS, Flutter's texture cache MAY keep them. A map created while it would sleep SHALL sleep from its creation. Dart commands sent while a map sleeps SHALL be accepted, and SHALL take effect when the map wakes. The map's style, sources, overlays, feature state and camera SHALL be kept while it sleeps, and the style SHALL NOT be loaded again when it wakes. When the application is shown again, the map SHALL wake: the system SHALL attach a new render session, render a frame with the most recent camera, and display it. Until the first frame after the wake is displayed, the widget MAY show no map frame.

#### Scenario: Background during continuous camera changes
- **WHEN** the application is hidden while Dart changes the camera on every Flutter frame, and is shown again after 10 seconds
- **THEN** no map frames are rendered while the application is hidden, the application does not crash, no render error is reported, and frames resume after the application is shown

#### Scenario: Camera set while in the background
- **WHEN** Dart sets the camera while the map sleeps
- **THEN** after the map wakes, a frame reports that camera

#### Scenario: Overlays and feature state kept
- **WHEN** a map with a polyline overlay and a feature state sleeps and wakes
- **THEN** the first frame after the wake draws the overlay, feature queries report the feature state, and the style is not loaded again

#### Scenario: Dispose while in the background
- **WHEN** Dart disposes the map while it sleeps
- **THEN** the system releases the map's resources without deadlock, and no events follow the dispose

#### Scenario: Map created while the application is hidden
- **WHEN** Dart creates a map while the application is hidden, and the application is then shown
- **THEN** no GPU work is submitted for the map while the application is hidden, and after the application is shown the map displays a frame with its style

#### Scenario: Window minimized on macOS
- **WHEN** on macOS the window of the engine that created a map is minimized and then restored, while the application is shown
- **THEN** the map sleeps while the window is minimized, maps of engines whose windows are not minimized keep rendering, and the map displays a frame with the most recent camera after the window is restored

#### Scenario: Map memory released on the reference iPhone
- **WHEN** on the reference iPhone the test harness shows one full-screen map with a loaded style, and the application has been in the background for 12 seconds
- **THEN** the application's dirty shared memory, counted as `vm_map_freeze` counts it, is under 76 MB, and none of the map's display buffers is alive

### Requirement: Memory warnings release cached renderer resources
When the operating system reports memory pressure (a memory warning on iOS; on Android, a trim memory level of `TRIM_MEMORY_BACKGROUND` or higher, or low memory), the system SHALL ask the renderer of each map that does not sleep to release cached resources that it can rebuild. A map that sleeps has no renderer, and the system SHALL release nothing for it. The map SHALL continue to render and display frames afterwards.

#### Scenario: Memory warning during use
- **WHEN** the operating system reports memory pressure while a map is displayed
- **THEN** the application does not crash, and a later camera change produces a frame with that camera

#### Scenario: Memory warning while in the background
- **WHEN** the operating system reports memory pressure while the map sleeps, and the application is then shown again
- **THEN** no GPU work is submitted for the map while it sleeps, the application does not crash, and a later camera change produces a frame with that camera

### Requirement: Surface replacement and removal on Android
On Android, when the application's Flutter activity stops, the system SHALL stop rendering into the surface whose buffers Flutter displays and release it, before the activity's stop callback returns. While the activity is stopped, the system SHALL NOT render. When the activity starts again, the system SHALL render the next frame into a new surface with the most recent camera, without recreating the map or loading its style again. After a resize, the system SHALL render the next frame into a surface of the new physical size, without recreating the map, its style or its loaded tiles.

#### Scenario: Surface removed under memory pressure
- **WHEN** Android reports a trim memory level of `TRIM_MEMORY_BACKGROUND` while the application is in the background, and the application then returns to the foreground
- **THEN** the application does not crash, no render error is reported, and after the return a frame with the most recent camera is displayed without the style being loaded again

#### Scenario: Activity stops and starts
- **WHEN** on Android the application's Flutter activity stops and starts again while the map shows a loaded style
- **THEN** no render error is reported, and after the start a frame with the most recent camera is displayed without the style being loaded again

#### Scenario: Resize replaces the surface
- **WHEN** the map widget is resized on Android
- **THEN** the map renders into a surface of the new physical size, and frames after the resize fill the widget without stretching

### Requirement: Display slots
Each map SHALL have display slots: four on macOS and iOS, each with its own Flutter texture, and six on Android, which share one Flutter texture. In each Flutter frame that Dart builds, Dart SHALL ask the system to choose the newest finished frame that Dart hasn't chosen, and the system SHALL choose the frame that is finished at the time of the request. The system SHALL return the chosen frame's slot, identifier, camera, viewport size and camera sequence number, and Dart SHALL display the texture of that slot in the same Flutter frame. When no finished frame exists that Dart hasn't chosen, the system SHALL record nothing and SHALL tell Dart, and Dart SHALL keep displaying the frame it chose before. On macOS and iOS, the system SHALL NOT render into a slot from the time Dart chooses it until a Flutter frame that displays a later chosen slot has been rasterized. On Android, where Flutter doesn't report when it has finished with a frame, the system SHALL NOT render into a slot from the time Dart chooses it until Dart has chosen three later frames. A finished frame that Dart hasn't chosen MAY be replaced by a newer frame. While Dart displays a slot, the contents that Flutter displays for its texture SHALL be the frame that the system returned for the slot, including during a resize, until Dart chooses another frame, except that a map that sleeps (requirement "Maps sleep while the application is hidden") releases the frame of the slot that Dart displays, and Flutter MAY display no map frame from the wake until Dart chooses a frame rendered after the wake. The system SHALL meet the requirements "Rendering on demand", "No CPU readback on the frame path" and "Frame rate" with the slots.

#### Scenario: Displayed frame matches the chosen frame
- **WHEN** Dart asks the system to choose a frame, and displays the texture of the returned slot
- **THEN** the Flutter frame displays the returned frame, and the frame-displayed report for that Flutter frame has the identifier of that frame

#### Scenario: Chosen frame already replaced
- **WHEN** the map finishes a frame, reports it, and replaces it with a newer finished frame before Dart builds the next Flutter frame
- **THEN** in that Flutter frame the system chooses the newer frame and returns its identifier and camera, and Flutter displays the newer frame, not the frame Dart chose before

#### Scenario: Frame finished after the report Dart handled last
- **WHEN** the map finishes a frame and Dart builds a Flutter frame before it has handled the frame's finished-frame report
- **THEN** the system chooses that frame in that Flutter frame

#### Scenario: No new finished frame
- **WHEN** Dart asks the system to choose a frame, and every finished frame has been chosen already
- **THEN** the system records nothing and tells Dart, doesn't render into the slot of the frame Dart chose before, and Flutter keeps displaying that frame

#### Scenario: Chosen slot is not overwritten
- **WHEN** on macOS or iOS Dart chooses slot A in one Flutter frame and slot B in the next, while the map renders on every Flutter frame
- **THEN** the system doesn't render into slot A until the Flutter frame that displays slot B has been rasterized

#### Scenario: Chosen slot is not overwritten on Android
- **WHEN** on Android Dart chooses slot A in one Flutter frame and slots B, C and D in the following Flutter frames, while the map renders on every Flutter frame
- **THEN** the system doesn't render into slot A until Dart has chosen slot D

#### Scenario: Resize with a chosen slot
- **WHEN** the viewport is resized while Dart displays a slot
- **THEN** Flutter keeps displaying the frame that slot held until Dart chooses another frame, and no frame shows an empty or partially rendered buffer

#### Scenario: Frame rate with slots
- **WHEN** the frame-rate benchmark runs on the reference iPhone and the reference Mac with Dart asking the system to choose the newest finished frame in each Flutter frame
- **THEN** the median displayed frame rate is at least 30 frames per second, and the report compares it with the rate measured before slots

#### Scenario: Frame rate with slots on Android
- **WHEN** the frame-rate benchmark runs on the reference Android device with Dart asking the system to choose the newest finished frame in each Flutter frame
- **THEN** the median rendered frame rate is at least 30 frames per second, and the report compares it with the rate measured with one slot

#### Scenario: Displayed slot after a wake
- **WHEN** a map sleeps while Dart displays a slot, and then wakes
- **THEN** Dart displays the frames chosen after the wake with the map's current texture registrations, and no frame shows a buffer that was released while the map slept
