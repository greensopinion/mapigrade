## 1. Prerequisites and spikes

- [x] 1.1 Archive `apple-only-beta-release` with its specs synced, after the user decides on its open tasks 4.1, 4.4, 5.1 and 5.2 (0.2.0-beta.1 is published); verify that `openspec validate hosted-ffi-builds --strict` still passes against the synced specs
  - 2026-11-30: 4.4 and 5.1 checked with evidence; 4.1 and 5.2 skipped by the user's decision. Archived as `2026-11-30-apple-only-beta-release`, specs `map-texture` and `package-distribution` synced. Validation then failed, because this change's MODIFIED requirements dropped the scenarios that the archive added. Their counterparts in this change now carry the existing names: "Prerelease without an FFI release on iOS", "Stable version without an FFI release", "Prerelease with a self-hosted framework", "Prerelease that declares Android" (now only for a hosted pin without Android archives, plus the new "Android archives without the Android platform"), "Consumer build of a prerelease without an FFI release" and "Android application of a prerelease without an FFI release". `openspec validate hosted-ffi-builds --strict` passes.
- [x] 1.2 Spike for D276: in a scratch clone of the FFI at `0023712`, set the `third_party/mln-rs` URL in `.gitmodules` to `https://github.com/greensopinion/mln-rs` and the submodule to a commit that only that fork has, then run `tools/deps/sync-submodules --checkout`; verify that the submodule's `HEAD` is that commit, and record the result here. If it isn't, record what the sync needs and update D276 before group 9
  - 2026-11-30, scratch clone of the FFI at `0023712` with the submodule set to `ff5be29` (on `greensopinion/mln-rs`, not on `maplibre/mln-rs` main: compare status `diverged`): with the fork URL in `.gitmodules`, `sync-submodules` exited 0 and checked out `ff5be29` from `https://github.com/greensopinion/mln-rs`. With the upstream URL it also checked out `ff5be29`, because GitHub serves commits of the fork network through the upstream repository. D276 now states the test for "on upstream" (compare status `behind` or `identical`) and why the fork URL is still set.
- [x] 1.3 Spike for D271: run `clang -Xclang -ast-dump=json -fsyntax-only` on `third_party/maplibre-native-ffi/android-arm64/include/maplibre_native_c.h`; verify that the extracted function declarations from the FFI's headers number 211 and equal the `mln_*` exports of the local `android-arm64` and `ios-arm64` builds of `b8074e8`, and record the extraction command here
  - 2026-11-30: `clang -Xclang -ast-dump=json -fsyntax-only -x c -I <include> <include>/maplibre_native_c.h`, then every top-level `FunctionDecl` that isn't `static` and whose location (tracked across entries, because clang states the file only when it changes, and as given on the command line, so compare real paths) is under `<include>/`. It gives 206 functions, not 211. All 206 are exported by `android-arm64` and `ios-arm64`, which export the same 211 symbols. The other 5 exports are `mln_binding_dart_wake_create`, `mln_binding_owner_finalize`, `mln_binding_owner_token_create`, `mln_binding_owner_token_destroy` and `mln_binding_render_session_abandon_at_exit`, which no installed header declares; the check allows extra exports. The umbrella header includes every header of `include/maplibre_native_c/` (`binding.h` and `platform/android.h` through other headers), so parsing it is enough; the check also fails when a header under `include/maplibre_native_c/` isn't reached from the umbrella header.
- [x] 1.4 Spike for D270: download `maplibre-native-c-android-arm64.tar.gz` and `maplibre-native-c-ios-arm64.tar.gz` of upstream release v0.202611.0 into an empty scratch directory, and compare their file trees with the local installs of the same presets; record the differences here, and update D270 if the hosted tarballs need another layout for `copy_ffi_notices.sh`
  - 2026-11-30: v0.202611.0 has no `android-arm64` or `ios-arm64` tarball; its presets carry a backend suffix (`maplibre-native-c-android-arm64-egl.tar.gz`, `…-ios-arm64-metal.tar.gz`), while `b8074e8` and FFI main `0023712` have presets without one. Compared those two with the local installs: the upstream tarball has everything under a top-level directory `maplibre-native-c-<preset>/`, which `copy_ffi_notices.sh` expects; the local install has no such directory. Upstream also contains `libmaplibre-native-c.a`, `libmln_ffi_platform.a`, `share/maplibre-native-c/artifact.json` and `sbom.cdx.json`, `include/mln/plugin/plugin_api.h`, dSYMs on Apple, and on iOS a `Frameworks/MaplibreNativeC.framework` with `PrivacyInfo.xcprivacy`. The local install has the test graphics library and header. D270 now requires the top-level directory and names tarballs after the pinned commit's presets.

