## Context

See proposal.md, "Why". The current pin is FFI commit `6d1a5ed`, which is `379b0bb` with mln-rs `5674e95`. The release v0.202612.3 is FFI commit `5a5e38e3513ce25c1a4c83c891c8bad0f00eb3c4` with mln-rs `ed7821d6aedd9a5d7c55effb317f0b1966f77991`, and contains both. mapigrade 1.0.2, which has the same pin as 1.0.1, is the starting point of the port. Everything in this design comes from reading headers, source and package contents; nothing was built or run against the release.

**The API.** The release removed the render session as an object of its own: a map has at most one attached target, and the attach, detach, resize and frame functions take the map. 56 of the 295 FFI identifiers in our native code and tests don't exist in the release's headers. Types also changed behind names that stayed, such as `mln_map_options`, so a successful compile doesn't show that the port is complete.

**The npm packages.** We examined the three packages at 0.202612.3 on 2026-12-12:

| Check | Result |
|---|---|
| SHA-512 hash equals the registry's | passed for all three |
| Provenance signature names `maplibre/maplibre-native-ffi`, the tag `v0.202612.3`, the commit `5a5e38e`, and the workflow `release.yml` on a GitHub-hosted runner | passed for all three; the same check with a wrong file failed, as it should |
| Install scripts | none |
| Dependencies | none; `@maplibre/native-ffi` has four optional peer dependencies, all of them the FFI's own runtime packages |
| Our review of the JavaScript | the three `snippets/` files that the FFI wrote are identical to the tag's source; the binding's bundle has no `eval` and no fixed network address |
| Rust crates of the web build | all 360 checksums in the lock file equal those of crates.io; 35 crate versions are younger than 21 days, and 32 of those are also in the build that 1.0.1 ships |

We didn't rebuild the wasm modules from source, audit the tools of the upstream build, or read the new crates line by line.

## Goals / Non-Goals

**Goals:**

- A release pin of v0.202612.3 with which the packages build and their tests pass on macOS, iOS, Android and web.
- Browser modules with a release pin, with checks that don't depend on an npm client.
- The camera behavior that the user accepted: free bearing, the same maximum pitch at every zoom, elastic limits, and resistance near north that follows the snap to north.

**Non-Goals:**

- Public API for the release's new options.
- Publishing 1.1.0. It is a separate change after this one.
- Restructuring `map_texture.cpp`. Change only what the new API requires.
- A hosted build of a commit of the new API.
- The slow first map load on Android in a network whose IPv6 doesn't work (entry 14 of `docs-local/open-gaps.md`). On 2026-12-14 maplibre/mln-rs#1875 was open, so the release doesn't have the fix.
- The findings of entry 15 of `docs-local/open-gaps.md`, other than the failed attach, which the new API makes us handle (D487).

## Decisions

### D478: Pin release v0.202612.3, for version 1.1.0

Run `scripts/pin_ffi.sh release v0.202612.3` and commit the files that it writes together. The next release of the packages is 1.1.0, because D471 of the release-1-0-0 change gives a breaking change a minor version. Keep the exception that allows 1.0.x with `maplibre-native-ffi-6d1a5ed-2`: a 1.0.x patch release may still need it. Add no exception.

Work on a new branch from `main`.

Alternative: a new hosted build of `5a5e38e`. It has the same code, but a stable version can't be published with it.

### D479: Browser modules of a release come from npm, without an npm client

`scripts/fetch_web_ffi.sh` downloads the three package archives from `registry.npmjs.org` with `curl` and compares each with its SHA-512 hash in `maplibre_ffi.lock`. It doesn't run `npm`, so no install script can run and no dependency can be added. The lock gets one new value, `MAPLIBRE_FFI_NPM_INTEGRITY`, a list of `<package>:<sha512>` entries, which is empty for a hosted pin. The package version is always `MAPLIBRE_FFI_VERSION`.

Alternatives:

