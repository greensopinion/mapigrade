## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`.

`test/api_test.dart` checks the main library with the analyzer:

- "the main library exports exactly the names of the spec" compares the export namespace with `expectedNames`.
- "exported names follow the naming rule" fails for every exported name that a library of `otherLibraries` (`latlong2`, `flutter/widgets`, `flutter/material`) also exports. It compares names, not declarations.
- "exported classes are closed to applications" fails for every exported class that isn't `final`. `latlong2` declares `LatLng` as `class LatLng`.

`test/api_usage_test.dart` imports the main library, `latlong2` and `flutter/material.dart` without a prefix and names every exported name. A name that two imports give as different declarations fails its compilation.

The check of names exists to prevent an ambiguous import in an application that imports both libraries. Dart reports an ambiguous import only when two imports give different declarations under one name. One declaration that reaches a library through two imports is one name.

## Goals / Non-Goals

**Goals:**
- An application imports `package:mapigrade/mapigrade.dart` alone and names `LatLng`.
- The API tests keep failing for an own declaration of `mapigrade` whose name equals a name of a listed library.

**Non-Goals:**
- Exporting other names of `latlong2`, such as `Distance` or `LatLngBounds`. The API uses only `LatLng`.
- A coordinate type of `mapigrade`'s own.
- Changes to `flutter_mapigrade`'s exports.

## Decisions

### D369: `mapigrade.dart` re-exports `latlong2`'s `LatLng` with a `show` list

`export 'package:latlong2/latlong.dart' show LatLng;` in `lib/mapigrade.dart`. The `show` list keeps the requirement that every export directive lists its names, and keeps `latlong2`'s other names out of the API.

Alternatives:
- Declare a coordinate type in `mapigrade`. That removes the dependency on `latlong2` from the API, but breaks every application, and `flutter_mapigrade` would convert between two coordinate types at each call. Rejected.
- A `typedef` of `LatLng` under another name. An application would then see two names for one type. Rejected.
- Leave the export out and document `flutter pub add mapigrade latlong2`. That is the state before this change.

### D370: the naming rule compares declarations for names that both libraries export

In "exported names follow the naming rule", a name that a listed library also exports is a violation unless the main library's element for the name is the listed library's element for it. The exception is by declaration, with no list of allowed names in the test, so a later own declaration named like a `latlong2` name still fails.

Alternative: a set of allowed names in the test. It would let an own class named `LatLng` pass. Rejected.

### D371: the closed-types check covers the declarations of the package

"exported classes are closed to applications" skips an exported element whose library isn't a library of `package:mapigrade`. `mapigrade` can't change the modifiers of another package's class, and the reason for the check doesn't apply: we closed our types so that we can add members without breaking applications, and we don't add members to `LatLng`.

`flutter_mapigrade`'s API test runs the same check on the names it re-exports from `mapigrade`. It doesn't export `LatLng`, so its test doesn't change.

### D372: `flutter_mapigrade` doesn't export `LatLng`

An application of `flutter_mapigrade` uses `flutter_map`, whose `MapOptions`, `Marker` and `Polyline` take `LatLng`, and `flutter_map` doesn't export it. That application depends on `latlong2` and imports it already, so an export from `flutter_mapigrade` would save nothing. `flutter_mapigrade.dart` re-exports from `mapigrade` with a `show` list, so `LatLng` doesn't reach its namespace.

### D373: the `mapigrade` example drops `latlong2`

`example/lib/main.dart` removes the `latlong2` import and `example/pubspec.yaml` removes the dependency. The example then proves in each build that the main library is enough. The demo and the test harness keep `latlong2`: they also use `flutter_map`.

### D374: files that used `latlong2` only for `LatLng` drop its import

With the export, the analyzer reports `unnecessary_import` for an import of `package:latlong2/latlong.dart` in a file that also imports `mapigrade`'s main library and uses no other name of `latlong2`. The repository's CI runs `flutter analyze --fatal-infos`, so we removed the import from the eight such files in `mapigrade`'s tests, the demo and the test harness. Their packages keep the `latlong2` dependency, because other files of theirs use it with `flutter_map`.

The two `api_usage_test.dart` files keep the import with an `ignore` comment: importing both libraries is what they test.

## Risks / Trade-offs

- [An application that imports `mapigrade` and `latlong2` in one file, and uses only `LatLng` from `latlong2`, gets an `unnecessary_import` diagnostic after the upgrade, which fails an analysis that treats infos as errors] → The application removes the import. The CHANGELOG entry states this.

- [The API documentation of `mapigrade` gets a page for `LatLng`] → It is the documentation of `latlong2`'s class, and the signatures already link to that type.
- [A later major version of `latlong2` changes `LatLng`] → That already breaks `mapigrade`'s API today, because the signatures use the type. The export adds no case.
- [An application imports `mapigrade` and a different library that declares its own `LatLng`, such as a maps plugin] → Naming `LatLng` is then ambiguous in that application, which it wasn't before. The application hides one of them with a `hide` combinator. The CHANGELOG entry states this.
