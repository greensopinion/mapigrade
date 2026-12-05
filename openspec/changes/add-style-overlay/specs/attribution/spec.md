## MODIFIED Requirements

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
