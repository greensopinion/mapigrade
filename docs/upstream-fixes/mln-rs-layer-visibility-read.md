# mln-rs: reading a layer's `visibility` returns no value

This document describes a defect in mln-rs (github.com/maplibre/mln-rs), the Rust port of MapLibre Native that MapLibre Native FFI uses. The OpenSpec change `add-style-properties` found it on 2026-11-30. We reported it as maplibre/mln-rs#1221 on 2026-11-30, with the fix in maplibre/mln-rs#1222.

## Summary

`mln_map_get_style_layer_property(map, layer, "visibility")` completes with no value, also after `mln_map_set_style_layer_property(map, layer, "visibility", "none")` succeeded and the map stopped drawing the layer. Through mapigrade, `MapigradeController.style.layerProperty(layerId, 'visibility')` completes with null.

Setting `visibility` works. Reading paint properties, `filter`, `minzoom`, `maxzoom`, `source` and `source-layer` works.

## How we found it

The native test `StylePropertiesRoundTrip` (`packages/mapigrade/test/native/map_texture_tests.mm`) sets the `visibility` of a background layer to `"none"` and reads it back. The read completed with `MLN_STATUS_OK` and no value, also 300 ms later. The integration test "hide a layer" (`packages/test_harness/integration_test/style_properties_test.dart`) showed the same on macOS: the map stopped drawing the layer, and `layerProperty` completed with null. Both ran with the pinned FFI `769990a` (mln-rs `34f4215`).

## Cause

We read mln-rs at `ff5be29` (`main` at `f112979` plus one commit). `Style::layer_property_json` (`crates/mln_style/src/style/json.rs`) handles `filter`, `source`, `source-layer`, `minzoom`, `maxzoom` and extension members itself, and passes every other name to `Layer::property` (`crates/mln_style/src/layer/mod.rs`). `Layer::property` reads only the properties of the layer's type. `visibility` is a member of every layer, stored in `LayerBase` (`visibility` and `visibility_expression`), so `Layer::property` returns an undefined property, and the read completes with no value.

`Layer::set_property` handles `visibility` after the type's properties reject it, which is why setting it works. `Layer::serialize` writes it into `layout`, which is why a layer's JSON has it.

## Fix

In `layer_property_json`, add a `"visibility"` arm that returns the visibility expression when there is one, `"none"` for `VisibilityType::None`, and no value otherwise, as `Layer::serialize` does.

## Effect on mapigrade

The `MapigradeStyle.layerProperty` documentation states that `visibility` reads back as null. The native test checks that setting `visibility` succeeds, and the integration test that the map stops drawing the layer; neither checks the read-back. Remove both exceptions when the pinned FFI has the fix.
