## Context

pub.dev lists `mapigrade` and `flutter_mapigrade` 0.2.0 and 0.2.1 with the release pin of FFI 0.202612.2, and 0.2.2-beta.1 to beta.3 with hosted pins. `main` has version 0.2.2-beta.3 and the hosted pin `maplibre-native-ffi-6d1a5ed-2`: FFI commit `6d1a5ed`, our fork commit that is upstream FFI commit `379b0bb` with mln-rs commit `5674e95`. Commit 5a0a09d pinned it after beta.3. It has the same source as `maplibre-native-ffi-6d1a5ed`, which beta.2 and beta.3 used, and adds the browser archives for WebGPU and WebGL2. Its native archives differ byte for byte from those of `6d1a5ed`, because the build isn't reproducible.

D274 of `hosted-ffi-builds` made `ffi_pins_test.dart` refuse a stable version with a hosted pin. `docs/releasing.md` states the same rule, and its version rule covers only versions below 1.0.0.

The GitHub release `maplibre-native-ffi-6d1a5ed-2` is a prerelease, and the repository doesn't have immutable releases turned on.

## Goals / Non-Goals

**Goals:**

- Publish 1.0.0 with web support on the hosted pin, while the rule of D274 still holds for every later stable version.
- READMEs and `docs/limitations.md` that match what 1.0.0 does.

**Non-Goals:**

- A new hosted build, or a release pin.
- A prerelease of 1.0.0 before 1.0.0.
- Changes to code, API or behavior. A defect that the release checks find gets its own change.
- The open tasks 2.3 of `publish-web-demo` and 3.2 of `add-web-layer-and-demo`.

## Decisions

### D468: a one-time exception for 1.0.0

`ffi_pins_test.dart` accepts a stable version with a hosted pin only for the pair (version `1.0.0`, hosted tag `maplibre-native-ffi-6d1a5ed-2`). It applies the other hosted-pin rules of D274 to the pair: assets under the tag, one checksum per Android preset, and Android declared if and only if there are Android checksums. Any other stable version with a hosted pin, including 1.0.0 with another hosted build and 1.0.1 with this one, fails as before.

The user decided on an exception for this release, not a new policy.

Alternatives:

- Accept the red test on the release branch, as D274 did on `mapigrade-map`. The release pull request must pass `Tests`, and we don't accept failing tests.
- Allow a stable version with any hosted pin, under a condition such as immutable release assets. The user decided against a standing policy.
- A release pin. Upstream FFI releases have no browser modules, so 1.0.0 would have no map on web.

### D469: the hosted build `maplibre-native-ffi-6d1a5ed-2` as it is

1.0.0 uses the build that `main` pins. Its source is the one that beta.2 and beta.3 shipped, and since 5a0a09d `main`'s CI and device tests have run with it. No published version has had its native archives. That holds for every FFI pin update, release pins included, so it doesn't call for a prerelease first.

Alternative: a new hosted build from upstream FFI `main` (7ddb90a). It adds FFI and mln-rs changes that no version has had, without a fix that 1.0.0 needs.

### D470: the hosted assets aren't made immutable

The user accepts the risk that the assets of `maplibre-native-ffi-6d1a5ed-2` are replaced or deleted. The SHA-256 values in the lock make a build fail on a replaced asset, but nothing prevents the replacement. We keep the rule of `ffi-builds.md` that a hosted build's assets are never replaced.

### D471: versions within 1.x

Within 1.x, a change that breaks the API of either package increases the minor version, and a fix or a compatible change increases the patch version. This is the rule that applied below 1.0.0, now applied to 1.x. The user will decide on 2.x and later when they come. The CHANGELOG marks each breaking change **BREAKING** with its migration, as before. The root README states the rule, so that a developer who wants no breaking change from `flutter pub upgrade` constrains the package to one minor version, such as `'>=1.0.0 <1.1.0'`. Pub has no `~` constraint.

Alternative: strict semantic versioning, where a breaking change increases the major version. The user decided against it for 1.x.

### D472: one 1.0.0 entry per package, from 0.2.1

As D360 of `release-0-2-0` and `docs/releasing.md` describe, each CHANGELOG replaces `## Unreleased` with one `## 1.0.0` entry. The entry describes the change from 0.2.1, the previous stable version, and leaves the entries of 0.2.2-beta.1 to beta.3 below it unchanged. It leaves out fixes of defects that only a prerelease had. It names the FFI build as the prerelease entries do, and states that the version contains the browser modules, which the `mapigrade` README refers to. The user reviews the entries before they go into the CHANGELOGs.

### D473: README and limitations wording

- Root README "Status": the statement that the API can change between 0.x releases becomes D471's rule for 1.x.
- Root and demo READMEs: "the pinned FFI release" becomes "the pinned FFI build". The root README's "Development requirements" states that the Android build downloads the archives of the pinned build from this repository's GitHub release with a hosted pin, and gets them from Maven Central with a release pin.
- `mapigrade` README "Limitations" and `docs/limitations.md`: the statements that the globe is untested or unsupported are replaced by the globe limitations of the 1.0.0 CHANGELOG entry: markers with `pitchAlignment: MarkerAlignment.map` or an `altitude` other than 0 aren't drawn on a globe, and feature queries on a globe query a different area than the map draws.
- `flutter_mapigrade` README: the requirements table gets the Web row of the `mapigrade` README.
- Both package READMEs, "Change style properties": "The package has no API that adds sources or layers to the loaded style." is narrowed to: `controller.style` doesn't add sources or layers; `MapigradeStyleOverlay` does.
- Both package READMEs: "One Dart API and one renderer on Android, iOS and macOS" includes web.
- The example READMEs stay unchanged: the examples have no web target.

These edits go on `release/1.0.0` with the version and the CHANGELOGs. The runbook's limit to the version, the CHANGELOGs and the READMEs applies to the release branch of a prerelease with a hosted pin, not to this release.

## Risks / Trade-offs

- [The assets of `maplibre-native-ffi-6d1a5ed-2` are replaced or deleted, and every application build of 1.0.0 fails] → Accepted by the user (D470).
- [`flutter pub upgrade` moves a `^1.0.0` application to a 1.x minor version with a breaking change] → The root README states D471's rule, and each **BREAKING** entry states its migration.
- [The native archives of `6d1a5ed-2` have a defect that those of `6d1a5ed` didn't have] → The device tests on the release branch, on a connected iPhone or iPad and the cloud devices, and the release-mode iOS build from a clean clone.
- [The device test "display buffers replaced by resizes are freed afterwards" fails on the iPhone 13, as it did from 2026-12-06] → 72649e1 changed the test on 2026-12-07. The device tests on the release branch show whether it passes. If it fails, it is fixed in its own change before the release.
- [The 1.0.0 entry of `mapigrade` loses an entry of `## Unreleased` or of the 0.2.2 prereleases] → The user reviews the entries with a list that states for each existing bullet whether it was kept, merged or left out (D472).
