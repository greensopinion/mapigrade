## Context

See proposal.md for motivation, and `specs/style-properties/spec.md` for the required behavior.

The FFI at the pin (769990a, `style.h`) has these functions. Each copies its inputs, returns, and later reports its result through an `mln_completion`:

```
mln_map_set_style_root_property(map, name, json)        mln_map_get_style_root_property(map, name)
mln_map_set_style_layer_property(map, layer, name, json) mln_map_get_style_layer_property(map, layer, name)
mln_map_set_global_state_property(map, name, json)      mln_map_get_global_state(map)
```

mln-rs implements them. `set_root_property_json` (`crates/mln_style/src/style/json.rs`) changes `light`, `sky`, `terrain`, `projection`, `state`, `transition` and extension members, and returns `UNSUPPORTED` for the root properties that only a style load applies. Global state lives in mln-rs's `Style`, so a style load resets it to the new style's defaults, as it resets root and layer properties.

In the native core, every call from Dart is a `Command` that `CommandQueue` (`command_queue.h`) gives to the map thread in call order, and results reach Dart only as `map_texture_event`s. Two kinds of state survive style loads today, because the map thread sets them again after each load: feature state (`feature_state.h`, design D249) and overlays. Queries are the existing request with a result: Dart passes a request ID, and `MAP_TEXTURE_EVENT_QUERY_RESULT` returns it with a status and a message. `PendingQueries` in Dart completes them in call order, and `failAll` completes the pending ones with a `StateError` on dispose.

## Goals / Non-Goals

**Goals:**
- One command path and one result event for every style call, using the existing command queue and event callback.
- Every failure of a call reaches only that call's `Future`, with a failure kind that the application can act on.

**Non-Goals:**
- Storing style changes in the core and setting them again after a style load. See the first decision.
- Validating names or values in Dart beyond JSON encoding. MapLibre validates them and its diagnostic is the message.
- Batching several changes into one rendered frame (`mln_map_begin_command_group`). It can be added later as a `MapigradeStyle` method without changing the others.

## Decisions

### Style changes belong to the loaded style

The core doesn't store properties set through `MapigradeStyle`. A style load discards them, and the application sets them again from `onStyleLoaded`.

Alternatives considered:
- Store the net value per property in the core and set it again after each load, as feature state is. Rejected because a property's value often names parts of the style, such as the `raster-dem` source of `terrain` or the ID of a layer, and the core can't know whether a new style has them. Every load would then have to report rejected stored values through `onError`, and the application couldn't tell which value a new style needs. Feature state is different: its key is data (source, source layer, feature ID), which a light and a dark variant of a style share.
- A declarative widget parameter, such as `MapigradeMap(styleRootProperties: {...})`, applied after each load and diffed on rebuild. Rejected for the same reason, and because layer properties would need nested maps keyed by layer ID, and a rejected value could reach only `onError`.

### API: `controller.style`, JSON values

```dart
final class MapigradeStyle {
  Future<void> setRootProperty(String name, Object? value);
  Future<Object?> rootProperty(String name);
  Future<void> setLayerProperty(String layerId, String name, Object? value);
  Future<Object?> layerProperty(String layerId, String name);
  Future<void> setGlobalStateProperty(String name, Object? value);
  Future<Map<String, Object?>> globalState();
}
```

`MapigradeController.style` returns one `MapigradeStyle` per controller, which calls the controller's attached map. The namespace keeps the controller's top level for queries and feature state, and gives later style calls (sources, images, command groups) a place. The method names follow the style spec's terms ("root property", "layer property", "global state").

Values are `Object?` JSON values, as `filter` and `setFeatureState` already take, so every property of the style spec, including expressions, works without a Dart type per property. Typed classes such as a `Terrain` can be added later as conveniences that produce the JSON.

Alternatives considered: flat methods on `MapigradeController`, such as `setStyleRootProperty`. Rejected because six methods with the `Style` infix crowd the controller, and later style calls would add more.

