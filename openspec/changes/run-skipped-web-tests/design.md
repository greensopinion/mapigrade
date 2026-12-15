# Design

## Context

See `proposal.md` for the motivation. The statements about Flutter are from the source of 3.47.9.

**Why the files pass**

1. `recordMapEvents()` in `integration_test/map_events.dart` registers a `setUp` that calls `setTraceForTesting(true)`. On web, `test_hooks_web.dart` throws `UnsupportedError`.
2. The test framework then doesn't run the body of the test. `IntegrationTestWidgetsFlutterBinding` adds a test to its `results` only when the body runs.
3. The binding's `tearDownAll` reports success when `results` has no failure, also when it is empty.
4. `flutter drive` exits with 0. `scripts/web_integration_tests.sh` decides from the exit status alone.

`polyline_layer_test` runs no test either, because its `setUpAll` reads `Platform`, which throws on web.

`flutter test` isn't affected, because it reports each test itself. `flutter drive` runs on web and on the iPhone, so a setup that fails on the iPhone would also pass.

**What happens in Chrome with the call left out** (2026-12-14, headless Chrome, on the branch of `adopt-ffi-0-202612-3`)

| File | Result | Causes seen |
|---|---|---|
| `globe` | 7 tests pass | |
| `attribution` | fails | HTTP server in the app |
| `feature_query` | 20 tests fail | native test hooks, `Platform`, map pixels |
| `mapigrade_map` | 2 tests fail | map pixels; the test of the opaque page isn't explained |
| `style_overlay` | 20 tests fail | HTTP server in the app; 16 failures not read yet |
| `style_properties` | 11 tests fail | native test hooks, HTTP server in the app |
| `terrain` | 14 tests fail | files, native test hooks |
| `polyline_layer` | no test runs | `Platform` in `setUpAll` |

"Map pixels" means that the test captures the widget tree. On web the map draws into its own canvas element, which that capture doesn't contain.

## Goals / Non-Goals

**Goals:**

- The web check can't pass when a test didn't run.
- Each scenario of the specs that names Chrome has a test that runs in Chrome, where the test harness can check it.

**Non-Goals:**

- Reading the map's pixels on web (see D534).
- The native test hooks on web.
- Integration tests in Safari and Firefox.

## Decisions

### D532: Count the tests that ended

A helper in `integration_test/` initializes the binding and registers a `tearDown` and a `tearDownAll`. The test framework runs a `tearDown` also after a `setUp` that failed. The helper counts the tests that ended, and the binding, a subclass of `IntegrationTestWidgetsFlutterBinding`, counts the test bodies that started. The helper compares the two counts for each file:

- Fewer bodies than ended tests: at least one test didn't run its body.
- No body: the file ran no test.

We don't use the size of `binding.results`, which the first draft of this decision used: `results` is keyed by the test's name, so two tests with the same name, as in `feature_query_test`, have one entry. A test declared with `test()` instead of `testWidgets()` doesn't run its body through the binding, so it counts as a test that didn't run; `map_layer_test` had one, which now uses `testWidgets()`.

In both cases it adds a failure to `binding.results`, with the counts. It registers its `tearDownAll` after the binding's. `tearDownAll` functions run in the reverse order of their registration, so the binding reports the failure.

With `flutter test`, Flutter initializes the binding before the file's `main` runs, so the helper can't install its subclass; it returns that binding without the checks, because `flutter test` reports each test itself. The helper also writes the counts to `binding.reportData`. `test_driver/integration_test.dart` fails when they are missing, so a new file can't omit the helper.

A file whose tests all skip on a platform fails there. `engines_test` tests a second Flutter engine, which a web app doesn't have, so `web_integration_tests.sh` leaves it out when it runs every file.

*Alternative:* parse the output of `flutter drive`. Rejected, because in headless Chrome its output doesn't contain a failed `setUp`.

### D533: Record no map events on web

`recordMapEvents()` registers nothing on web, and `failTimedOut()` leaves the events out there. A timeout in Chrome then reports what it waited for and the errors.

*Alternative:* return an empty trace from `test_hooks_web.dart`. Rejected, because a hook that silently does nothing caused the same kind of false result that this change removes.

### D534: Decide for each test whether it runs in Chrome

In this order:

1. Make the test run on web, when only its setup needs `dart:io`: use `onAndroid`, `onIOS` and `onMacOS` from `web_skips.dart` instead of `Platform`, and an asset instead of a file or a server. A `data:` URL isn't an option: in Chrome, every tile of a raster overlay source with a `data:` URL failed to load, and mapigrade documents only `https://` and `asset://` URLs.
2. When the test captures pixels to prove that something is drawn, query the rendered features instead on web, if that proves the same.
3. Otherwise skip the test with `skipOnWeb` and one of its reasons.

We don't add a way to read the map's pixels. The existing web tests have none, `test/web/` tests the web controller, and a canvas's content is available only in the task that drew it, unless the packages keep the drawing buffer for tests.

### D535: A failure with another cause is a defect until explained

A test that fails for a reason other than those of D534 is analyzed before it is changed. If a package is the cause, stop and report it to the user. A skip needs one of the reasons in `web_skips.dart`.

## Risks / Trade-offs

- **The web job takes longer** → Measure it. If it runs longer than the slowest other job of the workflow, shard it like the macOS job.
- **Tests that are stable on a Mac can fail in headless Chrome on a runner, which renders with SwiftShader** → Repeat the files there before the merge, with the `REPEAT` option of the scripts.
- **The new files find a defect of 1.0.2** → D535.

## Open Questions

- Why the test of the opaque page in `mapigrade_map` reads a black pixel, and whether this is more than a missing capture of the canvas (task 3.1). Answered on 2026-12-14: the pixel is `[0, 0, 0, 0]`, transparent. The `RepaintBoundary` contains only the map, so its capture has no map pixels on web, and the test's `pixelAt` drops the alpha. The test now checks the kept frame only off web, and the sleep and the latest camera everywhere.
