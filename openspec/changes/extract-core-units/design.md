## Context

See proposal.md for the motivation. Paths are relative to `packages/mapigrade/`, except `scripts/`, `docs/`, `.github/`, `openspec/` and `CONTRIBUTING.md`, which are at the repository root.

`core_tests` (`test/native/core_tests.cpp`, 1,182 lines) tests the header-only units in `src/core/`. It doesn't include the FFI headers or link the FFI. Its tests are functions registered in a table in `main`, and a `CHECK` macro counts failures. `map_texture_tests` (`test/native/map_texture_tests.mm`) runs `MapTexture` on the FFI with headless Metal targets, and `ffi_redirect.h` redirects the core's FFI calls to the recording wrappers in `ffi_wrappers.mm` (design D187 of the adopt-ffi-core-executor change). The `native` job of `.github/workflows/tests.yml` builds and runs both on `macos-26`.

The existing tests reach the code only through the C ABI (`map_texture_*`, including the `*_for_testing` functions), the `RenderTarget` interfaces (`FakeSurfaceTarget`, `FakeBufferTarget`), `SleepKind`, `MapTexture::ListStyleLayersForTesting` and the FFI wrappers. No test names a function or field that this change moves.

Coverage of the header-only units by `core_tests`, measured with clang source-based coverage on 2026-12-04:

| Unit | Lines | Functions | Branches |
|------|-------|-----------|----------|
| `overlay.h` | 99.1% | 100% | 85.6% |
| `feature_state.h` | 100% | 100% | 82.5% |
| `buffer_state.h` | 91.1% | 87.0% | 85.7% |
| `render_gate.h` | 88.9% | 66.7% | 80.0% |
| `projection.h` | 52.5% | 66.7% | 100% |
| `command_queue.h` | 38.5% | 41.7% | 100% |
| `frame_ground.h` | not built | | |

`frame_ground.h` calls `mln_map_projection_*` functions, so `core_tests` can't build it without the FFI. `docs/refactoring.md` lists it as tested by `core_tests`; that is wrong.

## Goals / Non-Goals

**Goals:**
- Each refactoring preserves behavior, and the unchanged FFI tests and integration tests show it.
- The decisions that move out of `MapTexture` and the C ABI are testable in `core_tests` without the FFI.
- The header-only units reach 100% of lines and functions and at least 95% of branches in `core_tests`, and CI keeps them there.

**Non-Goals:**
- Changing a thread, a lock scope, the order of FFI calls, or the order in which handles are released.
- Changing the public Dart API, a C ABI function or a C ABI struct.
- Replacing the 26 checks of the target kind (`AsSurfaceTarget()`, `AsBufferTarget()`) with polymorphism. No new target kind is planned, and the branches depend on the `BufferState` lock and on the order of FFI calls.
- A shared registry of engines for the three platforms, a `WithMap` helper for the C ABI's handle lookups, moving the release registry out of `map_texture.cpp`, and moving `SetPaused` or `SetSleep` out of `registry_mutex`.
- Removing or rewriting FFI tests that overlap new core tests.
- A coverage target for code that links the FFI (`map_texture.cpp`, `map_texture_api.cpp`) or for platform code.
- Clang thread safety annotations.
- The Android steps, which are in the change `android-target-cleanup`.

## Decisions

### D308: Two commits per step, with the existing tests unchanged

Each step is a refactoring commit and then, if the step creates or extends a testable unit, a test commit. A refactoring commit changes no file under `test/`, so a reviewer checks that it preserves behavior by checking that the tests it passes are the tests from before it. It passes `ctest` (`core_tests`, `map_texture_tests`, `ffi_headless_test`) and `flutter test integration_test -d macos` in `packages/test_harness`. The test commit adds tests of the unit and raises the unit's coverage thresholds (D310).

`map_texture_tests.mm`, `ffi_wrappers.*`, `ffi_redirect.h` and the integration tests don't change in this change. They test the FFI integration that a core test can't, and later changes depend on them.

Alternative: write characterization tests first, then refactor. The existing tests already cover the moved code through the C ABI, and tests written for the old structure would need rewriting after each step.

### D309: One test file per unit

`core_tests.cpp` is split into `test/native/core/<unit>_test.cpp`, one file per header-only unit. `test/native/core/check.h` defines `CHECK` and a registration macro that adds a named test to a list in a function-local static, and `test/native/core/main.cpp` runs every registered test and returns the number of failures. All files build into the one `core_tests` executable. The split moves the existing tests unchanged, in a test-only commit before any test is added.

Alternative: a test framework such as doctest or GoogleTest. It adds a third-party dependency and a notice entry for registration and failure output that the macro provides.

### D310: Coverage is measured per unit and enforced with thresholds that only increase

`scripts/native_coverage.sh` builds `core_tests` with `-fprofile-instr-generate -fcoverage-mapping` (CMake option `MAPIGRADE_COVERAGE`), runs it, and reads `llvm-cov report` for each header in `src/core/`. `test/native/coverage_thresholds.txt` has one line per header: its minimum lines, functions and branches percentages, or `excluded` with the reason. The script fails when a unit is below a threshold and when a header in `src/core/` has no line, so a new unit can't skip the check. Headers without code to cover (`render_target.h`, `mln.h`, `map_texture_api.h`) and the files that link the FFI are `excluded` with their reason.

