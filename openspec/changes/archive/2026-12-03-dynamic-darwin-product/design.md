## Context

See proposal.md for the motivation.

- Flutter declares its generated `FlutterGeneratedPluginSwiftPackage` as a static library product and makes every plugin's product a dependency of it. A plugin product without a type is linked statically, so the plugin's C++ core and its Objective-C++ code are in the application executable today.
- Dart binds the 55 `map_texture_*` functions (at `e995240`) with `@Native`, resolved from the process on iOS and macOS. Archiving runs `strip -D` on the executable (`STRIP_STYLE = all`), which removes all of them.
- The hosted FFI build that `mapigrade` pins has a universal macOS slice (`macos-arm64_x86_64`) and an arm64-only iOS simulator slice (`ios-arm64-simulator`). The local FFI build (`MAPLIBRE_FFI_PRESETS`) builds `macos-arm64` only.
- The plugin's only link-time references to Flutter are `FlutterMethodNotImplemented` and `FlutterMethodChannel`, both for the engine token's method channel. Everything else it uses from Flutter goes through Objective-C message sends.
- Xcode applies an application's `ARCHS` and `EXCLUDED_ARCHS` to the application project's targets only. Package targets are built for the architectures of the build, unless `xcodebuild` gets the setting on its command line.

Spike results (2026-12-03, Xcode 26, Flutter 3.47.9), in the worktree `spike-strip-style` at `ffab2d7`, where the C API had 53 functions:

| Build | Static product (today) | Dynamic product |
|---|---|---|
| Archived macOS application, default strip settings | 0 of 53 exports, empty map | `mapigrade.framework` exports 53 per architecture, map appears |
| iOS archive without code signing | not measured | `mapigrade.framework` exports 53, embedded once with `MaplibreNativeC.framework` |
| New application, macOS deployment target 14.3 only: `flutter build macos --release`, macOS archive, macOS `RunnerTests` | build | build |
| New application: `flutter build ios --simulator` | fails (x86_64) | fails (x86_64) |
| New application: `flutter run` on an iOS simulator | not measured | builds arm64 only, starts |
| Example with `ARCHS = arm64`: `flutter build macos --release` | builds | fails (x86_64 link of the plugin) |
| Example with `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`: `flutter build ios --simulator` | builds | fails (x86_64 link of the plugin) |

## Goals / Non-Goals

**Goals:**
- An application builds and archives for iOS and macOS with the deployment targets as its only build settings for the plugin.
- No change to the Dart bindings, the C ABI or the native code.

**Non-Goals:**
- x86_64 iOS simulator builds. The FFI builds no x86_64 simulator slice, and we don't support Intel Macs.
- Lowering the macOS deployment target below the FFI's 14.3.
- Replacing the engine token's method channel with `PlatformDispatcher.instance.engineId` (see D304, alternative).

## Decisions

### D303. The plugin's Swift package product is dynamic

`Package.swift` declares `.library(name: "mapigrade", type: .dynamic, targets: ["mapigrade"])`. Xcode builds `mapigrade.framework`, embeds and signs it in the application's `Frameworks/`, and the executable loads it with `@rpath`. Archiving strips the executable only. The framework keeps its exports, and Dart's process lookup finds them in the loaded framework, so `@Native` and the bindings don't change.

Alternatives:

- `REFERENCED_DYNAMICALLY` (`.desc _symbol, 0x10`) on each function: kept all 53 exports in the spike, but `ld` warns that the flag is deprecated, 53 times in the application's own link step, which the package can't silence. A future linker that drops the flag would bring back the failure, in archives only.
- A table of function pointers returned by an Objective-C class method, read from Dart through the Objective-C runtime (as flutter-maplibre does): needs no build change, but replaces the 53 `@Native` declarations with lookup-based bindings and adds a list to keep in step with the header.
- A code asset built by the Dart build hook (`DynamicLoadingBundled`): splits the native code into two images built by two systems, with calls in both directions between them, and makes the hook download the FFI and compile Objective-C++, which `native_toolchain_c` doesn't support.
- A strip setting from the plugin: Swift packages can't set build settings of the application's targets, and Flutter's tooling has no way for a plugin to set them.
- `Dart_SetFfiNativeResolver`: Flutter's engine frameworks export no `Dart_` symbols, and a plugin has no isolate.

