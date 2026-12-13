## MODIFIED Requirements

### Requirement: Device compatibility checks
The device tests SHALL check the following through pixels of the displayed map, in maps created through the public API of `mapigrade`:
- a map displays a background and a fill in the colors of its style;
- a map displays background, fill, line, circle, symbol, fill-extrusion and raster layers;
- a pitched map displays terrain;
- a map that is enlarged displays its content over the whole new size;
- a pitched map that displays terrain displays the terrain at the last size, after its height changed in each Flutter frame of an animation, first to a larger height and then back;
- a map displays its content after an opaque page covered it and was removed, and after the map was disposed and created again.

The device tests SHALL fail when a map reports an error.

#### Scenario: Layer type that a device doesn't draw
- **WHEN** a device draws every layer type except one
- **THEN** the device tests fail on that device, and the failure names that layer type

#### Scenario: Blank map
- **WHEN** a map displays no content on a device
- **THEN** the device tests fail on that device

#### Scenario: Enlarged map that is clipped to its earlier size
- **WHEN** an enlarged map displays content only in the area of its earlier size
- **THEN** the device tests fail

#### Scenario: Enlarged map that shows a stretched frame
- **WHEN** an enlarged map keeps displaying a frame of its earlier size, stretched to the new size
- **THEN** the device tests fail

#### Scenario: Crash
- **WHEN** the application crashes during the device tests
- **THEN** the run reports that the device tests failed on that device

#### Scenario: Crash during a height animation with terrain
- **WHEN** a device's graphics driver crashes while a pitched map that displays terrain changes its height in each Flutter frame
- **THEN** the run reports that the device tests failed on that device
