## 1. Preconditions

- [ ] 1.1 Read the usage terms of OpenFreeMap, VersaTiles, Mapterhorn and ESA WorldCover for a public demo, and check their CORS responses for the origin `https://greensopinion.github.io` (D466); record the result in this change, and ask the user how to handle a host that doesn't allow it
- [ ] 1.2 Ask the user to enable GitHub Pages with the source "GitHub Actions"; verify in the repository settings

## 2. Workflow

- [ ] 2.1 Add the deploy workflow: on `v*` tags and manual dispatch, check the pin, fetch the browser modules, build the demo with `--base-href /mapigrade/`, and deploy with `actions/deploy-pages` (D464); verify with `actionlint` and a manual run from a branch that deploys nothing
- [ ] 2.2 After the user approves the first public deployment, run the workflow by hand from `main`; verify the scenario "Markers aligned in the public demo" and that the gallery opens in Chrome, Safari and Firefox
- [ ] 2.3 Verify the scenario "Release without browser modules" with a run at a tag whose pin is a release pin, in a fork or with the deploy step disabled

## 3. Docs

- [ ] 3.1 Link the web demo from the READMEs of `mapigrade`, `flutter_mapigrade` and the demo, with the supported browsers; verify the links on the deployed page
- [ ] 3.2 Add a step to `docs/releasing.md` that opens the deployed demo in Chrome after a release; verify by reading the runbook
