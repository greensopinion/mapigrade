## ADDED Requirements

### Requirement: Render session work that doesn't complete
The system SHALL wait at most 5 seconds for each operation that it starts on a map's render session: attaching the render session, detaching it, replacing its target, waiting for its pending frames, and a rendered-feature query. When an operation hasn't completed after 5 seconds, the system SHALL handle it as an operation that did not complete: an attach, detach or target replacement that didn't complete SHALL end the render session and SHALL be reported to Dart as a render error, and a query that didn't complete SHALL complete its `Future` with an error. An attach that didn't complete SHALL NOT leave the map with a render session that renders no frames. After Dart disposes a map, the system SHALL NOT wait for any operation of the map's render session except a detach, so that the map's threads stop without waiting for an operation that doesn't complete. The application SHALL NOT crash in any of these cases.

#### Scenario: Attach does not complete
- **WHEN** the map attaches a render session and the attach hasn't completed after 5 seconds
- **THEN** a render error is reported to Dart, the map ends the render session, and the map attaches a new render session at its next resize or wake

#### Scenario: Map disposed while a target replacement is pending
- **WHEN** Dart disposes a map while the replacement of its render session's target is pending and doesn't complete
- **THEN** the map's threads stop and its texture registration is released within 5 seconds, and no event of the map reaches Dart after the dispose

## MODIFIED Requirements

### Requirement: Multiple Flutter engines
The system SHALL support more than one Flutter engine in a process. Each map SHALL register its Flutter textures with the engine whose Dart code created the map, so that the map displays in that engine. A map SHALL keep working when another engine registers the plugin, and when another engine detaches the plugin or is destroyed. Maps that an engine creates after another engine has registered the plugin SHALL display in the engine that created them. The system SHALL use only public Flutter API to identify the engine.

On Android and iOS, when an engine detaches the plugin, the system SHALL release the maps that Dart in that engine created and didn't dispose, with their render resources, threads and texture registrations, and SHALL NOT change the maps of other engines. The detach SHALL wait for the texture registrations of every map of that engine to be released, including maps that Dart disposed before the detach and whose release hasn't finished, but SHALL return after at most 1 second. The system SHALL release the texture registrations of the maps whose threads haven't stopped when the detach returns after their threads stop. On macOS, where Flutter doesn't report that an engine detaches the plugin, the maps that Dart in a destroyed engine created and didn't dispose MAY remain until the process ends, and SHALL NOT change the maps of other engines.

#### Scenario: A second engine starts after the first engine shows a map
- **WHEN** the application shows a map, then starts a second engine that registers every plugin, and then creates a new map in the first engine
- **THEN** both maps display in the first engine, and frames of the new map are reported to Dart in the first engine

#### Scenario: A second engine is destroyed
- **WHEN** a second engine registers the plugin and is then destroyed, and the first engine then creates a map
- **THEN** the new map displays in the first engine, and the maps that existed in the first engine before keep rendering

#### Scenario: Maps of a destroyed engine are released
- **WHEN** on Android or iOS a second engine creates a map, doesn't dispose it, and is then destroyed
- **THEN** the thread count returns to its value before the second engine created the map, and the maps of the first engine keep rendering

#### Scenario: Engine destroyed right after Dart disposes a map
- **WHEN** on Android or iOS a second engine creates a map, Dart in that engine disposes it, and the engine is destroyed before the map's release has finished
- **THEN** the application doesn't crash, no error is logged for the texture registration, and the thread count returns to its value before the second engine created the map

#### Scenario: Engine destroyed while a map's thread doesn't stop
- **WHEN** on Android or iOS an engine detaches the plugin while the render thread of one of its maps doesn't stop for 10 seconds
- **THEN** the detach returns within 1.5 seconds, the application doesn't crash, and the system releases the map's threads and texture registration after the render thread stops

#### Scenario: Map created in each of two engines
- **WHEN** two engines each create a map
- **THEN** each map registers its textures with the engine that created it, and each engine receives the frames and events of only its own map

### Requirement: Failed render target replacement
When the system replaces the target that a map's render session renders into, after a resize or, on Android, for a new surface, and the replacement does not complete successfully, the system SHALL report a render error to Dart. A replacement that hasn't completed after 5 seconds SHALL count as a replacement that did not complete. The system SHALL NOT render into a surface or texture that it has released. When the render session accepted the replacement and the replacement did not complete successfully, the system SHALL end that render session and attach a new render session to the current target, without recreating the map or loading its style again. When the render session refused the replacement, the system SHALL keep the render session and the target it renders into. The application SHALL NOT crash in either case.

#### Scenario: Accepted replacement does not complete
- **WHEN** the map is resized, the render session accepts the replacement of its target, and the render session's work fails before the replacement has completed
- **THEN** one render error for the replacement is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Accepted replacement is still pending after 5 seconds
- **WHEN** the map is resized, the render session accepts the replacement of its target, and the replacement hasn't completed after 5 seconds while the render session's work doesn't fail
- **THEN** one render error for the replacement is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Accepted replacement completes with a failure
- **WHEN** the render session accepts the replacement of its target and the replacement completes with a failure status
- **THEN** a render error with the failure's message is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Refused replacement
- **WHEN** the render session refuses the replacement of its target
- **THEN** a render error is reported to Dart, and the render session keeps the target it rendered into before