- Build the browser modules ourselves at the release's commit and host them. This avoids npm, but takes a build for each FFI release and gives a release pin an artifact that upstream didn't publish.
- Use `npm pack`. The user's npm configuration enforces the 21-day age, which would be useful, but CI doesn't have that configuration, and an npm client isn't needed to download a file.

### D480: Check the packages when the pin is switched

`scripts/pin_ffi.sh release` checks the following before it changes a file, and fails with the package's name when a check fails:

1. The npm registry has all three packages at the release's version.
2. Each archive has the registry's SHA-512 hash.
3. `gh attestation verify` accepts the archive's provenance for the repository `maplibre/maplibre-native-ffi`, the release's tag and the commit that the release's `artifact.json` states.
4. `package.json` has no `preinstall`, `install`, `postinstall` or `prepare` script, no `dependencies` and no `optionalDependencies`, and its peer dependencies are only the FFI's runtime packages.
5. The registry published the package at least 21 days ago.

A download with `curl` doesn't use the `min-release-age` setting of the user's npm configuration, so the script has to check the age itself. The option `--accept-npm-age <version>` skips check 5 only, and only when `<version>` equals the version being pinned. Use it for 0.202612.3, as the user decided, and record the exception in `docs/ffi-builds.md`. For a later version, wait or ask the user.

`fetch_web_ffi.sh` repeats only the comparison with the hash in the lock. The hash identifies the exact bytes that passed the other checks, and CI then needs no `gh` token for it.

### D481: Both pins give the same files in `assets/web/`

With a release pin, `fetch_web_ffi.sh` writes the layout that it writes for a hosted build: `webgpu/` and `webgl/`, each with the runtime's modules, `snippets/` and the binding, and `licenses/`. From `@maplibre/native-ffi` it takes only `dist/browser.mjs` and the modules that it imports by a relative path, directly or indirectly. It fails when an import isn't relative. The name of the imported file, `wakes-CPQMs2Ps.mjs` in this version, changes with each version, so the script reads it from the imports.

The script writes the binding's files with the extension `.js`, with `browser.mjs` as `binding.js`, and changes the relative imports to match. Browsers refuse a module whose media type isn't JavaScript, and nginx's default `mime.types` has an entry for `.js` but none for `.mjs` (checked on 2026-12-12 in 1.24, 1.26, 1.28 and `master`). With the `.mjs` names, an app on such a server would have no map, although it has one with 1.0.1, whose binding is one file, `binding.js`. The script checks the package's hash before it renames the files. Dart then loads `binding.js` for either pin.

Alternative: keep the `.mjs` names. The files stay byte-identical to the package's and the script needs no rename, but each app developer who uses nginx's default configuration has to add a media type to it, and `scripts/build_hosted_ffi.sh` has to write `browser.mjs` so that both pins have the same entry file.

### D482: The bearing is free

Send `MLN_BEARING_LIMIT_KIND_FREE` for every map, when it is created. The release's default locks the bearing to 0 below zoom 5.5, for camera commands too. With it, `MapigradeLayer` would draw an unrotated map under rotated `flutter_map` overlays, and `jumpTo` with a bearing would have no effect at low zoom.

### D483: The maximum pitch is the same at every zoom

Send `CameraLimits.maxPitch` as `MLN_PITCH_LIMIT_KIND_FIXED`. The release's default allows a pitch of 0 at zoom 3 and below and 60 at zoom 16 and above, so a camera that 1.0.1 displays would be drawn at another pitch.

### D484: Take the elastic limits

Don't set `MLN_MAP_OPTION_ELASTICITY`. With the defaults, a gesture can take the camera up to 0.75 zoom levels, 12 degrees of pitch and 120 logical pixels past a limit, with increasing resistance, and the camera returns with a spring of 320 ms. Camera commands stop at the limits. Our practice is to take a changed FFI default unless it breaks a requirement that we want to keep.

Effects that the documentation must state:

