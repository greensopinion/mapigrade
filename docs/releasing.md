# Releasing mapigrade and flutter_mapigrade

A release publishes the same version of `mapigrade` and `flutter_mapigrade` to pub.dev. `flutter_mapigrade` depends on exactly that version of `mapigrade` (design D231 of the split-mapigrade-package change), so every release publishes both. It takes two commands: `scripts/release.sh prepare` opens the release pull request, and `scripts/release.sh publish` merges it and pushes the tag that starts the `Publish` workflow (`.github/workflows/publish.yml`). Design D540-D554 of the automate-releases change states the reasons.

Either FFI pin can be released with any version. A release runs no device tests: run them for each change that needs them, before it's merged.

## One-time setup

1. In the repository's settings, turn on immutable releases.
2. Create the GitHub environment `pub.dev`, without required reviewers.
3. On the admin page of each package on pub.dev, turn on automated publishing from GitHub Actions for `greensopinion/mapigrade`, with the tag pattern `v{{version}}`, and require the environment `pub.dev`.

`scripts/release.sh` needs `git`, `gh` signed in with access to the repository, `python3` and Flutter.

## Prepare

```sh
scripts/release.sh prepare                         # next patch version, such as 1.0.4
scripts/release.sh prepare --minor                 # next minor version, such as 1.1.0
scripts/release.sh prepare --prerelease            # 1.0.4-beta.1, or the next beta
scripts/release.sh prepare --minor --prerelease    # 1.1.0-beta.1
```

The command makes the branch `release/<version>` from `main` on GitHub, with one commit, `release <version>`. That commit:

- sets the version of both packages and `flutter_mapigrade`'s constraint on `mapigrade` (`scripts/set_version.sh`);
- renames `## Unreleased` to the version in both CHANGELOGs;
- changes nothing else. Entries of earlier prereleases stay below the new one.

It then pushes the branch and opens the pull request. When a CHANGELOG has a **BREAKING** entry and the version doesn't raise the minor version, the command shows the entry, suggests `--minor`, and asks before it continues. It fails when a CHANGELOG has no entry under `## Unreleased`, and when a release pull request is open. `flutter_mapigrade` exports the API of `mapigrade`, so add the `mapigrade` entries that apply to its users to its CHANGELOG as well.

Check the CHANGELOG entries in the pull request. To change one, merge the change to `main` in its own pull request; the next `publish` makes the release commit again.

## Publish

```sh
scripts/release.sh publish
```

When every workflow run of the pull request's commit has passed, the command merges the pull request and pushes the tag `v<version>` on the merged commit. The tag starts the `Publish` workflow and `Deploy the web demo`. The command stops, and exits with 3, when:

- a workflow run hasn't finished or has failed. It lists them; run `publish` again after CI.
- `main` has moved since the release commit. It makes the release commit again on `main`, with the CHANGELOG entries that `main` has now, force-pushes it, and CI runs again.

The `Publish` workflow checks that the tag matches both versions, fetches the browser modules, and, for each package, runs the publish dry run (no warnings; `mapigrade`'s archive has `assets/web/webgpu/` and `assets/web/webgl/`) and pana (full points), and publishes it. It publishes `flutter_mapigrade` after pub.dev lists `mapigrade`, and at the end it checks that pub.dev lists both packages with Android, iOS, macOS and web.

## When a step fails

- `publish` fails after the merge, before the tag: run `publish` again. It tags the merged release commit.
- The `Publish` workflow fails before an upload: fix the cause on `main`, then run `prepare` for the next version. The tag stays on the release commit, which pub.dev doesn't have.
- The `Publish` workflow fails after `mapigrade` is published, for example on a network error: rerun the failed run in GitHub. It skips `mapigrade` and publishes `flutter_mapigrade`.
- To test the workflow without a release, start it with `gh workflow run publish.yml --ref <branch>`. It runs the checks and uploads nothing.
