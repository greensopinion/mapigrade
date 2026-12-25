# Spec Delta

## ADDED Requirements

### Requirement: Events don't wait for Dart
On macOS, iOS and Android, sending an event of a map to Dart SHALL NOT wait for Dart code to run, for the Dart garbage collector, or for an isolate to start. The calls that Dart makes on the platform thread to choose a frame for display and to dispose a map SHALL NOT wait for a thread that sends an event. Events SHALL reach Dart in the order in which the system sent them.

#### Scenario: Frame choice while background isolates run Dart code
- **WHEN** on Android, background isolates of the application run Dart code that allocates without pause, while the map renders on every Flutter frame and Dart chooses a frame in every build
- **THEN** no frame choice waits for a thread that sends an event, and the map keeps displaying new frames

#### Scenario: Dispose while events are sent
- **WHEN** Dart disposes a map while the map's threads send events
- **THEN** dispose doesn't wait for Dart code, the garbage collector or an isolate start, and no event of the map reaches Dart after dispose returns

#### Scenario: Frame choice on Android sends no event
- **WHEN** on Android, Dart chooses a finished frame for display
- **THEN** the system sends no event for the choice, and Dart reports the chosen frame's camera, as requirement "Camera of each displayed frame" specifies, from the frame that the choice returns
