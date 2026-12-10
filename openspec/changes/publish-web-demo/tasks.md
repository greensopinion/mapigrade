## 1. Preconditions

- [ ] 1.1 Read the usage terms of OpenFreeMap, VersaTiles, Mapterhorn and ESA WorldCover for a public demo, and check their CORS responses for the origin `https://greensopinion.github.io` (D466); record the result in this change, and ask the user how to handle a host that doesn't allow it
  - 2026-12-10, terms read (the CORS check is open: it sends the Pages origin to the hosts and waits for the user's approval):
    - OpenFreeMap (https://openfreemap.org/, /tos/): the public instance is free with no limit on map views, commercial use allowed, attribution required, which MapLibre adds. The terms require the integrator to be 18 or older and give no uptime guarantee.
    - VersaTiles (https://versatiles.org/terms/): free, also commercially; credit OpenStreetMap contributors and the tilesets' credits, respect `429` and `Retry-After`, no CDN or proxy in front, no bulk prefetching. A donation is asked for, not required. Best effort, and tilesets can change without notice.
    - Mapterhorn (https://mapterhorn.com/faq): the tile endpoint may be used commercially and non-commercially under the source licenses, with no rate limit at present; attribute the sources, for example with a link to https://mapterhorn.com/attribution.
    - ESA WorldCover (https://esa-worldcover.org/en/data-access): CC BY 4.0, with the attribution text "© ESA WorldCover project <year> / Contains modified Copernicus Sentinel data (<year>) processed by ESA WorldCover consortium". The VITO terms of the Terrascope services weren't read.
    - No host's terms exclude a low-traffic public demo.
- [ ] 1.2 Ask the user to enable GitHub Pages with the source "GitHub Actions"; verify in the repository settings

## 2. Workflow

- [ ] 2.1 Add the deploy workflow: on `v*` tags and manual dispatch, check the pin, fetch the browser modules, build the demo with `--base-href /mapigrade/demo/`, and deploy with `actions/deploy-pages` (D464); verify with `actionlint` and a manual run from a branch that deploys nothing
  - 2026-12-10: written in `.github/workflows/deploy-demo.yml`; it parses as YAML. actionlint isn't installed here, and the manual run from a branch needs a push, which is public. Not run yet.
- [ ] 2.2 After the user approves the first public deployment, run the workflow by hand from `main`; verify the scenario "Markers aligned in the public demo" and that the gallery opens in Chrome, Safari and Firefox
- [ ] 2.3 Verify the scenario "Release without browser modules" with a run at a tag whose pin is a release pin, in a fork or with the deploy step disabled

## 3. Docs

- [ ] 3.1 Link the web demo from the READMEs of `mapigrade`, `flutter_mapigrade` and the demo, with the supported browsers; verify the links on the deployed page
- [x] 3.2 Add a step to `docs/releasing.md` that opens the deployed demo in Chrome after a release; verify by reading the runbook
  - 2026-12-10: added under "Publish" in `docs/releasing.md`, after the tag; read in the runbook's order.