The thresholds start at the coverage in Context, rounded down. A test commit sets its unit's thresholds to the coverage it reaches, rounded down. A new unit starts at the target: 100% of lines and functions and 95% of branches. A branch that a test can't reach, for example a check of an FFI status that the fakes can't fail, is listed in the threshold file with its reason, and the unit's branch threshold is set accordingly. The `native` CI job runs the script after `ctest` and writes each unit's coverage to the job summary.

Alternative: report only. The thresholds then erode without anyone deciding it.

### D311: `core_tests` includes the FFI headers and fakes the FFI functions it calls

The ABI conversions use `mln_*` types, and `FrameGround` calls `mln_map_projection_*` functions. `core_tests` compiles with the FFI framework's headers (`-F` only) and doesn't link the FFI. `test/native/core/fake_projection.cpp` defines the `mln_map_projection_*` functions that `FrameGround` calls, with results a test sets (a link seam). An FFI function that a header-only unit calls and that no fake defines fails the `core_tests` link, which shows that the unit isn't header-only.

Alternatives: run `FrameGround`'s tests in `map_texture_tests` with `ffi_redirect.h`; the tests then need a map and the FFI. A template parameter for the projection functions changes production code only for the tests.

### D312: The ABI conversions and checks move to `src/core/abi_conversion.h`

`ReadHeaderRules`, `CameraOf`, `LimitsOf`, `GestureOptionsOf` with `Axis`, `TapZoom` and `Decay`, `GestureInputOf` and `GestureResultOf` move from the anonymous namespace of `map_texture_api.cpp` to `abi_conversion.h`, namespace `map_texture::abi`. Two functions are extracted from inline checks: `FitCommandOf` from `map_texture_fit_bounds` and `OverlayLayersOf` from `map_texture_overlay_set_layers`. The range checks `mode <= 2` and `placement_kind > 2` compare with named constants defined next to the enums they range over. The `extern "C"` functions keep the handle lookup and the call to `MapTexture`.

### D313: Helpers for FFI calls and events

In `map_texture.cpp`, `SubmitOrReport(what, completion, call)` makes an FFI call with a completion and, when the FFI refuses the call, discards the completion and reports the status as now. It replaces the 17 copies of that sequence. `AwaitInit(what, call)` replaces the four copies of the waiter, call, wait and `init_error_` sequence. Each error message keeps its text.

`Deliver(type, fill)` takes `callback_mutex_`, returns if the callback is gone, allocates an event with the handle and type, lets `fill` set the other fields, and calls `callback_`. It replaces the four copies in `CheckSettled`, `ReportTransitionEnded`, `EmitRequestResult` and `Emit`. `callback_mutex_` stays held across `callback_`, so no event follows a dispose.

`FillFrame(info, out)` in `map_texture.h`, next to `FillFrameView`, writes the frame fields that `map_texture_frame` and `map_texture_event` share; `map_texture_select_newest` and `Emit` call it.

### D314: `FeatureStateFence` owns the rule that queries wait for feature state

`src/core/feature_state_fence.h` holds the counters of the rule that a query waits until a frame includes every feature-state command queued before it: queued, queued before the newest query, applied, submitted, completed, and the newest render update generation of a completed command. Its operations keep each counter's thread and atomicity:

| Operation | Thread | Replaces |
|-----------|--------|----------|
| `Queued()` | any (atomic) | `feature_state_queued_.fetch_add` |
| `QueriesQueued()` | caller holds `queries_mutex_` | `feature_state_queued_before_queries_ = ...` |
| `Applied()`, `Submitted()` | map thread | `++feature_state_applied_`, `++feature_state_submitted_` |
| `Completed(generation)` | any (atomic) | the completion's compare-exchange and `fetch_add` |
| `QueriesMayRun(rendered_generation)` | map thread | the condition in `RunQueries` |
| `Settled()` | map thread | the two terms in `AtRest` |

`rendered_update_generation_` stays in `MapTexture`, because `AtRest` uses it for more than the rule; the fence takes it as a parameter.

### D315: `OverlayState` keeps the overlays and plans their reconciliation

`src/core/overlay_state.h` holds `Overlay`, `OverlaySource`, the overlays, the sources to remove, the changed flag, the reported missing anchors and the rejected layer versions. It applies the overlay commands to the kept state, resets the submitted state after a style load, and records rejections. `Plan(layers)` returns an `OverlayPlan`: the ordered list of FFI operations that make the style match the kept state (remove layers, remove sources, add sources, send data, add and move layers, report missing anchors), which `ComputeAnchor` and `PlanLayers` in `overlay.h` already compute in part. `MapTexture::ReconcileOverlays` performs the operations in the list's order. Where the code today updates the kept state from an FFI call's result, the shell reports the result to `OverlayState`, so the plan doesn't assume success.

