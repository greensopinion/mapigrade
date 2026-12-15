#!/usr/bin/env bash
# Prepares and approves a release of mapigrade and flutter_mapigrade (design
# D540-D545 of the automate-releases change; docs/releasing.md).
#
#   scripts/release.sh prepare [--minor] [--prerelease]
#   scripts/release.sh publish
#
# prepare opens the release pull request from release/<version>, with the one
# commit "release <version>" on the newest commit of main. publish merges it
# when every workflow run of its commit has passed, and pushes the tag
# v<version> on the merged commit, which starts .github/workflows/publish.yml.
# When main has moved since prepare, publish makes the release commit again on
# main, force-pushes it, and stops until CI has run.
#
# Exit status: 0 when the step is done, 3 when publish stops to wait for CI,
# and 1 on an error. Both commands work in a temporary worktree and leave the
# checkout they run from unchanged.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plan=(python3 "$repo_root/scripts/release_plan.py")
worktree=""
created_branch=""

fail() {
  echo "release.sh: $*" >&2
  exit 1
}

usage() {
  sed -n '5,6p' "${BASH_SOURCE[0]}" | sed 's/^# *//' >&2
  exit 2
}

cleanup() {
  if [[ -n "$worktree" ]]; then
    git -C "$repo_root" worktree remove --force "$worktree" 2>/dev/null || true
    rm -rf "$worktree"
  fi
  if [[ -n "$created_branch" ]]; then
    git -C "$repo_root" branch -D "$created_branch" >/dev/null 2>&1 || true
  fi
}
trap cleanup EXIT

git_() { git -C "$repo_root" "$@"; }

indent() {
  local line
  while IFS= read -r line; do echo "  $line"; done <<< "$1"
}

fetch() {
  git_ fetch --quiet origin main
  git_ fetch --quiet --tags origin
}

version_on_main() {
  git_ show origin/main:packages/mapigrade/pubspec.yaml | sed -n 's/^version: //p'
}

# Prints "<number> <branch> <url>" of the open release pull request, if any.
open_release_pr() {
  gh pr list --state open --base main --json number,headRefName,url \
    --jq '.[] | select(.headRefName | startswith("release/")) | "\(.number) \(.headRefName) \(.url)"'
}

# Asks the maintainer to confirm a version that doesn't raise the minor
# version although a CHANGELOG has a BREAKING entry (design D545). $1 is the
# directory with the CHANGELOGs.
confirm_breaking() {
  local dir="$1" version="$2" entries status=0
  entries="$("${plan[@]}" breaking "$dir" "$version")" || status=$?
  case $status in
    0) return 0 ;;
    3) ;;
    *) fail "can't read the CHANGELOGs" ;;
  esac
  echo "These entries under ## Unreleased are BREAKING:"
  indent "$entries"
  echo "Version $version doesn't raise the minor version; prepare --minor would make it a minor version."
  [[ -t 0 ]] || fail "confirm version $version in a terminal, or use --minor"
  local answer
  read -r -p "Release the breaking changes in $version? [y/N] " answer
  [[ "$answer" == [yY] ]] || fail "stopped; nothing changed"
}

# Makes the release commit for $1 in a new worktree of origin/main, on the
# local branch release/$1. Fails, and leaves no branch, when there's nothing
# to release.
make_release_commit() {
  local version="$1" status=0
  worktree="$(mktemp -d "${TMPDIR:-/tmp}/mapigrade-release.XXXXXX")"
  git_ worktree add --quiet --detach "$worktree" origin/main
  confirm_breaking "$worktree" "$version"
  (cd "$worktree" && scripts/set_version.sh "$version" > /dev/null)
  "${plan[@]}" changelog "$worktree" "$version" || status=$?
  case $status in
    0) ;;
    4) fail "nothing to release: neither CHANGELOG has an entry under ## Unreleased on main" ;;
    *) fail "the CHANGELOG step failed" ;;
  esac
  local log="$worktree/version_test.log"
  (cd "$worktree/packages/flutter_mapigrade" && flutter test test/version_test.dart) > "$log" 2>&1 \
    || { cat "$log" >&2; fail "version_test.dart failed"; }
  rm "$log"
  git -C "$worktree" switch --quiet -C "release/$version"
  created_branch="release/$version"
  git -C "$worktree" add packages/mapigrade/pubspec.yaml packages/flutter_mapigrade/pubspec.yaml \
    packages/mapigrade/CHANGELOG.md packages/flutter_mapigrade/CHANGELOG.md
  git -C "$worktree" commit --quiet -m "release $version"
}

