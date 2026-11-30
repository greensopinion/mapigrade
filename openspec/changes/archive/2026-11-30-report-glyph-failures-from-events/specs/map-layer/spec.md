## MODIFIED Requirements

### Requirement: Failure reporting
The layer SHALL report each failure of its map to the application's failure handler, with a type that states the kind of failure and a message that describes the cause. The kinds SHALL be: loading the style or a resource it needs failed, rendering failed, and the map couldn't be created. A glyph range of a font stack that the style's symbol layers need is such a resource: when it fails to load, the message SHALL name the range, the font stack and the cause. When the map reports the same load failure again while it retries, the layer SHALL report it only once until the application gives a different style. When the application gives no failure handler, the layer SHALL report the failure through Flutter's error reporting, naming the package as the source. A failure SHALL NOT be thrown into the application's code, and the application SHALL continue to run. Reporting failures SHALL NOT replace a MapLibre log callback that the application set.

#### Scenario: Style fails to load
- **WHEN** an application places the layer with an unreachable style URL and a failure handler
- **THEN** the handler receives a load failure with a message that describes the cause, and the application continues to run

#### Scenario: No failure handler
- **WHEN** an application places the layer with an unreachable style URL and no failure handler
- **THEN** Flutter's error reporting receives the load failure once, with the package named as the source, and the application continues to run

#### Scenario: Map can't be created
- **WHEN** creating the layer's map fails
- **THEN** the handler receives a creation failure, the layer occupies the viewport without drawing anything, and the overlays after it are still drawn

#### Scenario: Glyphs fail to load
- **WHEN** the style has a symbol layer whose `text-font` is `["Missing Font"]`, and the server of the style's `glyphs` URL answers every request with HTTP status 404
- **THEN** the handler receives a load failure whose message names the glyph range and `Missing Font`, once per failed range, and the map keeps rendering the other layers