The order of the operations is behavior (designs D199, D201, D203 and D224 of the add-mapigrade-polyline-layer change), so the core tests check the order of each plan. `OverlayState` is map-thread state. The layer list query, `style_loads_`, `layer_list_mutex_` and `rejected_layers_mutex_` stay in `MapTexture`; the map thread passes the rejections to `OverlayState` as now.

### D316: `FrameDemand`, `WakeHold` and the classification of a frame result

`src/core/frame_demand.h` holds the armed demand (outstanding, token, slot, renders ahead, stale) with `repaint_wanted_` in `FrameDemand`, and the hold after a wake (holding, deadline, kept slot and info, designs D303 to D306 of the full-frame-after-wake change) in `WakeHold`. `Classify(result, demand, hold, now_ns)` is a pure function of the frame result's fields that returns what `HandleFrameResult` does: drop a stale result, release a failed one, publish, keep a partial frame in place of the kept one, or end the hold. `HandleFrameResult` performs the returned action with the FFI and `BufferState` calls in their current order, including `ReleaseFrame` before the slot release (design D223). All of it is map-thread state; the time is a parameter.

### D317: `FrameStats` owns the stats and their lock

`src/core/frame_stats.h` holds `map_texture_stats`, `stats_mutex_`, `latency_counted_seq_` and the `Record*` functions, and computes the pickup wait that `SelectNewest` and `Present` duplicate. `last_render_start_ns_` stays in `MapTexture` as map-thread pacing state: `RecordRender` takes the previous start as a parameter, and the map thread updates the field in the same call as now. Only the map thread reads or writes it, so no thread observes a difference.

### D318: `MapRegistry` owns the live maps and the sleep policy

`src/core/map_registry.h` holds the handle registry, the next handle, the pause, the sleep of all maps and of each engine, the hidden maps and the maximum cache size, under one mutex. The pure function `SleepKindOf(all_asleep, engine_asleep, hidden)` replaces `SleepKindLocked`. `MapRegistry` is a template on the map type, so the core tests use a fake map that records `SetPaused` and `SetSleep`; `map_texture_api.cpp` uses `MapRegistry<MapTexture>`. Each lock scope stays as it is: `SetPaused` and `SetSleep` are called under the lock at creation and in `SetAllPaused`, and outside it in `ApplySleepStates`; the class comment states this. `DisposeEngineMaps` keeps its order of erase, `Dispose` and then `FinishReleases` (designs D290 of the sleep-maps-when-hidden change and D297 of the light-sleep-when-covered change). The release registry in `map_texture.cpp` doesn't move.

### D319: The platform test instrumentation moves to its own files

The thread names, memory census, released-buffer tracking and other functions that exist for tests move unchanged from `MapTextureMetal.mm` and `MapigradePlugin.mm` to `MapTextureTesting.mm`, and from `map_texture_android.cpp` to `map_texture_android_testing.cpp`, which `android/src/main/cpp/CMakeLists.txt` adds to the library. SwiftPM compiles the new Darwin file without a change to `Package.swift`. `BufferSet::Release` keeps its call that records a released buffer. `MetalRenderTarget` gets `KeepAsFallback(buffer)` for the three places that release `fallback_` and retain another buffer.

### D320: Order of the steps

Tooling and tests of the existing units come first, so the later steps have the larger safety net and each test commit can state its coverage. The steps without a new unit come next, so the later extractions use `SubmitOrReport` and `Deliver`. The steps that touch locks and frame release come last.

```
 tooling (D310, D311) -> split core_tests (D309) -> tests of existing units
   -> ABI conversions (D312) -> FFI and event helpers, FillFrame (D313) -> small extractions
   -> platform test instrumentation (D319)
   -> FeatureStateFence (D314) -> OverlayState (D315) -> FrameStats (D317)
   -> MapRegistry (D318) -> FrameDemand and WakeHold (D316)
   -> final thresholds -> docs
```

## Risks / Trade-offs

- [A moved function runs on another thread or under another lock] → Each moved function keeps its thread statement, each decision above names the thread of each operation, and a refactoring commit that changes a lock scope is a defect of the step, not a decision.
- [The order of FFI calls changes in the overlay plan or in `HandleFrameResult`] → The plan is an ordered list that the core tests check, and the FFI tests (`OverlayRemoveDeletesLayersThenSource` and others) record the calls through the FFI wrappers.
- [An error message changes in `SubmitOrReport`] → The FFI tests that check messages run in each refactoring commit; the helper takes the message's parts unchanged.
- [The coverage script behaves differently on the CI runner] → The tooling task runs it in CI before any threshold is raised.
- [Fakes of FFI functions in `core_tests` diverge from the FFI] → Only `FrameGround`'s projection functions are faked; the FFI tests keep testing `FrameGround` with the real FFI.
- [The FFI tests take about as long as now, and a refactoring commit needs the macOS integration tests (about 40 s per test)] → Accepted; they are the safety net of D308.
- [About 25 commits] → Each refactoring commit has one refactoring and no test change, so it is reviewed as moved code.

## Migration Plan

None: no public API, C ABI or behavior changes. Each commit is reverted on its own; a test commit depends on its refactoring commit.
