## 1. Conventions

- [x] 1.1 Add rules for `proposal`, `specs` and `design` to `openspec/config.yaml` that point to the `package-api` requirements "Argument errors", "Style JSON values", "Change detection of application data" and "Naming rule for exported names" (D347); verify that `openspec instructions design --change api-conventions --json` shows them
- [x] 1.2 Add the widget-prefix check to the API tests of `mapigrade` and `flutter_mapigrade` (D351); verify with `flutter test` in both packages, and that a temporary exported widget without the prefix makes the test fail

## 2. Argument checks that throw

- [x] 2.1 Make the `HttpHeaderRule` constructor throw an `ArgumentError` for an invalid name, a control character in a value, and a managed name, without the value in the message (D349); verify with unit tests for each case, including that the message doesn't contain the value
- [x] 2.2 Make the `MapigradePolyline` constructor throw an `ArgumentError` for each case of the `polyline-layer` requirement "Polyline model", and `MapigradePolylineLayer` throw a `StateError` outside a map widget; verify with the polyline unit tests changed from assertions to throws
- [x] 2.3 Make `MapigradeMarkers` throw an `ArgumentError` for a marker whose altitude isn't finite and a `StateError` outside a `MapigradeMap`, and `MapigradeLayer` throw an `ArgumentError` for a lead that isn't greater than 0, keeping both value constructors `const` (D348); verify with widget tests
- [x] 2.4 Check how `MapigradeController` and `MapigradeCameraController` are released today, mark the claim inactive in `deactivate` and claim again in `activate`, and throw a `StateError` from the build of a widget whose controller another widget still has at the end of the frame (D350); verify with widget tests for two widgets with one controller, a controller moved between widgets in one rebuild, and a map moved with a `GlobalKey`
- [x] 2.5 Run `flutter test` in both packages and `flutter analyze --fatal-infos` at the root; every test passes
- [x] 2.6 Run the integration tests that cover headers, markers, polylines and controllers on macOS, the iPhone 13 (profile mode) and the Pixel; "Polyline layer outside a map layer" now passes on the iPhone, and the iPhone note in `CONTRIBUTING.md` about it is removed

## 3. Docs

- [x] 3.1 Update the documentation of each changed constructor and widget to state what it throws, and remove "In debug builds" from it; verify with a search for `debug build` in `packages/*/lib`
- [x] 3.2 Add CHANGELOG entries to `mapigrade` and `flutter_mapigrade`, marked **BREAKING**, with the migration