## 2. Build script

- [x] 2.1 In `scripts/build_maplibre_ffi.sh`, fetch `MAPLIBRE_FFI_COMMIT` from `MAPLIBRE_FFI_REPO` and fail when the fetch fails (D275); verify that a lock that names a commit of `greensopinion/maplibre-native-ffi` that upstream doesn't have checks out that commit in `third_party/maplibre-native-ffi-src`, and that a nonexistent commit stops the script with an error
- [x] 2.2 Record the mln-rs commit in `BUILD_INFO` as its third field, check it against `git ls-tree` of the FFI commit and against `MAPLIBRE_MLN_RS_COMMIT` when the lock sets it, and make the up-to-date check and `package_xcframework.sh --local` compare the first two fields (D275); verify by building `android-arm64` at `b8074e8`, which gives `BUILD_INFO` ending in `576b7b7…`, and that a wrong `MAPLIBRE_MLN_RS_COMMIT` fails the script and names both commits

## 3. Hosted build script

- [x] 3.1 Write the artifact checks of D271 as a script that takes the install directory of one preset; verify that it passes for the local `android-arm64` and the three Apple presets of `b8074e8`, and that it fails and names the problem for each of these, made in scratch copies:
  - a library with one export removed from the header list's expectation (an added declaration in a copy of the headers);
  - an Android library with an added `DT_NEEDED` of `libc++_shared.so` (`patchelf` or a test library);
  - an Apple slice that links `libicucore`;
  - an unstripped Android library.
- [x] 3.2 Make `scripts/build_hosted_ffi.sh` build and package the presets of D270 with the FFI's own tasks (`tools.ci.plan --package-inputs apple-xcframework` and `android-multi`, `mise run build`, `mise run archive-native`, `mise run package-xcframework`), sign the xcframework's frameworks ad hoc, run the checks of 3.1 on each unpacked tarball, and then write the assets and release notes (D270, D271); verify with the lock at `b8074e8`:
  - the tarballs are named after exactly the presets of the two plan lists, and the xcframework's `Info.plist` lists the slices that `package-xcframework` makes from them;
  - `shasum -a 256 -c SHA256SUMS` passes in the output directory, and `ffi-build.json` names `b8074e8`, mln-rs `576b7b7` and the presets;
  - every tarball has the top-level directory `maplibre-native-c-<preset>/` and no `._` file;
  - a check failure leaves no output directory.
  - 2026-11-30, first version: built the lock's presets with `build_maplibre_ffi.sh` and packaged the installs with `rsync` and `tar`; it passed these checks for `macos-arm64`, `ios-arm64`, `ios-simulator-arm64`, `android-arm64` and `android-x64` (scratch tag `maplibre-native-ffi-b8074e8-scratch`). The user then asked for the same artifacts as an upstream release, so the script moves to the FFI's tasks.
- [x] 3.3 Add `MAPLIBRE_FFI_PINNED_PRESETS` to the lock (D269), and map `android-arm` and `android-x86` to their ABIs in `build.gradle.kts`; verify that `build_maplibre_ffi.sh` still builds only `MAPLIBRE_FFI_PRESETS` and `MAPLIBRE_FFI_ANDROID_PRESETS` by default, and that `fetch_ffi_release.sh` fetches the tarballs of `MAPLIBRE_FFI_PINNED_PRESETS`
  - 2026-11-30, first version: set `MAPLIBRE_FFI_ANDROID_PRESETS="android-arm64 android-x64"`, and `build_maplibre_ffi.sh android-x64` built at `b8074e8` in 165 s for `android-arm64` and about as long for `android-x64`, both passing the checks of 3.1.

