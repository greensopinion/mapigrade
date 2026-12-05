## Context

See proposal.md, "Why". `packages/mapigrade/maplibre_ffi.lock` has a hosted pin of FFI commit `f466a5b` with mln-rs `443145e`. FFI release v0.202612.2 is commit `94468d5`, 14 commits later, with mln-rs `91a4796`, 131 commits later.

The release-pin code exists but hasn't run since FFI release 0.202610.x: `scripts/pin_ffi.sh release`, the release mode of `packages/mapigrade/android/build.gradle.kts`, and the `release` case of `test/ffi_pins_test.dart`. Since then the FFI renamed its Android runtime AAR, and its presets lost their backend suffixes.

On 2026-12-03 we started the change `update-ffi-0-202612-1` and discarded it, because an iPhone refused to install an app with that release's xcframework. The framework's signing identifier didn't match its bundle identifier. Our hosted builds re-sign the framework (`scripts/build_hosted_ffi.sh`), so they installed.

We compared the public headers of `f466a5b` and v0.202612.2 against the plugin's sources. Every `mln_*` and `MLN_*` identifier that the plugin uses exists in both. The release removed custom sources, custom layers and `mln_map_options.fast_pfor_enabled`; the plugin uses none of them. `mln_runtime_options` gained `registry` and `user_agent`, and `mln_gesture_result` gained `pointer_gesture_active`. The plugin zero-initializes the options and sets `size`, and Dart reads the plugin's own structs, not the FFI's. The header comparison covered identifiers, not `switch` statements over the FFI's enumerations: the build found one, over `mln_gesture_input_type`, which needed a case for the new `MLN_GESTURE_INPUT_DRAG_DECISION`.

## Goals / Non-Goals

**Goals:**

- A release pin of v0.202612.2 with which the packages build and their tests pass on macOS, iOS and Android.
- An app with the pin installs on an iPhone.
- The hosted pin stays usable by a later change.

**Non-Goals:**

- Using the release's new API.
- Releasing 0.2.0.
- Proving that `scripts/build_hosted_ffi.sh` builds a commit after `f466a5b`.

## Decisions

### D347: Pin release v0.202612.2