### D304. The dynamic library links its own dependencies

A static library left its undefined symbols to the application's link. A dynamic library must resolve them itself, so `Package.swift` links Foundation, CoreFoundation, IOSurface, AppKit (macOS) or UIKit (iOS), and `FlutterMacOS` (macOS) or `Flutter` (iOS), in addition to Metal and CoreVideo. Flutter's `FlutterFramework` package is an empty target. The linker finds Flutter's framework through the framework search path that Flutter sets for the build, which isn't a documented interface.

Linking Flutter's framework is what makes `ARCHS = arm64` in an application break the macOS release build: Flutter then provides an arm64-only framework, and the plugin's x86_64 link fails.

Alternative: replace the engine token's method channel with `PlatformDispatcher.instance.engineId`. The plugin then has no link-time reference to Flutter, needs no Flutter framework link, and applications that set `ARCHS = arm64` keep building. It changes the Dart and native sides of engine registration on three platforms. We accept the breaking change for applications that set `ARCHS = arm64`, and document the migration, so the alternative is only worth doing if the Flutter framework link stops working.

### D305. Applications and CI build simulator apps for the active architecture

With a dynamic product, the plugin's package target links its own x86_64 slice in a simulator build for both architectures, and no application setting reaches that target. `flutter run` on a simulator builds the active architecture only (measured in the spike). `flutter test integration_test` and `flutter drive` on a simulator are expected to build the same way; the tasks verify it. The repository's applications drop `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64` and `ARCHS = arm64`.

The CI consumer build replaces `flutter build ios --simulator --debug` with `flutter build ios --simulator --debug --config-only` followed by `xcodebuild` for the iOS simulator with `ARCHS=arm64` on the command line, which applies to the package targets as well.

Alternative: an x86_64 simulator slice in our hosted FFI builds. The `package-distribution` requirement "Hosted FFI build" requires the slices of an upstream release, and a later release pin would lose the slice again.

### D306. The local FFI build includes the macOS x86_64 preset

Without `ARCHS = arm64`, release macOS builds of the repository's applications link the plugin for x86_64. The local FFI build adds the FFI's `macos-x64` preset to `MAPLIBRE_FFI_PRESETS`, and `scripts/build_maplibre_ffi.sh` combines the two macOS frameworks with `lipo` into one universal framework before it creates the xcframework, as the FFI's packaging task does for a release. This adds the build time of one preset.

Alternative: keep `ARCHS = arm64` in the repository's applications. With a dynamic product that breaks their release macOS builds (D304).

### D307. CI checks the exports of an archived macOS application

The consumer build archives the macOS application with `xcodebuild archive` and `CODE_SIGNING_ALLOWED=NO`, and fails unless the archived `mapigrade.framework` exports every symbol that the `@Native` declarations in `bindings.dart` name. The symbol list comes from `bindings.dart`, so a new binding is checked without a change to the check. An archived iOS application needs code signing to run on a device, so it is verified by hand on the reference iPhone.

## Risks / Trade-offs

- [Flutter changes how it links plugin products, for example by forcing them static] → The CI archive check (D307) fails on the first such Flutter version.
- [The Flutter framework is no longer found through the framework search path] → The consumer build fails at link time, on every pull request that touches the package.
- [`RunnerTests` targets with a macOS deployment target below 14.3] → `flutter create` sets the deployment target on the project, which `RunnerTests` inherits. The README states the project-level setting.
- [An extra framework: Flutter's empty `FlutterFramework` package is embedded as a 64 KB framework] → Accepted.
- [Applications that keep `ARCHS = arm64` fail to build for macOS release] → Accepted: the CHANGELOG marks it **BREAKING** with the migration.
- [App Store validation of the embedded framework] → The signed archive is installed on the iPhone in the verification; an upload to TestFlight is up to the maintainers before the next release.

## Migration Plan

Applications remove `ARCHS = arm64` from `macos/Runner/Configs/AppInfo.xcconfig`, and may remove `STRIP_STYLE = non-global` and `EXCLUDED_ARCHS[sdk=iphonesimulator*] = x86_64`. To roll back, revert the product type; applications then need `STRIP_STYLE = non-global` again.