- A reported camera can be outside `CameraLimits`, and its pitch can be negative when `minPitch` is 0.
- The rest stream emits after the camera has returned.
- Equal minimum and maximum limits don't hold the camera still during a gesture. An app that wants a fixed pitch or zoom turns that gesture off in `MapigradeGestures`.

`MapigradeCamera` accepts any pitch, so a reported camera stays a valid value. The spring returns the camera after the pointers are up, so check that the gesture state in `MapTexture` and in the web controller ends only when the spring ends.

Alternative: send a zeroed elasticity, which keeps the hard limits. The user chose the default.

### D485: Resistance near north follows the snap to north

The release adds resistance to a twist within 12 degrees of north. Set `MLN_GESTURE_AXIS_OPTION_DETENTS` on the bearing axis to the value of `snapToNorth`, in `GestureOptionsOf()` and in `_gestureOptionsOf()` of the web controller. An app that turned the snap off wants north to have no effect, and one option for both needs no new API.

### D486: A lost GPU device is replaced

The release fails a map with `MLN_STATUS_TARGET_LOST` when Metal rejects its work, as iOS does for an app in the background, and the `mln_gpu_device` then renders nothing again. `RecoverLostTarget()` attaches again on the same `gpu_device_`, so every later attach would fail. Dispose the `mln_gpu_device` and wrap the platform's device again before the new attach, on Metal and on Android. Detach or abandon the failed target first, because a failed map refuses an attach.

On macOS and iOS, also replace the display buffers, and keep the displayed one as a resize does. The new session renders into any slot of its ring, and the map thread refuses a frame in a slot that Flutter still displays, so without new buffers no frame after the recovery was published.

The FFI wraps the same `MTLDevice`. The header states that the FFI device is unusable, not that the `MTLDevice` is, and Metal doesn't invalidate a device when it rejects work. Verify this with the test on the iPhone.

Maps sleep in the background, so this happens only for work that was submitted before the map slept. On web, a new attach to the same canvas is enough, as the header states.

### D487: Port the calls in place

Keep the threads, the command queue, the 5-second limits (D474 to D477) and the division into targets. Change the calls as follows:

| Now | In the release |
|---|---|
| `mln_map_options` in `mln_runtime_create_map` | `mln_map_create_options` |
| `mln_bound_options`, `mln_map_set_bounds` | `mln_map_options`, `mln_map_set_options` |
| `mln_map_fit_camera_to_lat_lng_bounds` | `mln_map_fit_camera` |
| `mln_render_session_resize` | `mln_map_resize` (D526) |
| `mln_render_session_set_target` | `mln_map_set_target` (D526) |
| `mln_render_session` and its other functions | the attach, detach, abandon and frame functions of the map |
| `mln_map_projection` | `mln_view_converter` |
| `mln_frame_projection` | `mln_frame_transform` |
| style from a URL and from JSON | `mln_map_set_style` |
| source list with `mln_style_source_info` | a JSON object of sources by id, whose `attribution` members we read |
| `mln_runtime_set_http_header_transform` | `mln_runtime_set_resource_transform` (D488) |
| the release function of each handle type | `mln_handle_dispose` |
| `mln_map_set_geo_json_source_data` with the JSON text | the same function with an `mln_json_document` of kind text |
| `mln_map_projection_lat_lng_for_pixel`, whose longitude is within ±180° | `mln_view_converter_lat_lngs_for_pixels` with `wrapped` true |
| `mln_map_projection_is_location_occluded`, `mln_map_projection_get_terrain_elevation` | `mln_view_converter_get_location_info`, whose `fields` lacks the elevation where the frame drew no terrain |
| `mln_acquired_frame_get_metal_texture` | `mln_acquired_frame_get_texture` with the kind `METAL` |
| `mln_metal_borrowed_texture` for each texture of the ring | an array of texture pointers, with one physical size for the ring |
| `mln_gesture_recognizer_tick` | `mln_gesture_recognizer_handle` with an input of type `MLN_GESTURE_INPUT_TICK` |
| `mln_runtime_set_http_header_transform` refuses a rule with an invalid or managed header | no check when the transform is set; an answer with such a header is refused, and its request fails |