## 4. Fetch and notices

- [x] 4.1 Make `scripts/fetch_ffi_release.sh` download from `MAPLIBRE_FFI_ASSETS_URL` and store a hosted build under `third_party/maplibre-native-ffi-release/<tag>/` (D270); verify that it fetches v0.202611.0 as before, and a hosted output directory of 3.2 served by `python3 -m http.server` as a stand-in for the hosted URL
- [x] 4.2 Make `scripts/copy_ffi_notices.sh` read the tarballs of `MAPLIBRE_FFI_PINNED_PRESETS` for either kind of pin and drop the local-build fallback (D270)
- [x] 4.3 Write `scripts/merge_notices.py` and use it in `copy_ffi_notices.sh` for notices whose copies differ within a family (D278); verify:
  - merging the `rust.md` of `android-arm64` and `android-x64` at `b8074e8` gives the sections of both, with each `Used by: ` line the sorted union, so that it lists `wide 0.7.33` and `wide 1.7.1`, and both `safe_arch` versions;
  - merging a copy with itself gives the copy, byte for byte;
  - copies with different text before the first section, or with a section without a `Used by: ` line, fail, name the file and the preset, and leave `notices/` unchanged;
  - with the tarballs of 3.2, `copy_ffi_notices.sh` succeeds, and only `notices/android/rust.md` and `notices/darwin/rust.md` (if the Apple presets differ too) change compared with the notices of the local `android-arm64` and Apple builds

## 5. Lock and pin script

- [x] 5.1 Change the lock to the keys of D269, and update `scripts/update_ffi_pins.sh` and the comments of the lock and `Package.swift`; verify that `update_ffi_pins.sh` writes the same `Package.swift` as before for the current pin
- [x] 5.2 Write `scripts/pin_ffi.sh release <tag>` and `scripts/pin_ffi.sh hosted <tag>` (D273); verify in a scratch clone:
  - `release v0.202611.0` writes a release pin whose values equal the release's `SHA256SUMS` and `gitSha`, and the notices equal the release's;
  - `hosted <tag>` against the local server of 4.1 writes a hosted pin with the Android checksums and `MAPLIBRE_FFI_PINNED_PRESETS` of `ffi-build.json`;
  - `release v0.202611.0` writes the release's Apple `-metal` and Android `-egl` presets into `MAPLIBRE_FFI_PINNED_PRESETS`;
  - a missing `ffi-build.json` or an altered asset fails, names the asset, and leaves `git status` clean.

## 6. Gradle hosted mode

- [x] 6.1 Add the hosted mode of D272 to `packages/mapigrade/android/build.gradle.kts`; verify with a lock whose hosted pin points at the local server of 4.1:
  - the test harness, with `mapigrade.ffiDir` removed for the command, builds a release APK whose `lib/` has `libmaplibre-native-c.so` and `libmapigrade.so` for `armeabi-v7a`, `arm64-v8a`, `x86` and `x86_64`;
  - the build output names the hosted tag;
  - a second build with the server stopped succeeds from the cache;
  - a wrong checksum fails the build and names the URL and both checksums.
  - 2026-11-30, with `maplibre-native-ffi-b8074e8-full` served from `http://127.0.0.1:8765` and Gradle's `mapigrade-ffi` cache deleted: `flutter build apk --release -P mapigrade.ffiDir=/nonexistent` downloaded the four Android archives, logged `MapLibre Native FFI hosted build maplibre-native-ffi-b8074e8-full, ABIs armeabi-v7a, arm64-v8a, x86, x86_64`, and the APK has both libraries for `arm64-v8a`, `armeabi-v7a` and `x86_64`. It has no `x86`, because Flutter builds no release app for `x86` and the app's ABI filter leaves that library out, as with a release pin. A second build with the server stopped succeeded from the cache. A wrong checksum for `android-x64` failed with the URL and both checksums, and left no cache directory for it.
