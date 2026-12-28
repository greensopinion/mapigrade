## MODIFIED Requirements

### Requirement: Flyover
The demo SHALL play a flyover when the flyover screen has loaded its style and its stages, and on request. For each stage in the order of the stage data, the flyover SHALL show the start north up at pitch 0 and MapLibre zoom 13, then follow the route from start to finish at MapLibre zoom 15 and a pitch of 65° like a drone behind a rider, then turn the map back to north up at pitch 0 and zoom 13 at the finish, and then move to the next stage's start by zooming out, panning and zooming in. The pitch SHALL change gradually during the turns between a hold and the route, and SHALL be the same throughout the follow of a route; the flyover SHALL NOT change the pitch to keep the rider visible where terrain hides it. For a stage whose start and finish share one pin, the flyover SHALL not hold at the finish. While it follows a route, the flyover SHALL show a rider marker on the route, SHALL move like a drone that rounds tight bends rather than turning with every corner of the road, SHALL turn the map so that the direction of travel points up the screen, and SHALL keep the rider near a point 0.2 of the viewport's height below its middle, so that the view shows the road and the terrain ahead. The altitude of the camera's center SHALL be the route's elevation there, smoothed so that the camera rises and descends gradually. The map SHALL turn no faster than 25° per second, and its turn rate and the camera's speed SHALL change gradually; where the road turns faster, the camera SHALL slow down. The rider marker SHALL be shown only while the flyover follows a route. The camera SHALL be a function of the time since the flyover started, of the stage data and of the viewport size when it started, so that two runs in the same viewport show the same camera at the same time. The developer SHALL be able to choose a warm-up pass, which plays the whole flyover once before the run that starts from the beginning again, so that the run shows tiles that are already loaded. A touch, click or scroll on the map, or the stop control, SHALL stop the flyover and leave the camera where it is.

#### Scenario: Deterministic camera
- **WHEN** the flyover's camera is computed twice for the same viewport size at the same time since the start
- **THEN** both computations give the same center, center altitude, zoom, bearing, pitch and focus

#### Scenario: Stage order
- **WHEN** the flyover plays to the end
- **THEN** it shows stage 9, then stage 7, then stage 4, and ends north up at pitch 0 at the finish of stage 4 in Dijon

#### Scenario: Following a route
- **WHEN** the flyover follows the route of stage 7
- **THEN** the zoom is 15, the pitch is 65°, a rider marker moves along the route below the middle of the viewport, the rider moves up the screen, Mont Ventoux rises ahead with its hillshade, and the map turns smoothly with the road on the climb, rounding the hairpins without spinning or jerking

#### Scenario: Pitch during the turns
- **WHEN** the flyover turns from the hold at a start to the route
- **THEN** the pitch increases from 0° to 65° without a jump, and at the finish it decreases to 0° in the same way

#### Scenario: Altitude on a climb
- **WHEN** the flyover follows the climb of Mont Ventoux
- **THEN** the altitude of the camera's center increases with the route's elevation, without a jump from one frame to the next

#### Scenario: Rider marker outside the follow
- **WHEN** the flyover holds at a start or moves between stages, or is stopped
- **THEN** no rider marker is shown

#### Scenario: Warm-up pass
- **WHEN** the developer starts the flyover with the warm-up pass chosen
- **THEN** the flyover plays once while the demo states that it is warming up, then starts again from the start of stage 9

#### Scenario: Stop by touch
- **WHEN** the developer touches the map during the flyover
- **THEN** the flyover stops, the camera stays where it was, and the gestures move the map
