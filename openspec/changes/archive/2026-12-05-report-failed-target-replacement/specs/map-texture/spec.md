## ADDED Requirements

### Requirement: Failed render target replacement
When the system replaces the target that a map's render session renders into, after a resize or, on Android, for a new surface, and the replacement does not complete successfully, the system SHALL report a render error to Dart. The system SHALL NOT render into a surface or texture that it has released. When the render session accepted the replacement and the replacement did not complete successfully, the system SHALL end that render session and attach a new render session to the current target, without recreating the map or loading its style again. When the render session refused the replacement, the system SHALL keep the render session and the target it renders into. The application SHALL NOT crash in either case.

#### Scenario: Accepted replacement does not complete
- **WHEN** the map is resized, the render session accepts the replacement of its target, and the render session's work fails before the replacement has completed
- **THEN** one render error for the replacement is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Accepted replacement completes with a failure
- **WHEN** the render session accepts the replacement of its target and the replacement completes with a failure status
- **THEN** a render error with the failure's message is reported to Dart, and the map renders the next frame through a new render session without the style being loaded again

#### Scenario: Refused replacement
- **WHEN** the render session refuses the replacement of its target
- **THEN** a render error is reported to Dart, and the render session keeps the target it rendered into before
