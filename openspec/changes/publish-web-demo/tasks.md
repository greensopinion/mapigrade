## 1. Preconditions

- [x] 1.1 Read the usage terms of OpenFreeMap, VersaTiles, Mapterhorn and ESA WorldCover for a public demo, and check their CORS responses for the origin `https://greensopinion.github.io` (D466); record the result in this change, and ask the user how to handle a host that doesn't allow it
  - 2026-12-10, terms read (the CORS check is open: it sends the Pages origin to the hosts and waits for the user's approval):
    - OpenFreeMap (https://openfreemap.org/, /tos/): the public instance is free with no limit on map views, commercial use allowed, attribution required, which MapLibre adds. The terms require the integrator to be 18 or older and give no uptime guarantee.
    - VersaTiles (https://versatiles.org/terms/): free, also commercially; credit OpenStreetMap contributors and the tilesets' credits, respect `429` and `Retry-After`, no CDN or proxy in front, no bulk prefetching. A donation is asked for, not required. Best effort, and tilesets can change without notice.
    - Mapterhorn (https://mapterhorn.com/faq): the tile endpoint may be used commercially and non-commercially under the source licenses, with no rate limit at present; attribute the sources, for example with a link to https://mapterhorn.com/attribution.
    - ESA WorldCover (https://esa-worldcover.org/en/data-access): CC BY 4.0, with the attribution text "© ESA WorldCover project <year> / Contains modified Copernicus Sentinel data (<year>) processed by ESA WorldCover consortium". The VITO terms of the Terrascope services weren't read.
    - No host's terms exclude a low-traffic public demo.
  - 2026-12-10, CORS (the user approved the check): with `Origin: https://greensopinion.github.io`, every request the demo's styles make answered with `Access-Control-Allow-Origin: *`: OpenFreeMap's Liberty, Bright and Positron styles, sprites, glyphs, Natural Earth raster and planet vector tiles; VersaTiles' Colorful style, sprite, glyphs, OpenStreetMap vector tiles and ESA WorldCover land-cover tiles; Mapterhorn's TileJSON and terrain tiles; and the MapLibre demo tiles' style, glyphs, TileJSON and tiles. Every host allows the demo's origin.
- [x] 1.2 Ask the user to enable GitHub Pages with the source "GitHub Actions"; verify in the repository settings
  - 2026-12-10: the user set the source to GitHub Actions (`gh api repos/greensopinion/mapigrade/pages` reports `build_type: workflow`). The environment `github-pages` accepts deployments only from the branches and tags its rules name; it has the branch rule `main` and the tag rule `v*`, so that main and release tags can deploy.

## 2. Workflow

- [x] 2.1 Add the deploy workflow: on `v*` tags and manual dispatch, check the pin, fetch the browser modules, build the demo with `--base-href /mapigrade/demo/`, and deploy with `actions/deploy-pages` (D464); verify with `actionlint` and a manual run from a branch that deploys nothing
  - 2026-12-10: written in `.github/workflows/deploy-demo.yml`; it parses as YAML. actionlint isn't installed here, and the manual run from a branch needs a push, which is public. Not run yet.
  - 2026-12-10: run by hand from main (run 48650339602): both jobs passed and the demo was deployed. A run from a branch that deploys nothing wasn't made; the deploy job's condition limits it to main and `v*` tags. `actionlint` isn't installed here.
- [x] 2.2 After the user approves the first public deployment, run the workflow by hand from `main`; verify the scenario "Markers aligned in the public demo" and that the gallery opens in Chrome, Safari and Firefox
  - 2026-12-10, the user approved; run 48650339602 from main deployed https://greensopinion.github.io/mapigrade/demo/. The page, its scripts and the browser modules load, with `application/wasm` for the modules. The user checked the gallery and every showcase in Chrome, Safari and Firefox: in Pitch and markers the pins stay on their places while the map pans, turns and tilts. Globe failed (see add-web-layer-and-demo 2.2).
- [ ] 2.3 Verify the scenario "Release without browser modules" with a run at a tag whose pin is a release pin, in a fork or with the deploy step disabled

## 3. Docs

- [x] 3.1 Link the web demo from the READMEs of `mapigrade`, `flutter_mapigrade` and the demo, with the supported browsers; verify the links on the deployed page
  - 2026-12-10: linked under "More" in the READMEs of `mapigrade` and `flutter_mapigrade`, in the demo's README, and in the repository's README, each with desktop Chrome, Safari and Firefox. The link opens the deployed demo (HTTP 200), which the user checked in the three browsers.
- [x] 3.2 Add a step to `docs/releasing.md` that opens the deployed demo in Chrome after a release; verify by reading the runbook
  - 2026-12-10: added under "Publish" in `docs/releasing.md`, after the tag; read in the runbook's order.