### Failures

The core reports the `mln_status` of each call. Dart maps it:

| `mln_status` | Result |
|---|---|
| `OK` | the `Future` completes with the value, or with null for a setter |
| `INVALID_STATE` | `MapigradeStyleException`, `styleNotLoaded` |
| `INVALID_ARGUMENT` | `MapigradeStyleException`, `invalidValue` |
| `UNSUPPORTED` | `MapigradeStyleException`, `unsupported` |
| `NOT_FOUND` | `MapigradeStyleException`, `notFound` |
| any other | `StateError` that names the status |

The FFI documents only the first five statuses for these functions. Another status would be a defect in mapigrade or the FFI, so it gets no failure kind that an application would have to handle.

Style failures don't go to `onError`. They are results of a call the application made and awaits, as query failures are.

Dart throws an `ArgumentError`, without a call to the map, for an empty name or layer ID, a value that `jsonEncode` rejects, and a layer ID that starts with `mapigrade-overlay-`. The overlay layers are the core's: it sets their properties again when the overlay changes and after each style load, so a change through `MapigradeStyle` would be lost at a time the application can't predict.

### Native core: two C functions and one event

```c
enum { MAP_TEXTURE_STYLE_ROOT = 0, MAP_TEXTURE_STYLE_LAYER = 1,
       MAP_TEXTURE_STYLE_GLOBAL_STATE = 2 };
int32_t map_texture_style_set(int64_t handle, int64_t request_id,
    int32_t target, const char* layer_id, const char* name,
    const char* value_json);
int32_t map_texture_style_get(int64_t handle, int64_t request_id,
    int32_t target, const char* layer_id, const char* name);
// MAP_TEXTURE_EVENT_STYLE_RESULT = 9: request_id, status (mln_status),
// message: the value as JSON for a successful get (null for no value),
// otherwise the diagnostic.
```

Both functions copy their arguments into a `Command` and return. The map thread calls the FFI function for the target with an `mln_completion`, and the completion emits `MAP_TEXTURE_EVENT_STYLE_RESULT`. When the FFI function itself returns a status other than `OK`, the map thread emits the same event with that status, so Dart has one path for every result. A successful setter's completion calls `Signal()`, as feature-state completions do, so that the map thread renders the change.

Because the commands go through `CommandQueue` with style loads, a call that Dart makes after a style change runs after the FFI call that starts the load. It then fails with `INVALID_STATE` until the new style has loaded, as the spec requires.

Alternatives considered: one C function per FFI function (six). Rejected because they differ only in which FFI function the map thread calls; the target parameter keeps the ABI and the Dart bindings small.

### Dart: pending style calls

`MapTextureController` gets `setStyleProperty` and `styleProperty` methods that take the target, with a `PendingStyleCalls` map from request ID to `Completer`. Results complete by request ID, without the in-order chain of `PendingQueries`: style values are small and are decoded synchronously, so a result can't overtake another by decoding faster. Dispose completes the pending calls with `StateError('the map was disposed')`, as it does for queries. The web controller completes every call with the `StateError` of a map that doesn't exist.

## Risks / Trade-offs

- [An application sets a property once and loses it at the next style change] → The `MapigradeStyle` documentation states the lifetime first, and the terrain demo shows the `onStyleLoaded` pattern.
- [A setter called from `onStyleLoaded` of style B runs after the application changed to style C] → It fails with `styleNotLoaded`, and the application sets the property again in the `onStyleLoaded` of C. The scenario "Ignore a load in progress" covers this.
- [A value reads back in another form, such as a color as `["rgba", ...]`] → The getter documentation states it. Applications that need their own value keep it in Dart.
- [A null global-state value sets the property to null; there is no call that restores one property's default] → The documentation states it. Setting the root `state` restores all defaults.
- [MapLibre accepts a value and draws it differently from the web SDK] → Out of scope. Any such defect is documented in `docs/upstream-fixes/` as before.
