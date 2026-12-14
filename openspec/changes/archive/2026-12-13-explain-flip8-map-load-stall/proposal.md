## Why

On the cloud Galaxy Z Flip8 `b8q-37`, maps that load their style and tiles from the network sometimes render 34 to 38 frames and then nothing, and never load. It happened in 3 of 6 network runs of the change `fix-adreno-terrain-resize-crash` and in 2 of 6 of `reproduce-playback-swap-crash`, and never on the Pixel 4a (5G). The map reports no error, so an application on such a device would display a map without tiles and couldn't react. The cause is unknown (design D519 of `fix-adreno-terrain-resize-crash`).

## What Changes

- A stress test on an experiment branch that only loads maps from the network, without size changes or playback, so that a run shows whether the maps of a process load.
- Logs that the earlier runs lacked: every map event of MapLibre (tile actions, source changes, sprite and glyph requests), MapLibre's own log, the Java stacks of all threads when a map doesn't load, the addresses that the hosts' names resolve to, and a connection check per address and per host.
- At most 8 cloud runs on `b8q-37`, after the user approves the cost.
- A recorded result in `results.md`: the cause, or the candidates that the runs excluded, and the next step.
- No change to mapigrade's packages, public API or specs. The branch is not merged.

Not in this change:

- The fix. We propose it as its own change once the cause is known.
- Other devices of the cloud catalog.
- The findings of the FFI review of 2026-12-13 (entry 15 of `docs-local/open-gaps.md`), unless one of them is the cause.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. The change has no specs (`skip_specs`): it adds a test and logs on an experiment branch and changes no behavior of the packages.

## Impact

- **Experiment branch:** a new branch from `experiment-adreno-swap-crash`, with a test in `packages/device_tests/integration_test/stress/`, test hooks in `packages/mapigrade` (Android C++ and Kotlin, Dart bindings), and `lib/playback_test.dart` or a new library for the shared parts.
- **mapigrade on `main`:** none.
- **Cost:** about $0.25 per cloud run, at most 8 runs, about $2.00. The approvals of the earlier changes don't apply.
- **Public actions:** none planned. A report to mln-rs or MapLibre Native FFI, if the cause is there, needs the user's approval and is drafted in `docs-local/`.
- **`docs-local/open-gaps.md`:** entry 14 names this change and, at the end, its result.