prepare() {
  local args=() arg
  for arg in "$@"; do
    case $arg in
      --minor | --prerelease) args+=("$arg") ;;
      *) usage ;;
    esac
  done
  fetch
  local open
  open="$(open_release_pr)"
  [[ -z "$open" ]] || fail "a release pull request is open already: ${open##* }"
  local version
  version="$("${plan[@]}" version "$(version_on_main)" ${args[@]+"${args[@]}"})"
  if git_ ls-remote --exit-code --heads origin "release/$version" > /dev/null; then
    fail "origin already has the branch release/$version"
  fi
  make_release_commit "$version"
  git -C "$worktree" push --quiet --set-upstream origin "release/$version"
  gh pr create --base main --head "release/$version" --title "release $version" --body ""
}

# Prints the workflow runs of commit $1 that haven't passed, one per line, or
# "none" when no workflow ran for it.
unfinished_runs() {
  gh run list --commit "$1" --limit 100 --json workflowName,status,conclusion \
    --jq 'if length == 0 then "none" else
            .[] | select(.status != "completed" or (.conclusion | IN("success", "skipped", "neutral") | not))
                | "\(.workflowName): \(if .status == "completed" then .conclusion else .status end)"
          end'
}

tag_and_push() {
  local version="$1" commit="$2"
  local subject
  git_ fetch --quiet origin main
  subject="$(git_ log -1 --format=%s "$commit")"
  [[ "$subject" == "release $version" ]] || fail "the merged commit $commit is \"$subject\", not \"release $version\""
  [[ "$(git_ show "$commit:packages/mapigrade/pubspec.yaml" | sed -n 's/^version: //p')" == "$version" ]] \
    || fail "the merged commit $commit doesn't have version $version"
  local tagged
  if tagged="$(git_ rev-parse --quiet --verify "refs/tags/v$version^{commit}")"; then
    [[ "$tagged" == "$commit" ]] || fail "the local tag v$version is on $tagged, not on $commit"
  else
    git_ tag "v$version" "$commit"
  fi
  git_ push --quiet origin "refs/tags/v$version"
  echo "Pushed v$version on $commit."
  local url=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    url="$(gh run list --workflow publish.yml --event push --limit 20 --json headBranch,url \
      --jq ".[] | select(.headBranch == \"v$version\") | .url" | head -1)"
    [[ -n "$url" ]] && break
    sleep 3
  done
  echo "Publish run: ${url:-not started yet; see the Actions page of the repository}"
}

publish() {
  [[ $# -eq 0 ]] || usage
  fetch
  local open
  open="$(open_release_pr)"
  if [[ -z "$open" ]]; then
    # After a failure between the merge and the tag (design D543).
    local merged version commit
    merged="$(gh pr list --state merged --base main --limit 20 --json headRefName,mergeCommit \
      --jq '[.[] | select(.headRefName | startswith("release/"))][0] | "\(.headRefName) \(.mergeCommit.oid)"')"
    [[ -n "$merged" && "$merged" != "null null" ]] || fail "no release pull request; run prepare first"
    version="${merged%% *}"
    version="${version#release/}"
    commit="${merged##* }"
    if git_ rev-parse --quiet --verify "refs/tags/v$version" > /dev/null; then
      fail "no open release pull request, and v$version is tagged; run prepare for the next release"
    fi
    tag_and_push "$version" "$commit"
    return 0
  fi
  local number branch url version head
  read -r number branch url <<< "$open"
  version="${branch#release/}"
  head="$(gh pr view "$number" --json headRefOid --jq .headRefOid)"
  git_ fetch --quiet origin "$branch"
  local main
  main="$(git_ rev-parse origin/main)"
  if [[ "$(git_ rev-parse "$head^")" != "$main" || "$(git_ rev-list --count "origin/main..$head")" != 1 ]]; then
    echo "main has moved since the release commit; making it again on $(git_ log -1 --format='%h %s' "$main")."
    make_release_commit "$version"
    git -C "$worktree" push --quiet --force-with-lease="$branch:$head" origin "HEAD:$branch"
    echo "Pushed the new release commit to $url. CI runs again; run publish after it has passed."
    exit 3
  fi
  local unfinished
  unfinished="$(unfinished_runs "$head")"
  if [[ "$unfinished" == none ]]; then
    echo "No workflow has run for $head yet; run publish after CI has passed."
    exit 3
  fi
  if [[ -n "$unfinished" ]]; then
    echo "These workflow runs of $url haven't passed:"
    indent "$unfinished"
    exit 3
  fi
  gh pr merge "$number" --rebase
  local commit=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    commit="$(gh pr view "$number" --json state,mergeCommit --jq 'select(.state == "MERGED") | .mergeCommit.oid')"
    [[ -n "$commit" ]] && break
    sleep 3
  done
  [[ -n "$commit" ]] || fail "$url isn't merged; run publish again"
  tag_and_push "$version" "$commit"
}

[[ $# -ge 1 ]] || usage
command="$1"
shift
case $command in
  prepare) prepare "$@" ;;
  publish) publish "$@" ;;
  *) usage ;;
esac
