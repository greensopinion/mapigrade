## Why

Every use of `mapigrade` needs `LatLng`: `MapigradeCamera.center`, `MapigradeMarker.coordinate`, `MapigradePolyline.points`, `GeoBounds` and `MapigradeTap.coordinate` have that type. `mapigrade`'s main library doesn't export `LatLng`, so an application must add `latlong2` to its own dependencies and import `package:latlong2/latlong.dart` before it can place a map. We want the install command to be `flutter pub add mapigrade` and one import to be enough, and we want this in 0.2.0, before the README of the stable release states the install command.

## What Changes

- `package:mapigrade/mapigrade.dart` exports `LatLng`, the declaration of `package:latlong2/latlong.dart`. An application that imports only `mapigrade`'s main library can name `LatLng`. An application that also imports `latlong2` compiles as before, because both imports give the same declaration.
- The package-api requirements get an exception for a declaration that a main library re-exports from another package:
  - the naming rule forbids an exported name that equals a name of `latlong2`; a re-export of `latlong2`'s own declaration is allowed;
  - exported types are closed to applications; a re-exported type of another package keeps that package's modifiers.
- `package:flutter_mapigrade/flutter_mapigrade.dart` doesn't export `LatLng`. Its applications use `flutter_map`, whose API also takes `LatLng` and doesn't export it, so they depend on `latlong2` already.
- `packages/mapigrade/example/` and the snippet in `packages/mapigrade/README.md` no longer import `latlong2`, and the example no longer depends on it.
- No breaking change.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-api`: "Exported names" adds `LatLng` to the names of `mapigrade`'s main library; "Naming rule for exported names" and "Exported types are closed to applications" except declarations re-exported from another package.

## Impact

- `packages/mapigrade/lib/mapigrade.dart`: one export directive.
- `packages/mapigrade/test/api_test.dart` and `api_usage_test.dart`: the expected names, the naming rule and the closed-types check.
- `packages/flutter_mapigrade/test/api_test.dart`: unchanged in behavior; its check that the shared names are `mapigrade`'s declarations continues to pass, because `LatLng` isn't a shared name.
- `packages/mapigrade/example/`, `packages/mapigrade/README.md`, `packages/mapigrade/CHANGELOG.md`.
- `latlong2` stays a dependency of `mapigrade` with the same constraint. `LatLng` is already part of `mapigrade`'s API through its signatures, so the export adds no new compatibility obligation toward `latlong2`'s versions.