- [x] 6.2 Verify that `mapigrade.ffiDir` still takes precedence over a hosted pin (the build output states the local build), and that a release pin still resolves the Maven AAR (with `pin_ffi.sh release v0.202611.0` in a scratch clone, Gradle's dependency report lists `maplibre-native-ffi-runtime-opengl-android:0.202611.0`; the build itself isn't expected to compile against that older API)
  - 2026-11-30: with the test harness's `mapigrade.ffiDir` set, Gradle logged the local build under both a hosted pin and a release pin. With `pin_ffi.sh release v0.202611.0` and `-Pmapigrade.ffiDir=/nonexistent`, it logged `MapLibre Native FFI 0.202611.0 from Maven Central`, and `releaseRuntimeClasspath` of `:mapigrade` lists `org.maplibre.nativeffi:maplibre-native-ffi-runtime-opengl-android:0.202611.0`.

## 7. Tests and consumer build

- [x] 7.1 Replace D252's rules in `ffi_pins_test.dart` with D274's; verify with unit tests over sample lock and pubspec texts:
  - a release pin passes;
  - a hosted pin with a stable version fails;
  - a hosted pin with Android checksums and without `android` in the pubspec fails, and the reverse fails;
  - a hosted pin whose URLs name another tag fails;
  - a preset without a checksum fails;
  - a hosted prerelease with matching values passes.
- [x] 7.2 Update `ffi_notices_test.dart` and `third_party_notices_test.dart` for the tarballs of `MAPLIBRE_FFI_PINNED_PRESETS` of either kind of pin, with the expected copy of a differing notice computed by `merge_notices.py`; verify that they pass with the tarballs of 4.1 and the notices of 4.3, fail when `notices/android/rust.md` lacks one crate, and are skipped without the tarballs
- [x] 7.3 Update `scripts/consumer_build.sh` and `.github/workflows/consumer-build.yml` to expect the APK libraries for the ABIs that the pin provides; verify by reading the check against the three cases of the spec, and in 10.2

## 8. Skills and docs

- [x] 8.1 Write `.claude/skills/maplibre-ffi-fork/SKILL.md` with the procedure of D276, including the case where no fork commit is needed and the stop on a failed build; verify by reading it against D276 and the results of 1.2
- [x] 8.2 Write `.claude/skills/maplibre-ffi-pin/SKILL.md` with the procedures of D273 and D277: switch to a release, switch to an existing hosted build, make a new hosted build. It lists the files to commit and the tests to run, and asks before each public action. Verify by reading it against D273 and D277
- [x] 8.3 Replace "Prerelease without an FFI release" in `docs/releasing.md` with "Hosted FFI builds", and update `docs/packaging.md` for the hosted mode and the lock keys; verify that both skills link to these sections and repeat no rationale from them

## 9. First hosted build

- [x] 9.1 With the `maplibre-ffi-fork` skill, create the fork commit for FFI main `0023712` and mln-rs main `34f4215`, and ask the user before pushing the branch; verify that the branch builds `macos-arm64` and that `git ls-tree` of its head names `34f4215…`. If the build fails, stop and report to the user
  - 2026-11-30: FFI main had moved to `06a6848` (only a Kotlin link fix after `0023712`), and mln-rs main to `6f2a876`, whose 8 newer commits change the C API (fling deltas, gesture parts in camera events); we kept mln-rs `34f4215`. In a git worktree, because the FFI checkout holds the user's work: branch `ffi-06a6848-mln-rs-34f4215`, commit `769990ad53d3e42bb3fbad502e04ae1b1b6b1cb0`, only the submodule changed (`sync-c-headers` changed nothing; `34f4215` is on mln-rs main, so `.gitmodules` is unchanged). `mise run build macos-arm64` passed, with the FFI's `check-exports` reporting 211 symbols. Pushed to `greensopinion/maplibre-native-ffi` with the user's approval.
