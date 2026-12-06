## ADDED Requirements

### Requirement: Missing Android platform method
On Android, when the application lacks a method of the package's Android classes that the package's native library calls, for example because the application's code shrinker removed or renamed it, the package SHALL NOT end the process. `Mapigrade.isSupported` and `MapigradeLayer.isSupported` SHALL be false, a placed map SHALL report a creation failure as the requirement "Failure reporting" describes, and the package SHALL write the name of each missing method to the Android log when the plugin attaches to the engine.

#### Scenario: Shrinker removes a method that the native library calls
- **WHEN** an Android application is built so that its code shrinker removes a method that the package's native library calls, and the application places a map, hides it and shows it again
- **THEN** the process keeps running, `Mapigrade.isSupported` is false, the map reports one `MapigradeCreateException`, the map's children are built, and the Android log names the missing method

#### Scenario: Every method present
- **WHEN** an Android release build of an application with the package's keep rules places a map, hides it under an opaque route and shows it again
- **THEN** `Mapigrade.isSupported` is true, the map appears, and it appears again after the route is removed
