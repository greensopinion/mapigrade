## ADDED Requirements

### Requirement: Public web demo
A build of the demo for web SHALL be published at `https://greensopinion.github.io/mapigrade/demo/` from the newest release tag whose pin is a hosted build, or from `main` when a maintainer deploys by hand. A workflow SHALL build and deploy it on each push of a release tag, and SHALL fail without changing the published demo when the tag's pin has no browser modules. The page SHALL NOT be cross-origin isolated. The demo SHALL use only tile and style hosts whose terms allow a public demo and that answer its requests from the page's origin. The READMEs of `mapigrade`, `flutter_mapigrade` and the demo SHALL link to it and name the browsers it supports.

#### Scenario: Release deploys the demo
- **WHEN** a maintainer pushes a release tag whose pin is a hosted build
- **THEN** the workflow deploys the demo of that tag, and the page opens the gallery in desktop Chrome, Safari and Firefox

#### Scenario: Release without browser modules
- **WHEN** a maintainer pushes a release tag whose pin is a release pin
- **THEN** the workflow fails with a message that the release has no browser modules, and the published demo doesn't change

#### Scenario: Markers aligned in the public demo
- **WHEN** a user pans the pitch-and-markers showcase of the public demo in Chrome
- **THEN** the markers stay on their coordinates while the map moves
