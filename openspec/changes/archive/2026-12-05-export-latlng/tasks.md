## 1. API tests

- [x] 1.1 In `packages/mapigrade/test/api_test.dart`, add `LatLng` to `expectedNames`, make the naming rule accept a name whose element is the listed library's element (D370), and make the closed-types check skip elements that `package:mapigrade` doesn't declare (D371). Verify that `flutter test test/api_test.dart` fails only in "the main library exports exactly the names of the spec", with `LatLng` reported as in the spec but not exported.
- [x] 1.2 Check that the naming rule still fails for an own declaration: temporarily export a class named `Distance` from `lib/mapigrade.dart`, verify that the naming-rule test names it with `package:latlong2/latlong.dart`, then remove it.

## 2. Export

- [x] 2.1 Add `export 'package:latlong2/latlong.dart' show LatLng;` to `packages/mapigrade/lib/mapigrade.dart` (D369). Verify that `flutter test test/api_test.dart` passes.
- [x] 2.2 In `packages/mapigrade/test/api_usage_test.dart`, name `LatLng` with both `mapigrade` and `latlong2` imported without a prefix, and update the file's comment. Verify that `flutter test test/api_usage_test.dart` passes.
- [x] 2.3 Verify that `flutter test test/api_test.dart test/api_usage_test.dart` passes in `packages/flutter_mapigrade` without a change to its tests, and that its export namespace has no `LatLng` (D372).

## 3. Example and documents

- [x] 3.1 Remove the `latlong2` import from `packages/mapigrade/example/lib/main.dart` and the dependency from `packages/mapigrade/example/pubspec.yaml` (D373). Verify with `flutter pub get` at the repository root and `flutter analyze` in the example, and build the example for macOS.
- [x] 3.2 Remove the `latlong2` import from the snippet in `packages/mapigrade/README.md`. Verify that no snippet of that README imports `latlong2`.
- [x] 3.3 Add an entry under "Unreleased" in `packages/mapigrade/CHANGELOG.md`: the main library exports `LatLng`, an application no longer needs a `latlong2` dependency or import, and an application that imports another library with its own `LatLng` hides one of them. Verify the entry against the changelog guide.

- [x] 3.4 Remove the `latlong2` imports that the analyzer reports as `unnecessary_import` after the export, in `mapigrade`'s tests, the demo and the test harness, and keep the import with an `ignore` comment in the two `api_usage_test.dart` files (D374). Verify that `flutter analyze --fatal-infos` at the repository root reports no issues.

## 4. Verification

- [x] 4.1 Run `flutter analyze` and `flutter test` in `packages/mapigrade` and `packages/flutter_mapigrade`, and `flutter analyze` in `packages/demo` and `packages/test_harness`. Verify that all pass with no new diagnostics.
- [x] 4.2 Run `openspec validate export-latlng --strict` and verify that it passes.
