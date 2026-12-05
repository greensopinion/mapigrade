# Refactoring mapigrade

This file lists the tests to run after a refactoring, the seams that tests use, and the constraints that a refactoring must keep. The full test instructions are in [CONTRIBUTING.md](../CONTRIBUTING.md), "Tests". Paths are relative to the repository root.

## Tests

| Area changed | Tests to run | Notes |
|--------------|--------------|-------|
| Any Dart | `flutter analyze --fatal-infos` at the repository root | analyzes every package |
| `packages/mapigrade/lib/` | `flutter test` in `packages/mapigrade` | |
| `packages/flutter_mapigrade/lib/` | `flutter test` in `packages/flutter_mapigrade` | |
| `packages/mapigrade/src/core/` | the C++ core tests in `packages/mapigrade/test/native` (CMake and `ctest`), and `scripts/native_coverage.sh` | `core_tests` builds from the core headers and the FFI headers, without linking the FFI; `map_texture_tests` and `ffi_headless_test` link the FFI |
| Native code, code on the map thread, the C ABI | `flutter test integration_test -d macos` in `packages/test_harness` | about 40 s per test; needs network access |
| iOS and Android code | integration tests on the simulator, the emulator or a device | ask before a device run |

## Seams

- **Header-only core units** (`packages/mapigrade/src/core/`): the C ABI's argument conversions (`abi_conversion.h`), `CommandQueue`, `BufferState`, `RenderGate`, the projection, the overlay placement and layer plans, `OverlayState` and its plan of FFI operations, `FeatureStateStore`, `FeatureStateFence`, `FrameGround`, `FrameStats`, `MapRegistry`, `FrameDemand`, `WakeHold` and `Classify`, the Android target's images (`ImageSlots`), and its window surface across a replacement (`WindowSwap`). `core_tests` tests them without linking the FFI: each unit `<name>.h` has its tests in `packages/mapigrade/test/native/core/<name>_test.cpp`, which registers each test with the `TEST` macro of `check.h`. Extract a new decision from `map_texture.cpp` into a unit of this kind and test it there.
- **Projection link seam** (`packages/mapigrade/test/native/core/fake_projection.cpp`): defines the `mln_map_projection_*` functions that `FrameGround` calls, with results that a test sets. An FFI function that a unit calls and that no fake defines fails the `core_tests` link.
- **Coverage thresholds** (`packages/mapigrade/test/native/coverage_thresholds.txt`): `scripts/native_coverage.sh` builds `core_tests` with clang source-based coverage, runs it, and fails when a file in `src/core/` is below one of its thresholds or has no line in the file, or when a line names a file that doesn't exist. A commit that adds a unit lists it as `excluded` with the reason `tested by the next commit`; the commit with its tests replaces that line with thresholds at the coverage reached, rounded down to one decimal. Never lower a threshold; list each branch that no test can reach, with its reason, above the file's line.
- **Platform test instrumentation** (`packages/mapigrade/darwin/mapigrade/Sources/mapigrade/MapTextureTesting.mm` and `packages/mapigrade/android/src/main/cpp/map_texture_android_testing.cpp`): the C ABI functions that exist only for tests, such as the memory census and the released-buffer tracking. Add new ones there.
- **FFI preprocessor seam** (`packages/mapigrade/test/native/ffi_redirect.h`): renames FFI functions to wrappers in `ffi_wrappers.mm`, which record calls and can return a failure that a test sets (design D187 of the adopt-ffi-core-executor change). Use it in `map_texture_tests.mm` to test how `MapTexture` handles an FFI call or failure.
- **Fake render targets** (`FakeSurfaceTarget` and `FakeBufferTarget` in `packages/mapigrade/test/native/map_texture_tests.mm`): a surface target and a buffer target on headless Metal textures. Test a core operation that the Android target calls, such as `MapTexture::ReplaceSessionTarget` from a target task, with `FakeSurfaceTarget`; Android has no native unit tests.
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