`mln_map_resize` returns `MLN_STATUS_UNSUPPORTED` while one of our display buffer rings is attached, and replacing the target sets the map's size. `ReattachAtNewScale()` therefore resizes only while the map is detached.

After a failed attach, the map stays in `MLN_RENDER_STATE_FAILED` and refuses another attach until its target is detached or abandoned. `AttachSession()` does neither today. Detach after an attach whose completion reports a failure, and abandon when the detach fails, so that the next `EnsureSession()` can attach again.

The target now belongs to the map, which has further consequences:

- `MapTexture` has no session handle. A flag `attached_` states whether the map has a target that we attached. "Session" stays our name for the time while a target is attached.
- The map's queue of frame results outlives a detach. Drain and discard the results after each detach and abandon, so that a result of the previous session doesn't change the state of the next one.
- The render snapshot's `failure_status` is available only until the detach. `DetachSession()` reads it first and disposes the GPU device when the status is `MLN_STATUS_TARGET_LOST` (D486). This also covers a failed attach and a device lost before a sleep.
- An abandoned target that the caller's thread drives is torn down by the next `mln_map_service_driver_work()` on that thread, so `AbandonSession()` keeps its service call after the abandon.

`CustomHeaders` in Dart already refuses invalid and managed headers in every build, so the core adds no check of its own, and the native test that expects the map's creation to fail for such a rule changes (D490).

`frame_ground.h` compares the projection names that a frame states as text now; an empty name means Mercator.

Parse the JSON of the source list with a small reader in the core that has its own unit tests, unless the headers offer a JSON reader. Add no JSON library.

### D488: `mapigrade` matches header rules

The release replaces header rules with one callback for each request, which answers with the headers to add. Move the matching into `mapigrade`:

