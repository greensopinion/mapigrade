Paths are relative to `packages/mapigrade/`, except `scripts/`, `docs/`, `.github/`, `openspec/` and `CONTRIBUTING.md`, which are at the repository root. The checks named below:

- **Refactoring checks**: `ctest --test-dir build/native-tests --output-on-failure` passes, `flutter test integration_test -d macos` in `packages/test_harness` passes, `scripts/native_coverage.sh` passes, and `git show --stat HEAD` lists no file under `test/` (design D308), except that a commit that creates a header in `src/core/` adds the line `<header> excluded  tested by the next commit` to `test/native/coverage_thresholds.txt`, which the unit's test commit replaces with thresholds.
- **Test checks**: `ctest` passes, and `scripts/native_coverage.sh` passes with the unit's thresholds raised to the coverage it reaches, rounded down (design D310).

## 1. Coverage tooling

- [x] 1.1 Add the CMake option `MAPIGRADE_COVERAGE` and the FFI framework's header path (no link) to `core_tests` in `test/native/CMakeLists.txt` (designs D310 and D311); verify that `core_tests` builds and passes with and without the option.
- [x] 1.2 Add `scripts/native_coverage.sh` and `test/native/coverage_thresholds.txt` with the baseline thresholds of design.md, Context, and the exclusions with their reasons (`frame_ground.h` excluded until 3.6); verify that the script passes on the current tree, fails when a threshold is set above the unit's coverage, and fails when a header's line is removed.
- [x] 1.3 Run the script in the `native` job of `.github/workflows/tests.yml` after `ctest`, and write each unit's coverage to the job summary; verify the job on a pushed branch, after the user approves the push, and commit 1.1 to 1.3 as one commit.

## 2. Test layout

- [x] 2.1 Split `test/native/core_tests.cpp` into `test/native/core/check.h`, `test/native/core/main.cpp` and one `test/native/core/<unit>_test.cpp` per unit, moving each test unchanged (design D309); verify that `core_tests` runs the same test names as before, all pass, and the coverage report is unchanged. Commit.

## 3. Tests of the existing units

Each task is a test-only commit that passes the test checks.

- [x] 3.1 `command_queue_test.cpp`: every `Command` factory, `DisposeQueued`, `HasWork` and the coalescing of each kind.
- [x] 3.2 `projection_test.cpp`: the functions and lines that no test runs.
- [x] 3.3 `render_gate_test.cpp`: the three functions and two branches that no test runs.
- [x] 3.4 `buffer_state_test.cpp`: the three functions and the 16 branches that no test runs.
- [x] 3.5 `feature_state_test.cpp` and `overlay_test.cpp`: the branches that no test runs.
- [x] 3.6 `frame_ground_test.cpp` with `test/native/core/fake_projection.cpp`, the fakes of the `mln_map_projection_*` functions that `FrameGround` calls (design D311); replace the exclusion of `frame_ground.h` with thresholds.

## 4. ABI conversions (design D312)

- [x] 4.1 Move the conversions and checks of `src/core/map_texture_api.cpp` to `src/core/abi_conversion.h`, extract `FitCommandOf` and `OverlayLayersOf`, and replace the literal range checks with named constants; commit and pass the refactoring checks.
- [x] 4.2 Add `abi_conversion_test.cpp`: each conversion, each rejection, the eight gesture input types, and the notch and tap results; commit with `abi_conversion.h` at the target thresholds and pass the test checks.

## 5. FFI call and event helpers (design D313)

- [x] 5.1 Replace the 17 copies of the completion, call, discard and report sequence with `SubmitOrReport`, and the four initialization sequences with `AwaitInit`; commit and pass the refactoring checks, including the FFI tests that check error messages.
- [x] 5.2 Replace the four event constructions with `Deliver(type, fill)`; commit and pass the refactoring checks.
- [x] 5.3 Add `FillFrame` next to `FillFrameView` and use it in `map_texture_select_newest` and `MapTexture::Emit`; commit and pass the refactoring checks.

## 6. Small extractions

- [x] 6.1 Extract `FlattenHeaderRules` from `MapTexture::Init`; commit and pass the refactoring checks.
- [x] 6.2 Make `ListStyleLayersForTesting` use `LayersOf`; commit and pass the refactoring checks.

