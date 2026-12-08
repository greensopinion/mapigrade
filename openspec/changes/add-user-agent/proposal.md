## Why

Every HTTP request of a map has the header `User-Agent: mln-rs/<version>`, which names neither the application nor its developer. Tile providers such as OpenStreetMap require a `User-Agent` that identifies the application, and an application can't set one today: `HttpHeaderRule` rejects the name, and the map widgets have no parameter for it. MapLibre Native FFI has accepted an application's `User-Agent` since release 0.202612.2, both as a value for all of a runtime's requests and as a header of a header rule.

## What Changes

- `MapigradeMap` and `MapigradeLayer` get the optional parameter `defaultUserAgent`. The map sends its value as the `User-Agent` of every HTTP request for which no header rule sets a `User-Agent`. The map sends the value as given and appends nothing to it. Without the parameter the map sends `mln-rs/<version>` as before.
- `HttpHeaderRule` accepts the header `User-Agent`. For the requests that the rule matches, its value replaces the default `User-Agent`. The rule semantics don't change: a request gets the headers of the first matching rule only.
- A widget throws an `ArgumentError` that names `defaultUserAgent` for a value that is empty, contains only spaces and tabs, or contains a character other than printable ASCII and horizontal tab.
- The widgets read `defaultUserAgent` when they create the map, as they read `httpHeaders`.
- The READMEs and CHANGELOGs of both packages state the parameter, the rule header and how they combine.

Nothing breaks: the parameter is new, and the only change for existing code is that `HttpHeaderRule` no longer throws for `User-Agent`.

Not in this change: a default that names the application without the application setting it, product tokens that mapigrade appends, and a `User-Agent` for the demo.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `map-layer`: the requirement "HTTP headers" allows `User-Agent` in a rule and states that it replaces the default; a new requirement "Default User-Agent" describes the parameter.
- `map-widget`: the requirement "Map widget" adds the parameter to `MapigradeMap` and refers to the `map-layer` requirement.

## Impact

- `packages/mapigrade`: `HttpHeaderRule`, `MapigradeMap`, `MapTextureController.create` and its platform functions, the C ABI function `map_texture_create`, and the native core, which passes the value to `mln_runtime_options.user_agent`.
- `packages/flutter_mapigrade`: `MapigradeLayer` and the widget that creates its map.
- `packages/test_harness`: integration tests with local HTTP servers.
- Documentation: both READMEs, both CHANGELOGs, and the doc comments of `HttpHeaderRule` and of the parameter.
- No change to the FFI pin or to dependencies.