- In the core, a function `MatchesUrlPattern(pattern, url)` without dependencies on the FFI, with the semantics of the `map-layer` requirement "HTTP headers": `*`, `**`, `?` and `\`, compared byte by byte. The callback finds the first matching rule and answers before it returns. It reads only the rules, which don't change after the map is created, so it takes no lock.
- On web, the same function in Dart, in a file without web imports so that the unit tests run it on the VM.

One table of patterns, URLs and expected results tests both functions. It includes the cases that the current native tests and `http_test.dart` check.

The callback's user data owns a copy of the rules, and `release_user_data` deletes it, because a request can still wait when the map is disposed.

Alternative: compile the patterns to regular expressions. `std::regex` can overflow the stack on long URLs, and escaping is another source of errors.

### D489: Measure the tile level of detail before accepting it

The release's `lod_zoom_tolerance` of 2.5 keeps more tiles at the map's zoom in pitched views. Upstream measured 16% more draw calls over terrain and 72% more for pitched buildings on a globe. Run our benchmarks with the old and the new pin on the Pixel, the iPhone 13 and in the browsers. Keep the default when the requirement "Frame rate" still passes and no median frame rate decreases by more than 10%. Otherwise stop, and report the numbers with the choice of a lower tolerance to the user.

We measured the Pixel 4a (5G) on 2026-12-14, in map frames per second at pitch 60 with 100 markers, as the median of 3 runs:

| `lod_zoom_tolerance` | No terrain | Terrain |
|---|---|---|
| 1.0.2 | 24.5 | 55.9 |
| 2.5, the default | 22.5 | 18.3 |
| 2 | 25.8 | 20.2 |
| 1 | 45.6 | 33.5 |
| 0 | 58.4 | 54.2 |

The pan, pitch 0 and the globe didn't change by more than 2%. Over terrain, 1.0.2 drew no buildings in the far two thirds of the view; the default draws them up to the horizon (mln-rs #1757). At 1, the buildings are missing only in about the top 15% of the view, with and without terrain.

On 2026-12-14 the user decided to set the tolerance to 1 on all platforms. It is the only measured value that renders more than 30 frames per second in both views and still draws most of the buildings. The cost is that maps without terrain lose the buildings near the horizon, which 1.0.2 drew. The rest of the measurements use this value.

### D490: Take the other changes as they are

Where a test fails because the release behaves differently, first decide from the FFI and mln-rs source whether the new behavior is intended. If it is, change the test, and add a spec delta when a requirement states the earlier behavior. If it is a defect, stop and report it.

A Rust panic ends the process in the release's builds. Before, it could surface as an error. We can't catch it, so the crash log is the only report.

### D526: On Android, a new size resizes the map while its window is unchanged

Keep the behavior of D517 of the fix-adreno-terrain-resize-crash change, which 1.0.2 released: `SetTarget()` of `map_texture_android.cpp` calls `mln_map_resize` while the map presents through the current window, and `mln_map_set_target` only for a new window. Keep `WindowSwap` and its record of the surface that the map presents through.

In the release's mln-rs, the OpenGL backend still can't take a new surface in place, so `mln_map_set_target` still makes a new EGL context and renderer. One such call per Flutter frame of a size animation crashed the Adreno driver of the Galaxy Z Flip8. `mln_map_resize` keeps both, and works while a window is attached. On macOS and iOS, a new size still needs `mln_map_set_target` with the textures of the new size.

The device test `terrain_resize` passed on the Flip8 without the fix too, so it doesn't show that the crash is absent. `playback_offline` on the branch `experiment-adreno-swap-crash` crashed there without the fix. Port it to the new API and run it once on the Flip8 before 1.1.0, if the user approves the run.

Alternative: `mln_map_set_target` for each new size, as on macOS and iOS. It is one call for all platforms, but makes a new EGL context per size, which is the sequence that crashed.

## Risks / Trade-offs

- [The port compiles but behaves differently, because names stayed and types changed] → Read the contract in the header of each function that we call, not only of those that fail to compile. The native tests, the integration tests on each platform and the device tests check the behavior.
- [An npm account or the upstream workflow is compromised] → The hash in the lock fixes the bytes, and the provenance check ties them to the tag and workflow. Neither detects malicious code in the upstream source or in a crate. The 21-day wait reduces that risk for later versions. For 0.202612.3 the user accepted it.
- [The native libraries contain `serde_json` 1.0.154, which has three advisories] → The libraries in 1.0.1 contain the same version, so the change doesn't add the risk. The wasm modules contain the fixed 1.0.157. An update has to come from upstream. Ask the user before reporting it there.
- [The packages' `rust.md` lists some crates with wrong versions] → The license texts are what our license page shows. Copy the files as they are, and tell the user.
- [A negative pitch or a camera past the bounds breaks marker or ground conversion] → Add tests that project and unproject at such a camera.
- [An app relies on cameras within `CameraLimits`, for example to index an array by zoom] → Mark the change **BREAKING** and state the migration: limit the reported value in the app.
- [The hosted build script doesn't build the new API] → Not checked in this change. `docs/ffi-builds.md` states it. Published versions keep working, because the existing prereleases stay.
- [The release's renderer crashes the Adreno driver in another way than the one that D526 avoids] → `playback_offline` on the Flip8 checks the sequence that crashed.
- [The map's first attach on the new API fails on one GPU family only] → Run the device tests on the cloud devices before 1.1.0. This costs money, so ask the user first.

## Migration Plan

1. Switch the pin and port the code on one branch. The packages don't build between the two steps, so keep them in one pull request.
2. Merge when the tests pass on each platform. The demo's deployment then uses the browser modules from npm.
3. Release 1.1.0 in its own change.

To roll back before 1.1.0, revert the merge: `scripts/pin_ffi.sh hosted maplibre-native-ffi-6d1a5ed-2` writes the earlier pin, and the hosted build's assets stay in place.
