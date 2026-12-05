## Context

See proposal.md for the motivation. On 2026-12-05 we read mln-rs at `91a4796`, the commit that FFI v0.202612.2 records, and found the following. Paths are relative to `crates/core/engine/src/`.

- Order: `render/orchestrator/query.rs`, `query_rendered_features_in`, merges the results by walking the style's layer list from the top. Features of 3D layers (`volume()`, which is `fill-extrusion`) are sorted by their distance from the camera, nearest first, and each one is placed at or below its own layer's place.
- Symbol state: `query/feature_index.rs` reads the source's `SourceFeatureState` for symbol features too (`FeatureSelection.feature_state`).
- Coalescing: `source/source_state.rs` cancels a queued removal when a change of the same key follows, and the reverse (`cancel_queued_removals`, `cancel_queued_changes`). `coalesce_changes` merges each source layer's removals into its changes instead of replacing them. The unit test `changes_and_removals_apply_in_call_order` covers this. The map also gives each source its whole state through `set_states`, a different path from the C++ core's queue, so the C++ defect's cause may not apply at all.

A code read doesn't show what the FFI and our core deliver end to end, so the integration tests decide (D352). `MapTexture::ApplyCommands` applies every queued command before the next render. Commands that Dart sends in one synchronous turn usually reach one render, but the map thread can wake after the first one.

The existing tests in `packages/test_harness/integration_test/feature_query_test.dart` use `featureQueryStyle` (`packages/test_harness/lib/feature_query_style.dart`). The test "a rectangle over the viewport finds every layer" and the pixel probes depend on its layers and colors. The harness serves glyphs from `asset://assets/fonts/{fontstack}/{range}.pbf`, which `polyline_style.json` uses.

## Goals / Non-Goals

**Goals:**
- One integration test per defect, which fails if the defect exists in the pinned FFI.
- Documentation, the README and the demo that agree with the test results.

**Non-Goals:**
- A unit test of the Dart side. The defects are in the renderer, and only a real map shows them.
- Tests of the C++ core or of other FFI versions.

## Decisions

### D352: The tests decide, the code read doesn't

Each test asserts the correct behavior of the `feature-query` delta spec. The doc corrections of this change assume that the tests pass on macOS, the iPhone 13 and the Pixel. If a test fails on any of them, the apply stops and we revise this change for that defect. The spec and the `MapigradeController` documentation then state the defect as a limitation, the demo keeps its workaround, and we ask the user before reporting the defect to mln-rs.

Alternative considered: write the limitations first and remove them after the tests pass. Rejected, because the code read predicts that all three pass, and revising on a failure costs less than writing text we expect to delete.

### D353: A second test style for order and symbols

Add `queryOrderStyle()` to `packages/test_harness/lib/`, next to `featureQueryStyle`, and leave `featureQueryStyle` unchanged:

- A GeoJSON source `stack` with ten identical squares around one point, each with the properties `n` (0 to 9) and an ID equal to `n`. Ten fill layers, where layer `i` has the filter `["==", ["get", "n"], i]`. `QueriedFeature` doesn't report its layer, so `n` identifies the layer that returned each feature. The layer IDs are a fixed permutation of ten words, chosen so that neither their alphabetical order nor its reverse is the style order. Map iteration in mln-rs is either hashed or sorted, and this choice makes both differ from the style order.
- Two `fill-extrusion` layers over a second point, each on its own square: the lower layer with a height of 200 m and the upper one with 20 m. A query at the point expects the feature of the tall extrusion first (D355).
- A GeoJSON source `labels` with one point feature with ID 30 and a `name`, and a symbol layer with `text-field: ["get", "name"]`, the harness glyphs, and `text-allow-overlap` and `text-ignore-placement` true so that placement always shows it.

The feature-state coalescing tests keep using `featureQueryStyle`, whose `highlights` source has the features 10 and 11 and a `feature-state` color.

Alternative considered: add the layers to `featureQueryStyle`. Rejected, because its existing tests and pixel probes would change.

### D354: Calls before one render, with rendering paused

