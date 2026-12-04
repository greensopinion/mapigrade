## Why

On iOS and macOS, archived builds of an application that depends on `mapigrade` show no map, unless the application sets `STRIP_STYLE = non-global` on its `Runner` target. Flutter links the plugin's Swift package statically into the application executable. Dart finds the plugin's `map_texture_*` functions by name in the process, and archiving strips the executable's global symbols. `flutter build` and `flutter run --release` don't strip, so developers find the failure only after an upload to TestFlight. Neither README states the setting today.

A spike on 2026-12-03 showed that the plugin can avoid the setting by building its Swift package as a dynamic library, which Xcode embeds as a framework: stripping the application executable leaves the framework's exports in place. In a new `flutter create` application, the dynamic product built with no setting other than the macOS deployment target, and the archived macOS application drew the map. We want an application to build by adding the dependency, with as few settings as the FFI allows.

## What Changes

- The `mapigrade` Swift package declares its library product as dynamic, and links the system frameworks and the Flutter framework that the static library had left to the application's link.
- Archived iOS and macOS builds resolve every native function without `STRIP_STYLE` or any other strip setting.
- **BREAKING** (build only): macOS applications must remove `ARCHS = arm64`, which the `flutter_mapigrade` README told them to set. With it, `flutter build macos --release` fails, because Flutter then provides an arm64-only Flutter framework while the plugin's framework is still linked for both architectures. The FFI's macOS framework is universal, so the setting is no longer needed. The examples, the test harness, the demo and the CI consumer build drop it.
- **BREAKING** (build only): `flutter build ios --simulator`, which builds both simulator architectures, fails, because the FFI has no x86_64 simulator slice and no application setting reaches the plugin's package targets. `flutter run` and `flutter test` on a simulator build the active architecture only, and work. iOS simulators on Intel Macs remain unsupported, as before. Applications drop `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`, which no longer has an effect.
- The application settings that remain are the macOS deployment target 14.3 and, on macOS, the network client entitlement. Both READMEs state them.
- The local FFI build for repository development builds the macOS x86_64 preset as well, so that release macOS builds link with it.
- CI archives a new application for macOS without code signing and checks that the plugin's framework exports every native function.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `package-distribution`: the requirement "Application build from the published archive" requires that iOS and macOS applications build and archive with no build setting for the plugin other than the deployment targets, that archived builds resolve every native function, and that the CI consumer build archives the macOS application; its simulator build covers the active architecture only.

## Impact

- `packages/mapigrade/darwin/mapigrade/Package.swift`: product type and linked frameworks.
- The macOS and iOS configurations of `packages/mapigrade/example`, `packages/flutter_mapigrade/example`, `packages/test_harness` and `packages/demo`.
- `scripts/consumer_build.sh` and `.github/workflows/consumer-build.yml`.
- `packages/mapigrade/maplibre_ffi.lock` (`MAPLIBRE_FFI_PRESETS`) and the local FFI build.
- `packages/mapigrade/README.md`, `packages/flutter_mapigrade/README.md`, `docs/packaging.md`, `docs/limitations.md`, `CONTRIBUTING.md`, and both CHANGELOGs.
- The Dart API, the C ABI and the Android build don't change.
