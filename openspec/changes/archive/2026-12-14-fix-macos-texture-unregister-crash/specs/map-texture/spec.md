# Spec Delta

## ADDED Requirements

### Requirement: Texture release while Flutter reads a texture
On macOS, the system SHALL NOT crash the application when a map sleeps, stops keeping its displayed frame, or is disposed while Flutter reads one of its textures. From then on, the system SHALL give Flutter no further frame through the texture registrations that it releases, and SHALL release them after the reads that had started have finished, without waiting on the main thread. A map that wakes before that SHALL display its frames through new registrations.

#### Scenario: Map sleeps while Flutter reads its texture
- **WHEN** on macOS a map sleeps while Flutter's raster thread reads the texture of the map's displayed frame, 100 times in sequence with a wake after each sleep
- **THEN** the application doesn't crash, and after each wake Flutter displays a frame rendered after that wake

#### Scenario: Map disposed while Flutter reads its texture
- **WHEN** on macOS Dart disposes a map while Flutter's raster thread reads the texture of the map's displayed frame, for 50 maps in sequence
- **THEN** the application doesn't crash

#### Scenario: Kept frame released while Flutter reads its texture
- **WHEN** on macOS the application is hidden while a map that is hidden in it keeps its displayed frame, and Flutter's raster thread reads the texture of that frame
- **THEN** the application doesn't crash, and the system releases the registration of that texture

#### Scenario: Map wakes right after it sleeps
- **WHEN** on macOS a map sleeps and wakes before Flutter has finished a read that started before the sleep
- **THEN** Flutter displays the frames that the map renders after the wake, and the release of the earlier registrations doesn't remove a new one

#### Scenario: No registrations accumulate
- **WHEN** on macOS a map has slept and woken 100 times, and Flutter has finished its reads
- **THEN** the map has as many texture registrations as after its creation, and none after Dart disposes it
