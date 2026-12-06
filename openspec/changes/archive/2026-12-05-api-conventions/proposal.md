## Why

The public API checks most argument errors with debug-only assertions. Release and profile builds skip them and continue with undefined behavior: an invalid header value is caught only by a later creation failure, a marker with an infinite altitude is placed at an undefined position, and a controller given to two map widgets is shared by both. Our own iPhone integration tests run in profile mode, because debug builds no longer start on the iPhone since Xcode 27.2, so they can't reach these checks either (`CONTRIBUTING.md`). The project also has no written rule for errors, for how style JSON is passed, or for how a widget detects changed data, which `add-style-overlay` needs and later API changes will need.

## What Changes

- The `package-api` capability gets three rules that apply to every exported API: where each kind of error is reported, which style JSON is a `String` and which is a Dart JSON value, and how a widget detects that the application's data changed. Its naming rule requires the `Mapigrade` prefix for exported widgets.
- `openspec/config.yaml` gets a rule for proposals, specs and designs: follow these `package-api` conventions.
- **BREAKING**: the argument checks of `HttpHeaderRule`, `MapigradePolyline`, `MapigradeMarker`, `LayerAlignment.prediction`, `MapigradePolylineLayer`, `MapigradeMarkers`, `MapigradeController` and `MapigradeCameraController` throw in every build, where they failed an assertion in debug builds only:
  - `HttpHeaderRule` throws an `ArgumentError` for an invalid header name, a control character in a value, or a header that MapLibre or the platform manages, which the map widget reported as a `MapigradeCreateException` before.
  - `MapigradePolyline` throws an `ArgumentError` for invalid `strokeWidth`, `borderStrokeWidth`, `dashes` or gradient arguments.
  - `MapigradeMarkers` throws an `ArgumentError` for a marker whose altitude isn't finite, and `MapigradeLayer` for a `LayerAlignment.prediction` whose lead isn't greater than 0. Both constructors stay `const`.
  - `MapigradePolylineLayer` and `MapigradeMarkers` throw a `StateError` when they aren't below a map widget.
  - Giving a `MapigradeController` or a `MapigradeCameraController` to a second map widget while it is attached throws a `StateError`.
  - Migration: pass valid arguments, and give each controller to one map widget at a time.

## Capabilities

### New Capabilities

### Modified Capabilities
- `package-api`: new requirements "Argument errors", "Style JSON values" and "Change detection of application data"; the naming rule requires the `Mapigrade` prefix for exported widgets.
- `polyline-layer`: polyline argument errors and a polyline layer outside a map widget throw in every build.
- `map-markers`: a marker altitude that isn't finite, and markers outside a `MapigradeMap`, throw in every build.
- `map-layer`: invalid header rules throw from the `HttpHeaderRule` constructor; an invalid prediction lead throws.
- `feature-query`: giving an attached `MapigradeController` to a second map widget throws a `StateError`.
- `map-widget`: the same for `MapigradeCameraController`.

## Impact

- `packages/mapigrade/lib`: `http_header_rule.dart`, `polyline/`, `map/markers.dart`, `mapigrade_controller.dart`, `map/mapigrade_camera_controller.dart`, `map/mapigrade_map.dart`.
- `packages/flutter_mapigrade/lib`: `layer/layer_alignment.dart`, `layer/mapigrade_layer.dart`.
- The API tests of both packages: the widget-prefix check.
- Unit and integration tests that expect assertions; the iPhone note in `CONTRIBUTING.md` about "Polyline layer outside a map layer".
- `openspec/config.yaml`.
- CHANGELOGs of both packages.
- `add-style-overlay`: its polyline error rule moves here, and its design refers to these requirements.
