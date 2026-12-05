## Why

`MapTexture` (`packages/mapigrade/src/core/map_texture.cpp`, 3,328 lines, and `map_texture.h`) has about 85 fields and 110 methods in groups that share no fields: overlays, the feature-state rule for queries, frame demand, the hold after a wake, stats, camera generations, settling and the gesture recognizer. Most of its decisions are interleaved with FFI calls, so only `map_texture_tests`, which runs a map on the FFI, can test them. The C ABI (`map_texture_api.cpp`) keeps about 280 lines of pure conversions and checks, and the registry of maps with its sleep policy, where only tests with a real map reach them. Every change to the map adds to these two files: the last 9 commits to `map_texture.cpp` all changed `map_texture.h`, `map_texture_api.*` and `bindings.dart` with it.

The header-only units that `core_tests` tests without the FFI cover 84.6% of their lines; `command_queue.h` 38.5%, and `frame_ground.h` has no test, although `docs/refactoring.md` lists it as tested. Nothing measures or enforces this coverage.

## What Changes

- Measure the coverage of the header-only units in `src/core/` by `core_tests`, and fail the `native` CI job when a unit drops below its threshold. The thresholds start at the current coverage and are raised by each commit that adds tests, up to 100% of lines and functions and 95% of branches.
- Split `core_tests.cpp` into one test file per unit, built into the one `core_tests` executable.
- Add tests that cover the existing units' gaps, including `FrameGround`.
- Extract from `MapTexture` and the C ABI, without changing behavior, header-only units that `core_tests` tests: the ABI conversions and checks, the feature-state rule for queries, the overlay state and its reconciliation plan, the frame demand and the hold after a wake, the frame stats, and the map registry with its sleep policy.
- Remove duplicated code in `MapTexture` and the C ABI: the FFI call and error report idiom, the event construction, and the copy of frame fields into the ABI structs.
- Move the test instrumentation of the Darwin and Android platform code into files of its own.
- Keep `map_texture_tests.mm`, `ffi_wrappers.*` and the integration tests unchanged; they are the safety net of each refactoring.

No public Dart API, C ABI function or struct layout changes.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The change keeps the package's behavior, so no requirement changes, and the change sets `skip_specs: true`.

## Impact

- `packages/mapigrade/src/core/`: `map_texture.cpp`, `map_texture.h`, `map_texture_api.cpp`, and new header-only units.
- `packages/mapigrade/darwin/mapigrade/Sources/mapigrade/`: `MapTextureMetal.mm`, `MapigradePlugin.mm`, and a new file for test instrumentation, which SwiftPM compiles without a change to `Package.swift`.
- `packages/mapigrade/android/src/main/cpp/`: `map_texture_android.cpp`, a new file for test instrumentation, and the Android `CMakeLists.txt`.
- `packages/mapigrade/test/native/`: `core_tests.cpp` split into one file per unit, `CMakeLists.txt`, a coverage threshold file.
- A coverage script under `scripts/`, and the `native` job of `.github/workflows/tests.yml`.
- `docs/refactoring.md` and `docs/architecture.md`.
- The Android changes to the image bookkeeping and the session target replacement are in the separate change `android-target-cleanup`.