Run `scripts/pin_ffi.sh release v0.202612.2` and commit the lock, `Package.swift` and `notices/` together. The release contains everything that the hosted build has and that we rely on: the mln-rs merges `773ab68` (mln-rs#1151) and `5b60969` (mln-rs#1222) are ancestors of `91a4796`.

Alternative: a hosted build of `94468d5`. It gives the same code and keeps the hosted pin, which blocks 0.2.0 and costs a 40-minute build and an upload.

### D348: The Android runtime AAR is `maplibre-native-ffi-runtime-android`

Maven Central has `org.maplibre.nativeffi:maplibre-native-ffi-runtime-android:0.202612.2` and no `maplibre-native-ffi-runtime-opengl-android:0.202612.2`. Change the dependency in `build.gradle.kts`. Read the AAR's Prefab module name and its ABIs from the AAR itself before changing the CMake `find_package` call; don't assume that the module is still `maplibre-native-c`.

Keep `releaseAbis` at `arm64-v8a`, `armeabi-v7a` and `x86_64`. The release has an `android-x86` preset, but Flutter removed `x86` before 3.47.0, the packages' minimum, and the spec states three ABIs.

`pin_ffi.sh` writes `MAPLIBRE_FFI_PINNED_PRESETS` from the release's `SHA256SUMS`, which includes `android-x86`. That list selects the tarballs whose notices the package copies, so the notices cover an ABI that the build doesn't package. Accept it: the hosted pin has the same list, and a notice for a library that isn't packaged does no harm.

### D349: The hosted pin doesn't change and isn't exercised

The user chose to keep the hosted pin for later improvements without verifying it in this change. Concretely:

- Don't change `scripts/pin_ffi.sh`'s hosted case, `scripts/build_hosted_ffi.sh`, `scripts/check_ffi_artifacts.sh`, the hosted mode of `build.gradle.kts`, the hosted cases of `test/ffi_pins_test.dart`, or the skills `maplibre-ffi-pin` and `maplibre-ffi-fork`.
- If the release pin needs a change to code that both pins share, such as the Android build's choice of mode, keep the hosted branch's behavior and run the existing hosted unit tests.
- Keep the prereleases `maplibre-native-ffi-*` of `greensopinion/mapigrade`: published betas download their assets.

What stays unknown: FFI #1868 changed how upstream signs the framework and its `Info.plist`, and `build_hosted_ffi.sh` re-signs the framework. Nobody has run the script at a commit after `f466a5b`. The next change that needs a hosted pin finds out whether the script works and whether its re-signing is still needed. `docs-local/open-gaps.md` records this.

Alternative that the user declined: run `build_hosted_ffi.sh` at `94468d5` without an upload, and pin it from a local server with `PIN_FFI_ASSETS_URL`.

A hosted pin after 0.2.0 needs a prerelease version again. That is the existing rule (D269 of the hosted-ffi-builds change), not a new limit.

### D350: Take the release's behavior; adopt no new API

Where a test fails because the release behaves differently, first decide from the FFI and mln-rs source whether the new behavior is intended. If it is, change the test, and add a spec delta if a requirement states the earlier behavior. If it is a defect, stop and report it; don't work around it without the user's decision.

The changes to check, from the release notes and the header diff:

| Release change | Where the plugin depends on it |
|---|---|
| A two-finger press starts a pinch, rotation or tilt after the touch slop; a second finger on a running drag keeps panning | `MapGestureAdapter` and the gesture integration tests |
| `handled` is false for pointer moves the gesture recognizer doesn't use | `abi_conversion.h` copies it into the plugin's gesture result |
| Pens use the touch slop | pointer kind 2 in `MapTextureController` |
| `asset://` opens only files inside the asset directory | the runtime's `asset_path` from `PlatformAssetPath()`; asset keys of packages, `pmtiles://asset://` |
| Hillshade, labels past the last zoom, features of edge tiles | alignment tests and the hillshade benchmark's notes |
| Header transforms may set `User-Agent` | none: `HttpHeaderRule` still rejects it |

The plugin doesn't call `mln_render_session_set_frame_pacing`, so the Android pacing change doesn't apply.

Leave `user_agent`, `pointer_gesture_active`, `MLN_GESTURE_DRAG_DEFER` and registries for their own changes. Each needs public API decisions that this change doesn't make.

### D351: No spec delta

See proposal.md, "Modified Capabilities". The change sets `skip_specs: true` in `.openspec.yaml`.

## Risks / Trade-offs

- [The xcframework still fails to install on an iPhone] → Install a release-mode build from a clean clone on the iPhone 13 before anything else depends on the pin. If it fails, stop, keep the hosted pin, and report to the user.
- [The release mode of the Android build has other defects after two months unused] → Build the test harness's APK without `mapigrade.ffiDir`, check the APK's libraries for the three ABIs, and run the integration tests on an emulator and on the Pixel.
- [A rendering or gesture change in 131 mln-rs commits breaks an app's behavior that no test covers] → Run every integration test on macOS, the iPhone 13 and Android, and use the demo's showcases by hand on one device.
- [`pin_ffi.sh release` fails on the release's asset names] → The script restores the files it changed. Fix the release case only; the hosted case stays as it is (D349).
- [The hosted scripts stop working unnoticed] → Accepted by the user (D349).

## Migration Plan

Rollback: `scripts/pin_ffi.sh hosted maplibre-native-ffi-f466a5b` restores the earlier pin without a build. One line of the plugin's sources then doesn't compile: `GestureInputOf` in `abi_conversion.h` names `MLN_GESTURE_INPUT_DRAG_DECISION`, which the release added and the compiler requires in the `switch`. Remove that case and its test with the rollback. The plugin uses no other identifier that `f466a5b` lacks (D350).
