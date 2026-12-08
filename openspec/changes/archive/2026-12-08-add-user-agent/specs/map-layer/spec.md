## MODIFIED Requirements

### Requirement: HTTP headers
The layer SHALL accept a list of header rules from the application. Each rule SHALL consist of a URL pattern and a set of HTTP headers, each a name and a value. For each HTTP request that the map sends, the map SHALL add the headers of the first rule, in list order, whose pattern matches the complete URL of the request, and SHALL add no application headers when no rule matches. A pattern SHALL be compared with the URL byte for byte and case-sensitively, where `*` matches any run of characters that contains no `/`, `**` matches any run of characters, `?` matches one character other than `/`, and `\` makes the next character literal. The rule's constructor SHALL throw an `ArgumentError`, in every build, for a header whose name isn't a valid HTTP field name, whose value contains a control character other than horizontal tab, or whose name is one that MapLibre or the platform HTTP client manages; the message SHALL name the header and SHALL NOT contain its value. `User-Agent` SHALL NOT be one of the managed names: a rule MAY set it, and for the requests that the rule matches, its value SHALL replace the `User-Agent` that the map sends otherwise, which the requirement "Default User-Agent" describes. The layer SHALL read the rules when it creates its map; when the application rebuilds a layer that is in the tree with different rules, the map SHALL keep sending the rules it was created with. Requests that the map serves from its cache or from local files SHALL NOT be affected.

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

#### Scenario: User-Agent in a rule
- **WHEN** an application places the layer with the rule `https://tiles.example.com/**` and the header `User-Agent: TilesClient/2.0`, and the style also loads glyphs from `https://fonts.example.org/`
- **THEN** each request to `tiles.example.com` has exactly one `User-Agent` header, with the value `TilesClient/2.0`, and the glyph requests have the default `User-Agent`

#### Scenario: Rules changed on a layer in the tree
- **WHEN** the application rebuilds a layer in the tree with a rule that has a different header value
- **THEN** the map keeps sending the value it was created with, and the layer creates no other map

## ADDED Requirements

### Requirement: Default User-Agent
The layer SHALL accept an optional default `User-Agent` from the application, as the parameter `defaultUserAgent`. With a value, the map SHALL send exactly that value, with nothing added, as the `User-Agent` header of every HTTP request for which the first matching header rule sets no `User-Agent`, including requests that no rule matches. Without a value, the map SHALL send MapLibre's default `User-Agent` for those requests. A request that the map sends after a redirect to another origin (scheme, host and port) SHALL have the default `User-Agent`, also when a rule set the `User-Agent` of the redirected request.

The layer SHALL throw an `ArgumentError` that names `defaultUserAgent`, in every build, when it is inserted into the tree or rebuilt with a value that is empty, that contains only spaces and horizontal tabs, or that contains a character other than printable ASCII (U+0020 to U+007E) and horizontal tab. The layer SHALL read the value when it creates its map; when the application rebuilds a layer that is in the tree with a different valid value, the map SHALL keep sending the value it was created with.

#### Scenario: Default sent on every request
- **WHEN** an application places the layer with `defaultUserAgent: 'ExampleApp/1.2 (+https://example.com)'` and no header rules
- **THEN** the style, sprite, glyph and tile requests each have exactly one `User-Agent` header, with the value `ExampleApp/1.2 (+https://example.com)`

#### Scenario: No default given
- **WHEN** an application places the layer without `defaultUserAgent` and without header rules
- **THEN** each request has the `User-Agent` that MapLibre sends by default, which starts with `mln-rs/`

#### Scenario: Rule without a User-Agent
- **WHEN** an application places the layer with `defaultUserAgent: 'ExampleApp/1.2'` and the rule `https://tiles.example.com/**` with the header `X-Access-Key: k1`
- **THEN** each request to `tiles.example.com` carries `X-Access-Key: k1` and `User-Agent: ExampleApp/1.2`

#### Scenario: Rule with a User-Agent
- **WHEN** an application places the layer with `defaultUserAgent: 'ExampleApp/1.2'` and the rule `https://tiles.example.com/**` with the header `User-Agent: TilesClient/2.0`
- **THEN** each request to `tiles.example.com` has `User-Agent: TilesClient/2.0`, and each request to another host has `User-Agent: ExampleApp/1.2`

#### Scenario: Redirect to another origin
- **WHEN** the application of the previous scenario requests a tile from `tiles.example.com`, and the server answers with a redirect to `https://storage.example.net/`
- **THEN** the request to `storage.example.net` has `User-Agent: ExampleApp/1.2`

#### Scenario: Invalid default
- **WHEN** a release build places the layer with `defaultUserAgent: ''`, or with a value that contains `é` or a line feed
- **THEN** the layer throws an `ArgumentError` that names `defaultUserAgent` when it is inserted into the tree, and creates no map

#### Scenario: Default changed on a layer in the tree
- **WHEN** the application rebuilds a layer in the tree with a different valid `defaultUserAgent`
- **THEN** the map keeps sending the value it was created with, and the layer creates no other map
