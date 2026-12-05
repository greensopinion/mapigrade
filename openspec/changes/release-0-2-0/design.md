## Context

pub.dev lists `flutter_mapigrade` 0.0.1 to 0.1.0 and 0.2.0-beta.1 to beta.6, and `mapigrade` 0.2.0-beta.1 to beta.6 only (beta.4 retracted). The package split (split-mapigrade-package) came after 0.1.0, so the types that `mapigrade` contains were part of `flutter_mapigrade` 0.1.0, under the names that 0.2.0-beta.1 changed.

Each CHANGELOG has a section per beta and a `## Unreleased` section. Each beta section and the Unreleased section describe the change from the previous beta. Some entries change or fix what an earlier beta added, for example the read-back form of a color from `MapigradeController.style` (beta.4, an API from beta.3), and the empty map after the app is shown again (a beta.6 defect, fixed in Unreleased).

`docs/releasing.md` describes the preparation of a stable release on `main`, and the CHANGELOG step as renaming `## Unreleased` to the version. For 0.0.4 we used a release pull request (PR #14).

## Goals / Non-Goals

**Goals:**

- A developer on `flutter_mapigrade` 0.1.0, or new to either package, learns from one CHANGELOG entry what 0.2.0 contains and what to change in their code.
- The release runs `Tests` and `consumer-build` on the commit that we publish.

**Non-Goals:**

- A list of the changes from 0.2.0-beta.6.
- Any change to code, API or behavior. A defect found during the release checks gets its own change.

## Decisions

### D360: one complete 0.2.0 entry per package

Each package's CHANGELOG gets one `## 0.2.0` entry. For `flutter_mapigrade` it describes the change from 0.1.0. For `mapigrade`, which has no earlier stable release, it describes the package. The beta sections stay below it, unchanged, as the record of what each prerelease contained.

Alternatives:

- Rename `## Unreleased` to `## 0.2.0`, as `docs/releasing.md` says. A developer on 0.1.0 then reads seven sections and works out the net change, including entries that later betas reversed.
- A 0.2.0 entry with a summary from 0.1.0 and a part "since 0.2.0-beta.6". The user decided against the second part.
- Fold the beta sections into 0.2.0 and delete them. pub.dev still lists the betas, and their changelog would be lost.

### D361: how each existing entry enters the 0.2.0 entry

Each bullet of the Unreleased section and of the beta sections is measured against 0.1.0:

- An entry that changes something that 0.1.0 had stays, rewritten against 0.1.0. Example: `MapigradeLayer` takes `style`, a `StyleSource`, in place of `styleUrl` or `styleJson`.
- An entry that changes something that a beta added becomes part of that feature's description, without **BREAKING**. Example: the read-back form of a color becomes part of the description of `MapigradeController.style`.
- An entry that fixes a defect that only a beta had is left out. Example: the beta.4 iOS build failure. PR #39's entry is left out unless 0.1.0 had the same defect.
- The FFI entry states the FFI release and the renderer (mln-rs) and what changed for the app from 0.1.0 (downloads, license page, platforms), not the hosted builds of the betas.

**BREAKING** marks only a change that breaks code written for 0.1.0, each with its migration. `mapigrade`'s entry has no **BREAKING** marks, because the package has no earlier stable release. The rename table of 0.2.0-beta.1 belongs to `flutter_mapigrade`'s entry only.

Before the entries are written into the CHANGELOGs, the user reviews them, together with a list that states for each existing bullet whether it was kept, merged into a feature or left out.

### D362: stable releases through a release pull request

We prepare 0.2.0 on the branch `release/0.2.0` and merge it into `main` through a pull request, with the release commit last (as for 0.0.4). The pull request runs `Tests` and `consumer-build` on the commit that is published. `docs/releasing.md` changes to describe this, and to add D360's CHANGELOG step for a stable release that follows prereleases.

Alternative: prepare and push on `main`, as the runbook says. No workflow then checks the release commit before it is on `main`.

## Risks / Trade-offs

- [A developer on 0.2.0-beta.6 has no list of the changes since beta.6] → The user accepted this (D360). The 0.2.0 entry names every change that breaks code written for 0.1.0, which includes `StyleSource` and the argument checks.
- [An entry is lost or misrepresented when seven sections become one] → The review list of D361 accounts for every existing bullet.
- [The published archive doesn't build for iOS, as 0.2.0-beta.4 didn't] → A release-mode iOS build of the example from a clean clone of the release branch, in addition to `consumer-build`.
- [PR #39 changes `mapigrade`'s CHANGELOG] → `release/0.2.0` is rebased on `main` after PR #39 is merged, before the entries are written.
