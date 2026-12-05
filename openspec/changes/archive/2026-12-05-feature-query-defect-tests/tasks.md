## 1. Test setup

- [x] 1.1 Read `MapTexture` and `map_texture_set_paused_for_testing` and record in design D354 whether a paused map runs no render and keeps the commands it receives in order until it resumes. Verify: D354 states the result and which form the coalescing tests take (pause, or the repeated sequence).
- [x] 1.2 Add `queryOrderStyle()` to `packages/test_harness/lib/` as D353 describes: the `stack` source and ten fill layers with permuted IDs, the two `fill-extrusion` layers, and the `labels` source with its symbol layer and the harness glyphs. Verify: `flutter analyze` in `packages/test_harness` reports no issues, and a test that shows the style and queries the viewport finds a feature of each of the 13 layers.

## 2. Integration tests

- [x] 2.1 Add the test "several layers at one point are ordered topmost first" to `feature_query_test.dart`: query at the `stack` point without `layerIds`, and assert that the values of `n` are 9 down to 0. Verify: it passes on macOS.
- [x] 2.2 Add the test "layer IDs in another order give the style order": the same query with the ten IDs in a fixed order that is neither the style order nor its reverse. Verify: it passes on macOS.
- [x] 2.3 Add the test "overlapping extrusions are ordered nearest first": query at the extrusion point and assert that the tall extrusion's feature comes first (pitch 45 if pitch 0 doesn't give a stable order, D353 risks). Verify: it passes on macOS 5 times in a row.
- [x] 2.4 Add the test "a label's query returns its feature state": wait until a query at the label with the symbol layer's ID returns feature 30, set `{selected: true}`, and wait until the query returns that state. Verify: it passes on macOS.
- [x] 2.5 Add the four coalescing tests of the table in D354 to the group "feature state", with the form that task 1.1 chose. Verify: each passes on macOS.
- [x] 2.6 Run `feature_query_test.dart` on macOS, on the iPhone 13 and on the Pixel, one background command per device, and record the results in this task. Verify: every test passes on all three. If a test of 2.1 to 2.5 fails, stop and revise this change for that defect (D352) before any task of groups 3 to 5. Result, 2026-12-05: all 29 tests passed on macOS (`flutter test`), the Pixel 4a (5G) (`flutter test`) and the iPhone 13 (`flutter drive --profile`).

## 3. Documentation

- [x] 3.1 In `packages/mapigrade/lib/src/mapigrade_controller.dart`, replace "those of the topmost style layer first" with the order of the `feature-query` spec, including `layerIds` in any order and the `fill-extrusion` exception. In `setFeatureState` or `removeFeatureState`, state that calls take effect in call order, also before the same render. Verify: `flutter analyze` reports no issues, and the doc comments match the requirements "Query results" and "Feature state" of the delta spec.
- [x] 3.2 In `packages/mapigrade/lib/src/queried_feature.dart`, state on `state` that features of symbol layers have their state too. Verify: the doc comment matches the delta spec.
- [x] 3.3 In `packages/flutter_mapigrade/README.md`, remove the list "Defects in MapLibre Native limit queries and feature state" and its workarounds, keep the sentence that results don't name the style layer, and state the order as in 3.1. Check whether the `flutter_mapigrade` example queries one layer at a time because of the order, and if so, decide with the user whether to change it. Verify: `git grep -n "4833\|4834\|4835" packages/` finds nothing.
- [x] 3.4 Add a note to the top of each document in `docs/upstream-fixes/` (`maplibre-query-result-order.md`, `maplibre-symbol-query-feature-state.md`, `maplibre-feature-state-coalescing.md`), and replace each section "What Mapigrade does until the fix is released", as D356 describes, with the names of the tests of group 2 and the date of the run of 2.6. Verify: each document names its test, and none states that Mapigrade is affected.
- [x] 3.5 In `docs/adoption-gaps.md`, remove the three defects from "Map features" and keep the sentence that results don't name the style layer. Verify: the section names no MapLibre Native defect.
- [x] 3.6 Find the first release whose FFI pin was mln-rs-based in the history of `packages/mapigrade/maplibre_ffi.lock` and the release tags. Add an entry to the Unreleased section of both CHANGELOGs, following `~/.claude/rules/changelog-entries.md`: the three limitations that the README listed don't apply since that release, with the result order. Verify: each entry names only public API and says what a user can now rely on.

## 4. Demo

- [x] 4.1 In `packages/demo/lib/src/inspect/inspect_screen.dart`, deselect with `removeFeatureState(key: 'selected')`, and change the comments on the per-layer queries and on deselection to the reasons of D357. Verify: `flutter analyze` in `packages/demo` reports no issues, and no comment in `packages/demo/lib` cites D193 for the order or for coalescing.
- [x] 4.2 Remove the symbol-layer case from `FeaturePanel` (`symbolLayerIds` and the text "not returned for labels and icons") and from `StylePatch`, and update `packages/demo/test/inspect/feature_panel_test.dart` and the style patch tests. Verify: `flutter test` in `packages/demo` passes, run in the way CONTRIBUTING.md states.
- [x] 4.3 (Skipped by the user on 2026-12-05.) Run the demo on macOS and check the scenarios of the `demo-app` delta spec "Feature state of a label" and "Select features of one source layer in turn" by hand with Liberty over Nice. Verify: the label's panel shows `selected: true`, and after each choice exactly the chosen building is highlighted.

## 5. Checks

- [x] 5.1 Run `openspec validate feature-query-defect-tests --strict`. Verify: it reports the change as valid.
- [x] 5.2 Run the analyzer and the unit tests of all four packages as CI does. Verify: both pass.
