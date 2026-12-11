## Why

We release `mapigrade` and `flutter_mapigrade` as 1.0.0, with the web support, globe markers and fixes on `main` since 0.2.1. Web needs the browser modules of a hosted FFI build: upstream FFI releases have none, so with a release pin the package draws no map on web. `main` pins the hosted build `maplibre-native-ffi-6d1a5ed-2`, and the newest upstream FFI release, 0.202612.2, predates its FFI and mln-rs commits. The package-distribution spec, `ffi_pins_test.dart` and `docs/releasing.md` refuse a stable version with a hosted pin. The user decided to make an exception to that rule for 1.0.0 only.

## What Changes

- Version 1.0.0 of both packages, with the hosted pin `maplibre-native-ffi-6d1a5ed-2`. `flutter_mapigrade` depends on `mapigrade` `>=1.0.0 <1.0.1`.
- The rule that only a prerelease has a hosted pin gets one exception: version 1.0.0 with `maplibre-native-ffi-6d1a5ed-2`. Every other stable version still needs a release pin.
- `docs/releasing.md` names the exception, and its version rule covers 1.x: within 1.x, a change that breaks the API of either package increases the minor version.
- Each package's CHANGELOG has one `## 1.0.0` entry that describes the change from 0.2.1, names the FFI build and states that the version contains the browser modules. The 0.2.2 prerelease entries stay below it, unchanged.
- The READMEs and `docs/limitations.md` are corrected:
  - the root README describes the 1.x versioning in place of "pre-1.0";
  - the root and demo READMEs refer to the pinned FFI build, not an FFI release from Maven Central;
  - the globe statements of the `mapigrade` README and `docs/limitations.md` are replaced by the globe limitations;
  - `flutter_mapigrade`'s requirements table has a Web row;
  - the statement that the package has no API that adds sources or layers is narrowed to `controller.style`;
  - "One Dart API and one renderer" includes web.
- A pull request from `release/1.0.0` to `main`. The user publishes both packages by hand, and we tag the published commit `v1.0.0`.

No public API or behavior changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-distribution`: the requirement "Native libraries from the pinned release" allows version 1.0.0 with the hosted pin `maplibre-native-ffi-6d1a5ed-2`, and refuses every other version without a prerelease suffix with a hosted pin, as before.

## Impact

- `packages/mapigrade/test/ffi_pins_test.dart`
- `packages/mapigrade/pubspec.yaml`, `packages/flutter_mapigrade/pubspec.yaml` (through `scripts/set_version.sh`)
- `packages/mapigrade/CHANGELOG.md`, `packages/flutter_mapigrade/CHANGELOG.md`
- `README.md`, `packages/mapigrade/README.md`, `packages/flutter_mapigrade/README.md`, `packages/demo/README.md`, `docs/limitations.md`
- `docs/releasing.md`
- pub.dev: `mapigrade` 1.0.0 and `flutter_mapigrade` 1.0.0, published by the user
- The open tasks 2.3 of `publish-web-demo` and 3.2 of `add-web-layer-and-demo` stay open; the release doesn't depend on them.
