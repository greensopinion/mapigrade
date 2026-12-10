# attribution Specification

## Purpose

Applications show the attribution that the sources of the loaded style require, without knowing the sources of each style, through `MapigradeController.attribution`.

## Requirements

### Requirement: Attribution of the loaded style
`MapigradeController` SHALL have an `attribution` getter that returns a `ValueListenable<List<MapigradeAttribution>>`. Its value SHALL be the attribution entries of every source of the style that the attached map has loaded that has a non-empty attribution, including sources the map adds for overlays: the entries of each source in the order of its attribution text, and the sources in the order in which the map lists them. An entry equal to an earlier entry, with the same text and link, SHALL be left out. The value SHALL be an empty list while the controller is detached, and while its attached map has not loaded a style. When the controller is attached to a map that has loaded a style, the value SHALL be that map's attribution.

`MapigradeAttribution` SHALL have a `text`, a non-empty `String`, and a `link`, a `Uri` or null, and SHALL be equal to another `MapigradeAttribution` with the same text and link.

#### Scenario: Style with attribution
- **WHEN** a map with a controller loads a style whose source has the attribution `<a href="https://www.openstreetmap.org/copyright">&copy; OpenStreetMap contributors</a>`
- **THEN** the controller's `attribution` value is one entry with the text `© OpenStreetMap contributors` and the link `https://www.openstreetmap.org/copyright`

#### Scenario: Two sources with the same attribution
- **WHEN** the loaded style has two sources with the same attribution
- **THEN** the value contains the entries of that attribution once

#### Scenario: Style without attribution
- **WHEN** the loaded style has no source with an attribution
- **THEN** the value is an empty list

#### Scenario: Controller detached
- **WHEN** the map widget that a controller is attached to is removed from the tree
- **THEN** the controller's `attribution` value is an empty list, and its listeners are notified

#### Scenario: Controller attached to a loaded map
- **WHEN** an application gives a controller to a widget whose map has loaded a style with attribution
- **THEN** the controller's `attribution` value is that style's attribution

### Requirement: Attribution entries parsed from HTML
The system SHALL make the entries of a source from its attribution text, which the style specification allows to contain HTML, as follows:

- Each `a` element with an `href` attribute SHALL start an entry. The text before it, back to the previous `a` element or the start of the attribution, SHALL be the start of that entry's text, and the text after the last `a` element SHALL be the end of the last entry's text.
- An attribution without an `a` element SHALL be one entry without a link.
- An entry's `link` SHALL be the `href` value when it is an absolute URI with the scheme `http` or `https`, and null otherwise.
- In an entry's text, HTML tags SHALL be removed, character references such as `&copy;`, `&amp;`, `&#169;` and `&#xA9;` SHALL be decoded, runs of white space SHALL be one space, and white space and the separators `|`, `·`, `,` and `;` SHALL be removed from its start and end. An entry whose text is then empty SHALL be left out.

#### Scenario: Several links
- **WHEN** a source's attribution is `<a href="https://openfreemap.org">OpenFreeMap</a> <a href="https://www.openmaptiles.org/">&copy; OpenMapTiles</a> Data from <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>`
- **THEN** its entries are `OpenFreeMap`, `© OpenMapTiles` and `Data from OpenStreetMap`, with their links

#### Scenario: Separators between links
- **WHEN** a source's attribution is `<a href="https://a.example">A</a> | <a href="https://b.example">B</a>`
- **THEN** its entries are `A` and `B`

#### Scenario: Text after the last link
- **WHEN** a source's attribution is `Map data &copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors`
- **THEN** its entry is `Map data © OpenStreetMap contributors` with the link `https://www.openstreetmap.org/copyright`

#### Scenario: Plain text
- **WHEN** a source's attribution is `© Example Tiles`
- **THEN** its entry is `© Example Tiles` without a link

#### Scenario: Link that isn't http or https
- **WHEN** a source's attribution is `<a href="javascript:alert(1)">Example</a>`
- **THEN** its entry is `Example` without a link

### Requirement: Attribution changes
The system SHALL update the `attribution` value when the attached map's attribution changes, and SHALL NOT notify listeners when the value stays equal. The value SHALL change after a style load, and when a source of the loaded style gets its attribution after the style loaded, as a source with a `url` does when its TileJSON loads. While the map loads another style, the value SHALL stay that of the previous style until the new style has loaded. Changing the data of a GeoJSON source, such as the polylines of a `MapigradePolylineLayer` or the data of a GeoJSON source of a `MapigradeStyleOverlay`, SHALL NOT change the value. Adding or removing a style overlay whose sources have an attribution SHALL change the value.

#### Scenario: Attribution from TileJSON
- **WHEN** the loaded style has a source with a `url` whose TileJSON has an attribution
- **THEN** after the TileJSON loads, the value contains that attribution's entries

#### Scenario: Style switch
- **WHEN** an application gives the map a style with another attribution
- **THEN** the value stays the previous style's attribution until the new style has loaded, and then is the new style's attribution, with one notification

#### Scenario: Polylines change
- **WHEN** an application changes the polylines of a `MapigradePolylineLayer` on the map
- **THEN** the `attribution` listeners are not notified

#### Scenario: Style overlay with an attributed raster source
- **WHEN** an application adds a style overlay with a `raster` source whose JSON has the attribution `© Example Radar`
- **THEN** after the map has added the source, the value contains the entry `© Example Radar`, and after the application removes the style overlay, it doesn't

#### Scenario: Style overlay GeoJSON data changes
- **WHEN** an application rebuilds a style overlay with new data for a GeoJSON source
- **THEN** the `attribution` listeners are not notified

### Requirement: Attribution on web
On web, `MapigradeController.attribution` SHALL meet the requirements "Attribution of the loaded style", "Attribution entries parsed from HTML" and "Attribution changes" as on the other platforms, for a `MapigradeMap`.

#### Scenario: Attribution of the style on web
- **WHEN** in Chrome a `MapigradeMap` loads a style whose sources have attribution
- **THEN** `MapigradeController.attribution` lists the sources' attribution in the order in which the map lists its sources
