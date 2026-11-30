## MODIFIED Requirements

### Requirement: Camera limits
The widget SHALL take `CameraLimits` with a minimum and a maximum zoom, a minimum and a maximum pitch, and optional `GeoBounds` that the camera's center stays within. The default maximum pitch SHALL be 85, so that the camera can look across terrain. Gestures, camera commands and the initial camera SHALL NOT take the camera outside the limits. When the application rebuilds the widget with different limits, a camera outside them SHALL move to the nearest camera within them.

#### Scenario: Maximum pitch
- **WHEN** the limits have a maximum pitch of 60 and a gesture tilts the map past it
- **THEN** the camera's pitch stops at 60

#### Scenario: Default maximum pitch
- **WHEN** the widget has no limits and a gesture tilts the map as far as it goes
- **THEN** the camera's pitch stops at 85

#### Scenario: Bounds
- **WHEN** the limits have bounds and a camera command targets a center outside them
- **THEN** the camera's center stays within the bounds
