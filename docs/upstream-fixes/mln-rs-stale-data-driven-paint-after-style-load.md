# mln-rs: a layer with feature-state paint keeps the previous style's colors after a style load

This document describes a suspected defect in mln-rs (github.com/maplibre/mln-rs), the Rust port of MapLibre Native that MapLibre Native FFI uses. The OpenSpec change `update-ffi-b8074e8` found it. On 2026-11-29 we confirmed its cause with a headless reproduction in mln-rs and wrote a fix with a test. We haven't reported it upstream.

## Summary

After a map loads a second style whose layers have the same IDs as the first style's, a line layer whose `line-color` is a `feature-state` expression keeps the colors of the first style. The other layers of the second style are drawn with their new paint.

## How we found it

The integration test "state is kept when switching from a dark to a light style" (`packages/test_harness/integration_test/feature_query_test.dart`) shows `featureQueryStyle(dark: true)` from `packages/test_harness/lib/feature_query_style.dart`, sets `{selected: true}` on feature 10 of the source `highlights`, and then rebuilds the map with `featureQueryStyle()`, the light style. The two styles have the same sources and layer IDs and differ only in paint:

- `background-color`: `#202020` (dark) or `#ffffff` (light);
- `line-color` of `routes` and `unnamed`: `#c0c0c0` or `#404040`;
- `line-color` of `highlights`: `["case", ["boolean", ["feature-state", "selected"], false], "#ff0000", <default>]`, with the default `#00ff00` (dark) or `#0000ff` (light).

After the light style loaded (`onStyleLoaded` called a second time), the map drew the light background and the light route lines, but the `highlights` line without state stayed `#00ff00` for at least 10 s, and the test timed out waiting for `#0000ff` (screenshot and pixel probe on macOS, 2026-11-29).

| FFI commit (mln-rs) | Platform | Result |
|---|---|---|
| `b8074e8` (`576b7b7`) | macOS | failed, 2 of 2 runs |
| `b8074e8` (`576b7b7`) | iOS simulator | passed |
| `4371ff6` (`71769bb`) | macOS | passed |

The 49 mln-rs commits after `576b7b7` on 2026-11-29 include none that names this behavior.

## Cause

We first found the cause by reading mln-rs at `576b7b7`, and then confirmed it with the reproduction below and with temporary log output in the code. Paths are relative to `crates/` at `576b7b7`.

- The renderer diffs the new style against the old one. A changed data-driven paint value counts as a layout change (`LayerChange::Relaid`), so `highlights` needs a relayout. An expression with `feature-state` counts as data-driven, because `feature-state` sets the `FEATURE` dependency. The source `highlights` has the same ID and type in both styles, so its render source and tiles stay.
- Constant paint, such as the background and `routes` colors, is applied to the existing tiles at once (`mln_engine/src/tile_store/contents.rs`, `layer_properties_updated`). A data-driven color is a vertex attribute that the tile's layout fills in, so it changes only when the tile is laid out again with the new style.
- The map publishes a parsed style to the renderer before the style's GeoJSON sources have their descriptions: the GeoJSON source describes its data on a background thread (`DESCRIBES_IN_BACKGROUND`, `mln_builtins/src/sources/geojson/mod.rs`), and the map applies each description to the style in a later update. When a frame renders before the description arrives, `GeoJsonOrigin::update` returns `None`, and `RenderTileSource::update` returns before it updates the cover (`mln_engine/src/source/render_tile_source.rs`), so the update's `needs_relayout` is lost.
- When the description arrives, no layer changed in that update, so `needs_relayout` is false: the tiles load the new data, but `SourceTiles` replaces a tile's style only with `needs_relayout` (`mln_engine/src/tile_store/source_tiles.rs`). The tiles are laid out with the old style, and the old default color stays in their vertices until they are created again.

The log output of the reproduction's failing case showed this sequence after the second style load:

```
orch source=highlights relayout=true changes=[("background", Restyled), ("highlights", Relaid)]
geojson same=false has_data=false relayout=true   # frame before the description: no cover
geojson same=false has_data=true relayout=false   # description arrives: tiles reload, keep their style
```

In the passing case, the first frame after the style load had the description (`has_data=true relayout=true`), and `SourceTiles` replaced the tile's style.

The defect needs a frame between the style's publication and the source's description. With inline data, whether that frame happens depends on timing (see the results below). An earlier version of this document said that `StyleLoaded` comes after the description. That is wrong: the style loader reports `LoadEvent::Loaded`, which the map emits as `StyleLoaded`, right after the parse (`mln_engine/src/map/style_loader.rs`, `parse`), before any description. Mapigrade's re-set of feature state (D249) still isn't needed for the defect: the reproduction sets no feature state.

## Reproduction

The test loads style A: a white background and a line layer on a GeoJSON source, with the `case` expression above and the default `#00ff00`. It renders until the map is loaded, then loads style B, which differs only in the default `#0000ff`, renders until the map is loaded, and reads the line's center pixel. The map is in continuous mode, because in static mode the GeoJSON origin clears the tiles when the data changes. We first ran the tests with the `case` expression above. Feature state isn't needed for the defect: with `["match", ["get", "kind"], "route", <color>, "#000000"]` on a feature with `"kind": "route"`, the test on `main` gave the same results with and without the fix, and the inline-data runs at `576b7b7` and `71769bb` gave the same counts. The test on `main` uses that expression.