- [x] 9.2 Set the lock's repository and commit to the fork commit, run `scripts/build_hosted_ffi.sh`, and record the asset checksums here; verify that all checks pass, including no `libicucore` imports in `ios-arm64`
  - 2026-11-30: tag `maplibre-native-ffi-769990a`; all 13 presets packaged (about 145 s each without a Cargo cache), all checks passed, no `libicucore` import in the `ios-arm64` slice of the xcframework, `ffi-build.json` names `769990a` and mln-rs `34f4215`. Checksums:
    - `MaplibreNativeC.xcframework.zip`: `6b1961314ee3279abfbed912a55e7a88c6d1561cc3f37cbc0f6c1262b3e78b8e`
    - `maplibre-native-c-android-arm.tar.gz`: `6b6216ad373d92bdfa08b111cb8a1f99483dfe70dfbba88d8b1923487b870e8d`
    - `maplibre-native-c-android-arm64.tar.gz`: `e5fb0f9c2e613a86357e3353e65ac54524d5b1f7b2adee2ffd1a1e0a38e498bc`
    - `maplibre-native-c-android-x64.tar.gz`: `91291aeb2fa850b3496cf15f27463d0c9262c92bd453d3158394de1151fdfde8`
    - `maplibre-native-c-android-x86.tar.gz`: `026d6e08ca90a34b1ba1cc1bc38f10b3261bd7c420baeefdb67dbe34532a641a`
    - `maplibre-native-c-ios-arm64.tar.gz`: `8c58a263a9e8af75580fbcc2255d01bb469cb686e6d9e6dfa9932b5e05272703`
    - `maplibre-native-c-ios-maccatalyst-arm64.tar.gz`: `5ff52712c77419f0a3399dea1fcc3cf11ecf247218a81042ccc104159540a3b8`
    - `maplibre-native-c-ios-simulator-arm64.tar.gz`: `f1f70cb3dbea7cd63805653e136a3f95e6e0c19837ac1ee212945cb18ee70b6d`
    - `maplibre-native-c-macos-arm64.tar.gz`: `cb56f0aa3fad2f94ac005bfbd68e869a419df5b673b01d7061536147d515fe2a`
    - `maplibre-native-c-macos-x64.tar.gz`: `a3c61495a2d97690b46ca13142f88a8466764ad365d5feed2be86ef58481bda6`
    - `maplibre-native-c-tvos-arm64.tar.gz`: `086d6b7e6e0455e7392f8eb592451816f161782f8b4eea60bf44d545424cc658`
    - `maplibre-native-c-tvos-simulator-arm64.tar.gz`: `bcb9b9b60b311cf3ce229c512a600f3b3417bdf4f72b4e5e7cd3850c283f515e`
    - `maplibre-native-c-visionos-arm64.tar.gz`: `edc2da88e9aea9582a37e9a14e318d355ff99846be3b09540a2245a31ca1abf2`
    - `maplibre-native-c-visionos-simulator-arm64.tar.gz`: `697462c5fa9e375df419acc51a3bdcd35634b7b04685e7d85df2b982863f423e`
    - `ffi-build.json`: `5955c1c0c68622f638e4dda319c7d30ccce8e111b5a72a2b907a5b8e6baf91a4`
- [x] 9.3 Ask the user to create the prerelease `maplibre-native-ffi-<short commit>` of `greensopinion/mapigrade` with the release notes, and upload the output directory; then run `scripts/pin_ffi.sh hosted <tag>`; verify that `shasum -a 256 -c` passes for the downloaded assets, and that the unit tests of both packages pass except the test of D274 that requires a prerelease version on this branch
  - 2026-11-30: the user approved, and Claude created the prerelease `maplibre-native-ffi-769990a` of `greensopinion/mapigrade` with `gh release create` (notes cut to the first two paragraphs at the user's request; the script's template too). The 16 downloaded assets match `SHA256SUMS`. `pin_ffi.sh hosted maplibre-native-ffi-769990a` changed the lock, `Package.swift` and `notices/{android,darwin}/rust.md` (crates of mln-rs `34f4215`). Unit tests: `flutter_mapigrade` all pass; `mapigrade` all pass except `the package can be released with its FFI pin` (its only problem: the stable version `0.1.0` with a hosted pin, as D274 expects for this branch; the Android declaration now matches the Android archives).

## 10. Verification

