# Refactoring mapigrade

This file lists the tests to run after a refactoring, the seams that tests use, and the constraints that a refactoring must keep. The full test instructions are in [CONTRIBUTING.md](../CONTRIBUTING.md), "Tests". Paths are relative to the repository root.

## Tests

| Area changed | Tests to run | Notes |
|--------------|--------------|-------|
| Any Dart | `flutter analyze --fatal-infos` at the repository root | analyzes every package |
| `packages/mapigrade/lib/` | `flutter test` in `packages/mapigrade` | |
| `packages/flutter_mapigrade/lib/` | `flutter test` in `packages/flutter_mapigrade` | |
| `packages/mapigrade/src/core/` | the C++ core tests in `packages/mapigrade/test/native` (CMake and `ctest`) | `core_tests` builds from the core headers only; `map_texture_tests` and `ffi_headless_test` link the FFI |
| Native code, code on the map thread, the C ABI | `flutter test integration_test -d macos` in `packages/test_harness` | about 40 s per test; needs network access |
| iOS and Android code | integration tests on the simulator, the emulator or a device | ask before a device run |

## Seams

- **Header-only core units** (`packages/mapigrade/src/core/`): `CommandQueue`, `BufferState`, `RenderGate`, the projection, the overlay placement and layer plans, `FeatureStateStore` and `FrameGround`. `packages/mapigrade/test/native/core_tests.cpp` tests them without the FFI. Extract a new decision from `map_texture.cpp` into a unit of this kind and test it there.
- **FFI preprocessor seam** (`packages/mapigrade/test/native/ffi_redirect.h`): renames FFI functions to wrappers in `ffi_wrappers.mm`, which record calls and can return a failure that a test sets (design D187 of the adopt-ffi-core-executor change). Use it in `map_texture_tests.mm` to test how `MapTexture` handles an FFI call or failure.
- **`*ForTesting` members of `MapTexture`**: read access for tests. Prefer extracting a testable unit to adding another such member.
- **`MapTextureController`** (`packages/mapigrade/lib/src/texture/map_texture_controller.dart`): the Dart interface over the native map. `packages/mapigrade/test/map/fake_map_controller.dart` implements it for widget and controller tests.
- **Test hooks** (`packages/mapigrade/lib/src/testing.dart`): call the same functions as the lifecycle and memory warning handlers.

## Constraints

- **Threads**: each public member of `MapTexture` (`packages/mapigrade/src/core/map_texture.h`) states the thread it runs on; [architecture.md](architecture.md), "Threads", describes the threads. Keep the thread of each operation and the scope of each lock.
- **C ABI**: `packages/mapigrade/lib/src/texture/bindings.dart` mirrors `packages/mapigrade/src/core/map_texture_api.h` by hand. Change both together.
- **Package boundary**: nothing under `packages/mapigrade/lib/` imports `flutter_map`, and its sources and README don't name `flutter_map`, `flutter_mapigrade` or `MapigradeLayer`. `packages/mapigrade/test/texture_boundary_test.dart` checks the imports.
- **Public API**: `packages/mapigrade/test/api_test.dart` lists the exported names; update it when a refactoring changes them. Removing or renaming an exported name is a breaking change; add a CHANGELOG entry with the migration.
- **Design decisions**: code and [architecture.md](architecture.md) cite decisions as "design Dnnn" with the change name; they are in `openspec/changes/archive/*/design.md`. A refactoring that contradicts one needs a new decision.
- **Shared logic**: logic that the Darwin and Android code both need belongs in `packages/mapigrade/src/core/`.
