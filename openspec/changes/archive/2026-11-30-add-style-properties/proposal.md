## Why

Applications can't change the loaded style. To turn terrain on or change its exaggeration, the terrain demo edits the style JSON and reloads the whole style, and `docs/adoption-gaps.md` lists showing and hiding style layers and setting filters as gaps for applications that move from `maplibre_gl`. The pinned FFI (769990a) changes root properties, layer properties and global-state properties of a loaded style, so mapigrade can expose these without an FFI change.

## What Changes

- Add `MapigradeStyle`, which `MapigradeController.style` returns. It sets and reads the properties of the style that the attached map has loaded:
  - root properties, such as `terrain`, `sky`, `light`, `projection`, `transition` and `state`;
  - layer properties: layout and paint properties, `filter`, `minzoom` and `maxzoom` of a style layer;
  - global-state properties, which the style's `["global-state", name]` expressions read.
- Values are JSON values (`Object?`), as filters and feature state already are. For root and layer properties, null resets the property to its default.
- Properties set through `MapigradeStyle` belong to the loaded style. Each style load discards them, and the application sets them again from `onStyleLoaded`. The core doesn't store them, because it can't know whether a new style has the sources and layers that a value names. Feature state and overlays keep their map-scoped behavior, and the documentation states the difference.
- Each setter and getter returns a `Future`. A setter's `Future` completes when the map has applied the change. A rejected call completes it with a `MapigradeStyleException`, which has a `MapigradeStyleFailure`: `styleNotLoaded`, `invalidValue`, `unsupported` or `notFound`.
- The terrain demo gets an exaggeration slider and a hillshade switch, which change the style without a reload and are set again in `onStyleLoaded`.
- Deferred: adding and removing sources, layers and images; light properties and transition options as separate calls (root `light` and `transition` cover them); typed value classes such as a `Terrain` class.

## Capabilities

### New Capabilities
- `style-properties`: setting and reading root, layer and global-state properties of the loaded style through `MapigradeController.style`, the lifetime of these changes, and the failures.

### Modified Capabilities
- `feature-query`: the requirement "Map controller" states that the controller also changes the style, and how style calls fail on a detached controller.
- `package-api`: both main libraries export `MapigradeStyle`, `MapigradeStyleException` and `MapigradeStyleFailure` as shared names.
- `demo-app`: the "Terrain" screen changes the terrain exaggeration and the hillshade visibility through `MapigradeStyle`.

## Impact

- Dart (`packages/mapigrade/lib/src/`): `MapigradeStyle`, the exception and failure types, `MapigradeController.style`, and style methods on the internal `MapTextureController` (FFI and web).
- Native core (`packages/mapigrade/src/core/`): C ABI functions that set and read style properties on the map thread, and an event that reports each call's result to Dart with its request ID.
- `MapigradeLayer` in `flutter_mapigrade` gets the API through the shared `MapigradeController`, with no change of its own.
- Tests: native core tests, Dart unit tests of the controller, and integration tests in `packages/test_harness` on macOS, iOS and Android.
- Docs: `docs/adoption-gaps.md`, the package README and CHANGELOG.
- No FFI change. The FFI pin stays at 769990a.