- [x] 10.1 Switch round trip in a scratch clone: `pin_ffi.sh release v0.202611.0`, then `pin_ffi.sh hosted <tag of 9.3>`; verify that the second lock, `Package.swift` and `notices/` equal those of 9.3, and that no FFI build ran
  - 2026-11-30, in the main checkout with the state saved first: `pin_ffi.sh release v0.202611.0`, then `pin_ffi.sh hosted maplibre-native-ffi-769990a` (5 s, no FFI build); the lock, `Package.swift` and `notices/` equal those of 9.3 byte for byte.
- [x] 10.2 Run `scripts/consumer_build.sh <work-dir> android ios macos` from a clean clone with the pin of 9.3, the version set to a prerelease in the clone, no local FFI build, and SwiftPM's and Gradle's caches for the assets deleted; verify that every build succeeds, the APK has both libraries for `arm64-v8a` and `x86_64`, and the iOS and macOS applications contain `MaplibreNativeC.framework`
  - 2026-11-30: the change isn't committed, and the dry run warns about modified files, so the run used a snapshot of the working tree as a new git repository in the scratchpad (no `third_party/`), with `set_version.sh 0.2.0-beta.2` and CHANGELOG headings; both dry runs reported 0 warnings. Gradle's `mapigrade-ffi` cache was empty, and SwiftPM had no entry for the asset. The release APK, the iOS simulator and device builds and the macOS build succeeded; the APK has both libraries for `arm64-v8a`, `armeabi-v7a` and `x86_64`, and SwiftPM downloaded the hosted xcframework. The first run expected `x86` libraries too; Flutter builds no release app for `x86`, so `consumer_build.sh` no longer expects them, and the Android rerun passed.
- [x] 10.3 Install the release build of the test harness, built without `mapigrade.ffiDir` and with the xcframework moved aside, on the Pixel 4a (5G), an x86_64 emulator, the iPhone 15 Pro Max and the Mac, one background command per device; verify that the map appears with a style and tiles loaded over HTTPS on each, and terminate the apps afterwards
  - 2026-11-30, pin `maplibre-native-ffi-769990a`, local xcframework moved aside and SwiftPM's manifest cache deleted, Android built with `-P mapigrade.ffiDir=/nonexistent` (log: hosted build, ABIs `armeabi-v7a, arm64-v8a, x86, x86_64`). The map with OpenFreeMap Liberty, its tiles loaded over HTTPS, appeared on the Pixel 4a (5G) and the Mac (screenshots), and on the iPhone 13 (checked by the user; `idevicescreenshot` needs the Developer Disk Image). The user chose the iPhone 13 instead of the iPhone 15 Pro Max, and the arm64 emulator `mapigrade-api37` (Android 17, 16 KB pages) instead of an x86_64 emulator, which Apple-silicon Macs can't run; it showed the map too. The `x86_64` libraries run in CI's Linux emulator job. All apps were closed afterwards.
- [x] 10.4 Build the Epic Ride Weather app with `flutter build ipa` and `flutter build appbundle` against the pin of 9.3, without running its `build-release.sh` upload steps; verify that both builds succeed, that `nm -um` on the archive's `MaplibreNativeC` lists no `libicucore` import, and that the bundle contains `libmaplibre-native-c.so` for `arm64-v8a`. The user decides whether to submit the builds to the stores, and records the outcome of App Store review here (design, Open Questions)
  - 2026-11-30, pin `maplibre-native-ffi-769990a`, local xcframework moved aside: `flutter build ipa` succeeded; the archive's `MaplibreNativeC` has no `libicucore` import, and the executable exports `_map_texture_create`. `flutter build appbundle` failed once in the `sqlite3` package's build hook (GitHub answered its library download with 618 `jwt:expired`), and succeeded on the retry; Gradle used the hosted build, and the bundle has `libmaplibre-native-c.so` and `libmapigrade.so` for `arm64-v8a`. The app's packaging excludes still name `libflutter_mapigrade.so`, so the bundle has `libmapigrade.so` without the FFI library for `armeabi-v7a` and `x86_64`; that is the app's to fix. Store submission and its outcome: the user's decision, not yet made.
