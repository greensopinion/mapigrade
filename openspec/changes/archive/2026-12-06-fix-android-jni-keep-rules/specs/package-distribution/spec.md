## ADDED Requirements

### Requirement: Release Android build with code shrinking
An Android release build of an application that depends on `mapigrade`, shrunk by R8 with the application's default settings and no keep rule of the application for the package, SHALL contain, with their names and signatures unchanged, every method of the package's Android classes that the package's native library looks up by name, and every method that the native library implements. The package's published archive SHALL contain the keep rules that this needs. The keep rules SHALL NOT state the signature of a method that the native library looks up, so that a change to a signature can't make a rule match nothing.

#### Scenario: Consumer build checks the shrunk APK
- **WHEN** CI builds the release APK of the consumer application from the published archives, with a pin that provides Android libraries
- **THEN** the build's check passes only if R8 shrank the APK and the APK's classes contain each method that the native library looks up, with the name and signature of the lookup, and each method that the native library implements

#### Scenario: Keep rule that matches nothing
- **WHEN** a change makes the package's keep rules no longer keep a method that the native library looks up
- **THEN** the consumer build's check fails and names the method

#### Scenario: Lookup that names no method
- **WHEN** a change makes the native library look up a method with a name or signature that no method of the class has
- **THEN** the consumer build's check fails and names the lookup

#### Scenario: APK that R8 did not shrink
- **WHEN** the consumer application's release APK is built without R8
- **THEN** the consumer build's check fails and states that R8 did not shrink the APK
