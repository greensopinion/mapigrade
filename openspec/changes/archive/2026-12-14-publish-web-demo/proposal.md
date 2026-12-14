## Why

After `add-web-layer-and-demo`, a developer can run the demo app on web from a clone of the repository. To try mapigrade, a developer still has to install Flutter and build the demo. A public web build of the demo lets anyone try mapigrade in a browser from a link in the README and on pub.dev.

## What Changes

- A GitHub Actions workflow builds the demo for web and deploys it to GitHub Pages of `greensopinion/mapigrade`, at `https://greensopinion.github.io/mapigrade/demo/`, for each release tag whose pin is a hosted build, and on manual dispatch.
- The page isn't cross-origin isolated, so Flutter draws on the page thread and markers stay aligned with the map.
- The README of each package and the demo's README link to the web demo, and state the browsers it supports.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `demo-app`: a public web build of the demo.

## Impact

- `.github/workflows/`: a deploy workflow.
- `packages/demo`: the base URL of its web build.
- READMEs of `mapigrade`, `flutter_mapigrade` and the demo.
- The repository's GitHub Pages setting, which the user enables.
- Traffic to the tile hosts the demo uses: OpenFreeMap, VersaTiles and Mapterhorn.
- Depends on `add-web-layer-and-demo`.
