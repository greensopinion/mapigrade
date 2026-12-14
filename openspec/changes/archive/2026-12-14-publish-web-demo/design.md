## Context

The demo uses styles and tiles from OpenFreeMap, VersaTiles and Mapterhorn, which need no API key, and terrain and land-cover data from Mapterhorn and ESA WorldCover. GitHub Pages serves static files over HTTPS with `application/wasm` for `.wasm`, and lets a site set no response headers, so a Pages site can't be cross-origin isolated. A release with a release pin has no browser modules (`add-web-map` D452).

## Goals / Non-Goals

**Goals:**
- A link that opens the demo in desktop Chrome, Safari and Firefox.
- The deployed demo matches a release of the packages.

**Non-Goals:**
- Mobile browsers as a target; the page loads there, with the frame rates that `add-web-map` reports.
- A custom domain, analytics, or a server of our own.

## Decisions

### D464: deploy from release tags to GitHub Pages

A workflow runs on a push of a tag `v*` and on manual dispatch. It checks out the tag, fetches the browser modules of the pin, builds the demo with `flutter build web --release --base-href /mapigrade/demo/`, and deploys a site whose `demo/` directory is `build/web` with `actions/deploy-pages`, so that the demo is at `https://greensopinion.github.io/mapigrade/demo/` and the site's root stays free for other pages. When the tag's pin is a release pin, the workflow fails with a message that the release has no browser modules, and the deployed demo stays as it was. A manual dispatch from `main` deploys a build between releases.

Alternative: deploy each push to `main`. Rejected: the demo would show unreleased behavior next to the published package's README.

### D465: no cross-origin isolation

The page has no COOP or COEP headers, which Pages can't set anyway, so Flutter's skwasm renderer doesn't run on a Web Worker, and children stay aligned with the map (`add-web-map` D454). The `--wasm` build isn't used: without isolation Flutter falls back to CanvasKit, so the JavaScript build is enough and is smaller.

### D466: check the tile hosts' terms before the first deployment

Before the first deployment, we read the usage terms of OpenFreeMap, VersaTiles, Mapterhorn and ESA WorldCover for a public demo, and check that each answers the demo's requests from `https://greensopinion.github.io` with the CORS headers the browser needs. A host whose terms exclude the use is replaced in the web build, or its showcase is left out on web.

## Risks / Trade-offs

- [A popular demo sends more traffic to the tile hosts than they accept] → D466; the README of the demo names the hosts, and the browser's HTTP cache serves repeated visits.
- [A deployment publishes a broken demo] → The workflow runs only on release tags and manual dispatch, and the release runbook gets a step that opens the deployed demo in Chrome after the release.

## Migration Plan

The user enables GitHub Pages with the source "GitHub Actions" in the repository settings before the first run. The environment `github-pages`, which GitHub creates then, accepts deployments only from the default branch until the user adds a tag rule `v*` to its deployment branches and tags. Rollback: run the workflow by hand at the previous tag.
