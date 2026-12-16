## MODIFIED Requirements

### Requirement: Map widget
`mapigrade` SHALL provide `MapigradeMap`, a widget that displays a map style in its full size, through a Flutter `Texture` on macOS, iOS and Android and through a canvas element on web, as the `map-texture` capability describes. It SHALL take a `StyleSource`, an initial camera, camera limits, gesture options, an optional `MapigradeController`, an optional `MapigradeCameraController`, header rules, an optional default `User-Agent`, an optional `MapigradeMetrics`, experimental options, callbacks for a loaded style and for failures, the tap callbacks of the `map-gestures` capability, and children drawn above the map. It SHALL NOT depend on `flutter_map`. Header rules, the default `User-Agent`, `asset://` URLs, the Android network security configuration, the terrain drape memory limit and the experimental options SHALL behave as the `map-layer` requirements "HTTP headers", "Default User-Agent", "Flutter assets", "Android network security configuration", "Terrain drape memory limit" and "Experimental map options" describe for `MapigradeLayer`. Failures SHALL be reported as the `map-layer` requirement "Failure reporting" describes, with the types `MapigradeLoadException`, `MapigradeRenderException`, `MapigradeCreateException` and `MapigradeOverlayException`. The metrics object SHALL behave as the `map-layer` requirement "Metrics" describes for the layer. On web, the map SHALL NOT send the default `User-Agent`, because the browser sets `User-Agent`, and the browser MAY replace a `User-Agent` that a header rule sets; the map SHALL send the headers of header rules with each request, and a request with such headers SHALL NOT follow a redirect. On web, an `asset://` URL SHALL load the Flutter asset of the web build.

#### Scenario: Map displayed
- **WHEN** an application places a `MapigradeMap` with a style URL and an initial camera
- **THEN** the widget shows the style at that camera once the style has loaded, and `onStyleLoaded` is called once

#### Scenario: Style changed
- **WHEN** the application rebuilds the widget with a different style URL
- **THEN** the map keeps its camera and shows the new style, and `onStyleLoaded` is called again

#### Scenario: Style fails to load
- **WHEN** the style URL can't be loaded
- **THEN** the failure callback receives one `MapigradeLoadException`, and the application keeps running

#### Scenario: Default User-Agent
- **WHEN** an application places a `MapigradeMap` with `defaultUserAgent: 'ExampleApp/1.2'` and no header rules
- **THEN** each HTTP request of the map has `User-Agent: ExampleApp/1.2`

#### Scenario: No flutter_map
- **WHEN** an application that depends only on `mapigrade` places a `MapigradeMap`
- **THEN** `flutter_map` isn't in the application's dependency graph

#### Scenario: Overlay failure in a MapigradeMap
- **WHEN** a `MapigradeMap` has a style overlay in its children with a layer that names a source that neither the style nor a style overlay has
- **THEN** the failure callback receives one `MapigradeOverlayException` with the failure `sourceMissing`

#### Scenario: Header rule on web
- **WHEN** on web an application places a `MapigradeMap` with the rule `https://tiles.example.com/**` and the header `X-Access-Key: k1`, and the tile server allows that header in its CORS preflight response
- **THEN** each tile request to `tiles.example.com` has `X-Access-Key: k1`, and the map displays the tiles

#### Scenario: Default User-Agent on web
- **WHEN** on web an application places a `MapigradeMap` with `defaultUserAgent: 'ExampleApp/1.2'`
- **THEN** the map displays its style, and its requests have the browser's `User-Agent`

#### Scenario: Asset style on web
- **WHEN** on web an application places a `MapigradeMap` with a style at `asset://assets/style.json` that the application lists as an asset
- **THEN** the map displays the style

#### Scenario: Default terrain drape memory limit
- **WHEN** an application places a `MapigradeMap` without `experimental`
- **THEN** the map is created with a terrain drape memory limit of 268,435,456 bytes

#### Scenario: No terrain drape memory limit
- **WHEN** an application places a `MapigradeMap` with `experimental: ExperimentalMapOptions(terrainDrapeMemoryLimitBytes: null)`
- **THEN** the map is created without a terrain drape memory limit