A coalescing test needs the calls to reach the map before the same render. It calls `setRenderingPausedForTesting(true)`, makes the calls, and then resumes rendering. While rendering is paused, the map runs no render, so every call reaches the same render. One of the apply tasks checks this in `MapTexture` and confirms that a paused map applies or keeps the commands in order. If the pause doesn't guarantee this, the test makes the calls in one synchronous turn and repeats the sequence 20 times, and the design is revised to record that the test proves less.

Result of the check (task 1.1): `setFeatureState` and `removeFeatureState` push a command and signal the map thread synchronously. Each `RunOnce` of the map thread applies every queued command in order to the FFI map (`ApplyCommands`), and renders only through `ServiceDriver`, which does nothing while rendering is paused (`TryBeginRender` fails). So while rendering is paused, commands reach the map in order and no render runs. One race remains: if the map thread applied the first call before the second was pushed, and is between `ApplyCommands` and `ServiceDriver` when the test resumes rendering, it renders with the first call only. The test therefore waits 200 ms after the calls before it resumes rendering; the map thread wakes on each command's signal and applies it within that time. The tests use the pause, not the repeated sequence.

Each coalescing test then waits for a positive signal, a pixel color that differs from the color before the calls, so a pass doesn't depend on a timeout:

| Test | Before | Calls | Expected |
|---|---|---|---|
| Move a selection | 10 selected | remove key of 10, set 11 | 10 default, 11 selected |
| Removal, then a change of one feature | 10 has `{other: 1}`, drawn default | remove all of 10, set 10 selected | 10 selected |
| Two key removals | 10 and 11 selected | remove key of 10, remove key of 11 | both default |
| Source removal, then a change | 10 and 11 selected | remove all of `highlights`, set 11 | 10 default, 11 selected |

In every row the expected colors differ from the colors before the calls, so the test waits for a change that only a correct result produces. In the second row the C++ core's defect would apply the removal last and leave 10 in the default color.

### D355: Document the 3D order and test it

mln-rs orders the features of `fill-extrusion` layers by distance from the camera, nearest first, and not by layer. An application that takes the first feature as the topmost gets the extrusion that is in front, which is what a user sees. We state this in the spec and the doc comment and test it with the two extrusions of D353, so that a later FFI update that changes it fails a test.

Alternative considered: state only "topmost style layer first". Rejected, because it is wrong for extrusions, and Liberty's buildings are extrusions.

### D356: Keep the upstream documents and mark them

The three documents in `docs/upstream-fixes/` describe the defects in the C++ core, which maplibre-native PRs #4833 and #4835 fix and which are still open. Each document gets a note at its top: the pinned FFI renders with mln-rs, which doesn't have the defect, according to the integration test named in the note, on the date of the run. The "What Mapigrade does until the fix is released" sections are replaced by that note. The documents stay as the description that the PRs refer to. This change doesn't touch the PRs or issue #4834.

Alternative considered: delete the documents. Rejected, because the PRs are open and link to the defects they describe.

### D357: The demo keeps one query per layer

`QueriedFeature` has no style layer ID (not in this change), and the panel shows the layer, so the inspect screen keeps one query per style layer. Only the reason changes, in the code comment and in the `demo-app` spec. With the order defect gone, one query without `layerIds` would find the topmost feature, but it wouldn't give the layer IDs for the panel and the list of other features.

The demo deselects with `removeFeatureState(key: 'selected')` instead of `setFeatureState(selected: false)`, and shows the state that the read-back query returns for symbol features too. `StylePatch` no longer needs to return the IDs of symbol layers, and `FeaturePanel` drops `symbolLayerIds`.

## Risks / Trade-offs

- [The pause hook doesn't hold commands before one render] → D354's check task, with the repeated sequence as the fallback.
- [The symbol label isn't placed in time, so the query finds nothing] → wait for a query at the label to return the feature before setting the state, then wait for the state, as `_until` does elsewhere in the test.
- [Extrusion distances at pitch 0 are too close to order] → the heights differ by a factor of 10. If the order isn't stable at pitch 0, the test sets pitch 45 through the camera.
- [The Pixel or the iPhone shows a defect that macOS doesn't] → D352: the apply stops, and the change states the defect for that platform.
- [A later FFI update brings a defect back] → the tests fail in CI on Android and in local runs on Apple platforms.

## Migration Plan

None. The public API doesn't change. The CHANGELOG entries state which limitations no longer apply, from which version.