The source's data is at a URL whose request the test's resource provider holds, so the test controls whether a frame renders before the description:

- data before the first frame: the test answers the request, waits until the map's style has the description, then renders;
- frame before the data: the test renders one frame, then answers the request.

We also ran it with inline data, rendering at once after the style load, as mapigrade does.

| mln-rs | Data before the first frame | Frame before the data | Inline data |
|---|---|---|---|
| `71769bb` | `#0000ff` | `#00ff00` | `#0000ff`, 10 of 10 runs |
| `576b7b7` | `#0000ff` | `#00ff00` | `#00ff00`, 20 of 20 runs |
| `main` (`f112979`) | `#0000ff` | `#00ff00` | not run |
| `main` (`f112979`) with the fix | `#0000ff` | `#0000ff` | not run |

So `71769bb` has the defect too. With inline data, the description arrived before the first frame at `71769bb` and after it at `576b7b7`, which matches mapigrade's results on macOS. We haven't found which change between the two commits changed that order.

The tests are in local clones, not pushed:

- `576b7b7`: `crates/mln_headless/tests/source_tiles/geojson.rs` in `/Users/dgreen/git/mln-rs-576b7b7`, with the inline-data loop;
- `71769bb`: `crates/mln_runtime/tests/style_load_relayout.rs` in `/Users/dgreen/git/mln-rs-71769bb`, where `tile_store/` didn't exist yet (the same code is in `mln_renderer/src/sources/render_tile_source.rs` and `mln_renderer/src/tile/source_tiles.rs`);
- `main`: `a_new_style_lays_out_the_tiles_its_source_keeps` in `crates/mln_runtime/tests/source_tiles/geojson.rs`, on the branch `fix-geojson-relayout-after-style-load` in `/Users/dgreen/git/mln-rs-main`, with the fix. On `main`, `mln_headless` no longer exists; its tests moved to `mln_runtime`.

## Fix

On the branch `fix-geojson-relayout-after-style-load` (uncommitted), `RenderTileSource` keeps a `needs_relayout` that arrives while its origin returns no cover, and passes it to the next update that has a cover (`crates/mln_engine/src/source/render_tile_source.rs`, field `relayout_pending`). It applies to every tile source whose origin returns no cover, not only GeoJSON.

With the fix, `cargo nextest run -p mln-rs-engine -p mln-rs-runtime -p mln-rs-builtins` passed (2197 tests), and `CI=true mise run check` passed. We ran `mise run test`, the whole suite, twice. In the first run, `terrain_dem_tiles::a_continuous_map_over_far_dem_tiles_that_flip_settles` failed: a frame rendered within 300 ms after the map went idle. That test passed 15 of 15 runs alone with the fix and 15 of 15 without it, and the second whole-suite run passed all 3238 tests. We take the first run's failure to be timing under the suite's load, not the fix. We haven't run mapigrade's integration test with the fix, because that needs an FFI build from the patched mln-rs.

## Draft issue

Title: Tiles a GeoJSON source keeps after a style load stay laid out with the previous style

> When a map loads a style whose GeoJSON source has the same ID and type as the previous style's, and a frame renders before the new source's data is described, the source's tiles keep the previous style's data-driven paint. For example, a line whose `line-color` is `["case", ["boolean", ["feature-state", "selected"], false], "#ff0000", "#0000ff"]` stays at the previous style's default color. Constant paint, such as a background color, changes.
>
> The style diff marks the layer `Relaid`, but in that frame `GeoJsonOrigin::update` has no description and returns no cover, and `RenderTileSource::update` returns before `update_cover`, so the update's `needs_relayout` is lost. When the description arrives, `needs_relayout` is false, and `SourceTiles` doesn't give the tiles the new style.
>
> With inline data, whether the frame renders before the description depends on timing. A test can control it with data at a URL whose request it holds.

## Draft pull request

Title: `fix(engine): lay out the tiles a source keeps for a style that loads before its data`

> A source's update that needs its tiles laid out again could come while the source's origin returned no cover, such as the first frame after a style load, before a GeoJSON source has its data. `RenderTileSource::update` then returned before it updated the cover, and the relayout was lost: the kept tiles loaded the new data with the previous style, so data-driven paint, such as a `feature-state` color, kept the previous style's values.
>
> `RenderTileSource` now keeps such a relayout and applies it with the next update that has a cover.

The commit message ends with `Assisted-by: Claude Opus 5.5 <noreply@anthropic.com>`, as mln-rs's `AGENTS.md` asks. mln-rs's `AGENTS.md` also asks a pull request that changes what users see for before and after screenshots, and asks to open it as a draft.

## Next steps

1. Decide whether to file the issue and open the pull request, with the drafts above.
2. Before the pull request: commit the fix with its test.
3. Optionally, find the change between `71769bb` and `576b7b7` that made the frame come before the description with inline data.