## 7. Platform test instrumentation (design D319)

- [x] 7.1 Move the Darwin test instrumentation from `MapTextureMetal.mm` and `MapigradePlugin.mm` to `darwin/mapigrade/Sources/mapigrade/MapTextureTesting.mm`; commit, pass the refactoring checks, and build the test harness for iOS (`flutter build ios --no-codesign` in `packages/test_harness`).
- [x] 7.2 Move the Android test instrumentation to `android/src/main/cpp/map_texture_android_testing.cpp` and add it to `android/src/main/cpp/CMakeLists.txt`; commit, pass the refactoring checks, and build the test harness for Android (`flutter build apk --debug` in `packages/test_harness`).
- [x] 7.3 Extract `KeepAsFallback` in `MetalRenderTarget`; commit and pass the refactoring checks.

## 8. FeatureStateFence (design D314)

- [x] 8.1 Move the feature-state counters into `src/core/feature_state_fence.h` with the operations and threads of design D314; commit and pass the refactoring checks, including `QueryWaitsForFeatureStateQueuedBeforeIt`.
- [x] 8.2 Add `feature_state_fence_test.cpp`: queries wait for commands queued before them and not for commands queued after, for unapplied, uncompleted and unrendered commands, and `Settled()`; commit at the target thresholds and pass the test checks.

## 9. OverlayState (design D315)

- [x] 9.1 Move the overlay state into `src/core/overlay_state.h`, with `Plan(layers)` returning the ordered `OverlayPlan`, and make `ReconcileOverlays` perform the plan; commit and pass the refactoring checks, including every overlay test in `map_texture_tests.mm`.
- [x] 9.2 Add `overlay_state_test.cpp`: the plan's order for install, update, removal, source option changes, style loads, rejections and missing anchors, and the state after reported FFI results; commit at the target thresholds and pass the test checks.

## 10. FrameStats (design D317)

- [x] 10.1 Move the stats, `stats_mutex_`, `latency_counted_seq_`, the `Record*` functions and the pickup wait into `src/core/frame_stats.h`; keep `last_render_start_ns_` in `MapTexture`; commit and pass the refactoring checks, including `RendersArePacedByRefreshInterval`.
- [x] 10.2 Add `frame_stats_test.cpp`; commit at the target thresholds and pass the test checks.

## 11. MapRegistry (design D318)

- [x] 11.1 Move the registry and sleep policy of `map_texture_api.cpp` into `src/core/map_registry.h` as `MapRegistry<Map>` with `SleepKindOf`, keeping every lock scope and the dispose order; commit and pass the refactoring checks, including the sleep, hidden and `DisposeEngineMaps` tests.
- [x] 11.2 Add `map_registry_test.cpp` with a fake map: handles, pause, sleep of all maps, of an engine and of hidden maps, the cache size, and engine disposal; commit at the target thresholds and pass the test checks.

## 12. FrameDemand and WakeHold (design D316)

- [x] 12.1 Move the demand and hold fields into `src/core/frame_demand.h` and extract `Classify`; make `HandleFrameResult` perform the returned action with the calls in their current order; commit and pass the refactoring checks, including the full-frame-after-wake and frame release tests.
- [x] 12.2 Add `frame_demand_test.cpp`: each result kind, stale demands, the hold's keep, replace, publish and deadline cases; commit at the target thresholds and pass the test checks.

## 13. Finish

- [x] 13.1 Set every unit's thresholds to the target, or list each unreachable branch with its reason in `coverage_thresholds.txt`; verify that `scripts/native_coverage.sh` passes. Commit.
- [x] 13.2 Update `docs/refactoring.md`: the new header-only units under Seams, the test layout, the coverage script and thresholds, and the corrected statement about `FrameGround`; update `CONTRIBUTING.md`, "Tests", with the coverage script; verify by reading both against the code.
- [x] 13.3 Search `docs/`, `openspec/specs/` and code comments for the names that the steps moved (for example `ReconcileOverlays`, `SleepKindLocked`, `HandleFrameResult`) and update each reference; verify that the search finds no stale reference. Commit 13.2 and 13.3.
- [x] 13.4 Run `ctest`, the macOS integration tests, the iOS and Android builds of 7.1 and 7.2, and the `native` CI job on the pushed branch, after the user approves the push; verify that all pass.
