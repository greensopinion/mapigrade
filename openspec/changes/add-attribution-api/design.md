## Context

See proposal.md for the motivation. The pinned FFI (f466a5b) gives each source's attribution text in `mln_style_source_info.attribution`, from `mln_map_list_style_sources()`. A source with a `url` has an empty attribution until its TileJSON loads, which raises `MLN_RUNTIME_EVENT_MAP_SOURCE_CHANGED` with the source ID. mln-rs also raises that event when a GeoJSON source's data is replaced, so every update of a `MapigradePolylineLayer` raises it. The core subscribes to neither the event nor the source list today (`kMapEventMask` in `map_texture.cpp`).

Overlay sources (`mapigrade-overlay-<id>-source-<n>`) are added without an attribution.

## Goals / Non-Goals

**Goals:**
- One event to Dart per change of the combined attribution, and none for GeoJSON data updates.

**Non-Goals:**
- Attribution of overlay sources: overlays can't set one yet. The runtime style API (gap 2 in `docs-local/open-gaps.md`) adds it, and then has to react to its own sources' changes.
- Showing only the sources that visible layers use, as maplibre-gl-js does.

## Decisions

### D325: The core lists the sources and reports changed attribution

The runtime event callback marks the attribution dirty on `MLN_RUNTIME_EVENT_MAP_STYLE_LOADED`, and on `MLN_RUNTIME_EVENT_MAP_SOURCE_CHANGED` for a source whose ID doesn't start with `mapigrade-overlay-`, and signals the map thread. The map thread calls `mln_map_list_style_sources()` when the attribution is dirty and no list is pending. The completion keeps the non-empty attribution texts in list order, and emits a new `MAP_TEXTURE_EVENT_ATTRIBUTION` with them as a JSON array of strings in `message`, only when they differ from the last emitted list. A list that fails, as while a new style loads, emits nothing; the `STYLE_LOADED` that follows lists again. A dirty mark that arrives while a list is pending lists again after it completes.

```
event callback                     map thread                  completion
STYLE_LOADED ----------+
SOURCE_CHANGED(id) ----+--> dirty --> list sources --------> texts != last?
 (not an overlay id)                  (one at a time)           | yes
                                                                v
                                                  MAP_TEXTURE_EVENT_ATTRIBUTION
```

Alternatives: forwarding every source event to Dart sends one event per polyline update; reading only the changed source with `mln_map_get_style_source()` misses removed sources and the order, and a style has few sources, so listing them all costs little.

During a style switch, the previous value stays without extra code: nothing lists the sources of the new style before its `STYLE_LOADED`.

### D326: Dart parses the HTML

`MapTextureController` gives the texts as a `ValueListenable<List<String>>`. `MapigradeController` subscribes to it when it gets its map, parses each text into `MapigradeAttribution` entries, leaves out duplicates, and sets its `ValueNotifier` only when the list differs (`listEquals`). On release, it unsubscribes and sets an empty list.

The parser is hand-written for the subset in the `attribution` spec: `a` elements with `href`, other tags removed, character references decoded. Alternative: the `html` package, rejected because it adds a dependency to the package for one small grammar. The parser is tolerant: an `a` element without an end tag ends at the end of the text.

Parsing in C++ was rejected: the parser is easier to unit-test in Dart, and the core keeps no Dart-facing types.

### D327: Links only for http and https

An `href` with another scheme, or that isn't absolute, gives no link, so that an application that opens every link can't be made to open `javascript:` or `file:` URIs from a third-party style.

## Risks / Trade-offs

- [The order of `mln_map_list_style_sources()` may differ from the order of the style document] → The spec states the map's order; the integration test checks entries, not the order of sources.
- [Attribution HTML that the parser doesn't expect, such as nested `a` elements] → The text is kept and only the link is lost; unit tests cover the forms of the styles in the demo.
- [A list per TileJSON load] → A style has a few sources, each loads its TileJSON once.

## Migration Plan

None: the API is new. The `package-api` delta corrects the counts of exported names, which were one less than the API tests' lists before this change.
