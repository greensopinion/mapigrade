## MODIFIED Requirements

### Requirement: HTTP headers
The layer SHALL accept a list of header rules from the application. Each rule SHALL consist of a URL pattern and a set of HTTP headers, each a name and a value. For each HTTP request that the map sends, the map SHALL add the headers of the first rule, in list order, whose pattern matches the complete URL of the request, and SHALL add no application headers when no rule matches. A pattern SHALL be compared with the URL byte for byte and case-sensitively, where `*` matches any run of characters that contains no `/`, `**` matches any run of characters, `?` matches one character other than `/`, and `\` makes the next character literal. The rule's constructor SHALL throw an `ArgumentError`, in every build, for a header whose name isn't a valid HTTP field name, whose value contains a control character other than horizontal tab, or whose name is one that MapLibre or the platform HTTP client manages; the message SHALL name the header and SHALL NOT contain its value. The layer SHALL read the rules when it creates its map; when the application rebuilds a layer that is in the tree with different rules, the map SHALL keep sending the rules it was created with. Requests that the map serves from its cache or from local files SHALL NOT be affected.

#### Scenario: Header sent to a matching host
- **WHEN** an application places the layer with a style whose tiles are on `https://tiles.example.com/`, and the rule `https://tiles.example.com/**` with the header `X-Access-Key: k1`
- **THEN** each tile request to `tiles.example.com` carries `X-Access-Key: k1`

#### Scenario: Header not sent to another host
- **WHEN** the style from the previous scenario also loads glyphs from `https://fonts.example.org/`
- **THEN** the glyph requests carry no `X-Access-Key` header

#### Scenario: First matching rule wins
- **WHEN** the rules are `https://tiles.example.com/v2/**` with `X-Access-Key: k2`, followed by `https://tiles.example.com/**` with `X-Access-Key: k1`
- **THEN** a request to `https://tiles.example.com/v2/1/2/3.pbf` carries `k2` only, and a request to `https://tiles.example.com/v1/1/2/3.pbf` carries `k1`

#### Scenario: Single-segment wildcard
- **WHEN** the rule is `https://*.example.com/**`
- **THEN** a request to `https://a.example.com/x` carries the rule's headers, and a request to `https://attacker.example/x.example.com/x` doesn't

#### Scenario: Header that MapLibre manages
- **WHEN** an application creates a rule, in a release build, whose header name is `Host`, or whose header value contains a line feed
- **THEN** the constructor throws an `ArgumentError` that names the header and doesn't contain its value

#### Scenario: Rules changed on a layer in the tree
- **WHEN** the application rebuilds a layer in the tree with a rule that has a different header value
- **THEN** the map keeps sending the value it was created with, and the layer creates no other map

### Requirement: Camera prediction
The system SHALL provide a camera prediction mode for the layer, with a lead given as a number of display refresh intervals. The layer SHALL provide one alignment option with two values: camera prediction at a stated lead, or no alignment. A lead that isn't greater than 0 SHALL make the layer throw an `ArgumentError` that names `lead` when it is inserted into the tree or rebuilt with that alignment, in every build; the alignment's constructor stays `const`. Camera prediction with a lead of 1 SHALL be the layer's default. In the prediction mode the system SHALL set the map camera to the converted `flutter_map` camera extrapolated by the lead from the camera's velocity over the last Flutter frames, for center, zoom and bearing. When the `flutter_map` camera hasn't changed since the previous Flutter frame, the predicted camera SHALL equal the converted camera. With either value, the system SHALL draw the displayed map frame at the position of the layer, without moving, scaling or rotating it.

#### Scenario: Default layer
- **WHEN** an application places the layer without configuring its alignment, and the `flutter_map` camera pans at a constant speed
- **THEN** the camera the map renders is ahead of the converted camera by 1 refresh interval of that movement, and the displayed map frame is drawn at the position of the layer

#### Scenario: Steady pan
- **WHEN** the prediction mode is on with a lead of n refresh intervals, and the `flutter_map` camera pans at a constant speed
- **THEN** the camera the map renders is ahead of the converted camera by n refresh intervals of that movement, in the direction of the pan

#### Scenario: Camera at rest
- **WHEN** the prediction mode is on and the `flutter_map` camera stops changing
- **THEN** a later displayed map frame reports the converted camera, and the map and the overlays meet the requirement "Alignment at rest"

#### Scenario: Antimeridian
- **WHEN** the prediction mode is on and the `flutter_map` camera pans across the antimeridian
- **THEN** the velocity uses the shorter longitude difference, and the predicted camera does not jump by a world width

#### Scenario: No alignment
- **WHEN** the layer is configured with no alignment, and the `flutter_map` camera moves
- **THEN** the map camera is the converted camera, the displayed map frame is drawn at the position of the layer, and no strips are uncovered at the viewport edges

#### Scenario: Lead of 0
- **WHEN** a release build places the layer with `LayerAlignment.prediction(lead: 0)`
- **THEN** the layer throws an `ArgumentError` that names `lead` when it is inserted into the tree, and Flutter reports it
