## ADDED Requirements

### Requirement: Locked Android device
A local run SHALL dismiss the lock screen of an Android device that needs no PIN, pattern or password. When the lock screen still shows, the command SHALL NOT run the device tests, SHALL report that the device is locked, and SHALL end with the exit status for a failed test.

#### Scenario: Device with a PIN
- **WHEN** a developer runs the device tests on a connected Android device that is locked with a PIN
- **THEN** the command reports that the device is locked, and doesn't run the device tests
