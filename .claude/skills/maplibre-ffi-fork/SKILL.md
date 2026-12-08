---
name: maplibre-ffi-fork
description: Create a commit on greensopinion/maplibre-native-ffi that contains a given MapLibre Native FFI commit with its mln-rs submodule at a given mln-rs commit. Use when the user wants to build the FFI with an mln-rs commit that the FFI commit doesn't record, such as an unreleased mln-rs fix, for a hosted build or to try the change.
---

# Fork commit of the FFI with another mln-rs

Design D276 of the hosted-ffi-builds change (`openspec/changes/archive/*-hosted-ffi-builds/design.md`, or `openspec/changes/hosted-ffi-builds/` before the archive) states why. `docs/ffi-builds.md`, "Make a hosted build", states where the commit is used.

## Inputs

Ask for any you don't have:

- the FFI commit, usually `main` of `maplibre/maplibre-native-ffi`;
- the mln-rs commit, of `maplibre/mln-rs` or of `greensopinion/mln-rs`.

## Steps

Work in an FFI checkout that has a remote for `greensopinion/maplibre-native-ffi`, such as a checkout of `maplibre/maplibre-native-ffi` next to this repository with the remote `fork`. Don't use `third_party/maplibre-native-ffi-src` of mapigrade, which its scripts check out.

1. Fetch the FFI commit from `origin` and resolve it to a full hash.
2. Compare `git ls-tree <FFI commit> third_party/mln-rs` with the mln-rs commit. When they're equal, stop: report that the FFI commit already records that mln-rs commit, so the lock can pin the FFI commit itself and no fork commit is needed.
3. Create the branch `ffi-<short FFI commit>-mln-rs-<short mln-rs commit>` from the FFI commit.
4. Decide where the mln-rs commit comes from: run `gh api repos/maplibre/mln-rs/compare/main...<mln-rs commit> --jq .status`. With `behind` or `identical`, the commit is on upstream main. Otherwise set the submodule's URL to the fork:

   ```sh
   git config -f .gitmodules submodule.third_party/mln-rs.url https://github.com/greensopinion/mln-rs
   ```

5. Move the submodule: `git update-index --cacheinfo 160000,<mln-rs commit>,third_party/mln-rs`, then run `tools/deps/sync-submodules` and check that `git -C third_party/mln-rs rev-parse HEAD` is the mln-rs commit.
6. Run `mise run sync-c-headers`. When it changes `include/`, the mln-rs commit changes the C API, and mapigrade may need changes too: tell the user.
7. Commit the submodule, `.gitmodules` (when step 4 changed it) and `include/` in one commit. Its message names both commits and why the build needs this mln-rs commit, such as an mln-rs fix that FFI main doesn't have yet. Don't add an attribution line.
8. Build one preset: `mise run build macos-arm64`. When the build fails because the FFI source needs a change for this mln-rs, stop and report the error. Don't change FFI source on your own.
9. Ask the user before pushing: "Push branch `<branch>` to greensopinion/maplibre-native-ffi?". Push only after a yes, with `git push fork <branch>`.

Report the branch and the full commit hash. The user, or the `maplibre-ffi-pin` skill, then sets `MAPLIBRE_FFI_REPO=https://github.com/greensopinion/maplibre-native-ffi.git` and `MAPLIBRE_FFI_COMMIT=<hash>` in mapigrade's lock.

## Rules

- Never force-push, rebase or delete a pushed branch: a lock or a hosted build may reference its commit by hash. A newer FFI or mln-rs commit gets a new branch.
- Ask before every push.
