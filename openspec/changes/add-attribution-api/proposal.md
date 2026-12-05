## Why

The OpenStreetMap licence (ODbL) and most commercial tile providers require visible attribution, but neither `MapigradeLayer` nor `MapigradeMap` exposes the attribution of the loaded style's sources. A developer must know and hard-code the attribution of every source of every style, as the demo does, and the `flutter_mapigrade` example shows none. The pinned FFI reports each source's attribution and when it changes, so mapigrade can expose it without an FFI change ("Attribution API" in `docs-local/open-gaps.md`).

## What Changes

- Add `MapigradeAttribution`, one attribution entry: its `text`, with HTML entities decoded, and its `link`, an `http` or `https` `Uri` or null.
- Add `MapigradeController.attribution`, a `ValueListenable<List<MapigradeAttribution>>`: the entries that the sources of the attached map's loaded style require, parsed from each source's attribution HTML, in style order, without duplicates. It is empty while the controller is detached.
- The value changes when the attribution changes: after a style load, and when a source's attribution arrives later, as with a source whose TileJSON loads after the style. During a style switch the previous value stays until the new style has loaded.
- Out of scope: an attribution widget, and a helper that converts entries to `flutter_map`'s `SourceAttribution`. The `flutter_mapigrade` example shows the attribution with `RichAttributionWidget` and opens its links with `url_launcher`.

## Capabilities

### New Capabilities
- `attribution`: the attribution of the loaded style's sources through `MapigradeController.attribution`, its parsing from HTML, and when it changes.

### Modified Capabilities
- `feature-query`: the requirement "Map controller" lists the attribution among what the controller provides, and states its value while the controller is detached.
- `package-api`: both main libraries export `MapigradeAttribution` as a shared name, and the `flutter_mapigrade` example shows the attribution.

## Impact

- Native core (`packages/mapigrade/src/core/`): the map subscribes to source changes, lists the style's sources after a style load or a source change, and sends Dart an event with the sources' attribution when it changes.
- Dart (`packages/mapigrade/lib/src/`): `MapigradeAttribution`, its HTML parser, `MapigradeController.attribution`, and the attribution of the internal `MapTextureController`.
- `flutter_mapigrade`: re-exports `MapigradeAttribution`; the example adds `url_launcher`.
- Tests: native core tests, Dart unit tests of the parser and the controller, and an integration test in `packages/test_harness`.
- Docs: the package READMEs, the CHANGELOG, and `docs/adoption-gaps.md`.
