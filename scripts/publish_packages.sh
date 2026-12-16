#!/usr/bin/env bash
# The steps of .github/workflows/publish.yml (design D547-D549 of the
# automate-releases change).
#
#   scripts/publish_packages.sh package <mapigrade|flutter_mapigrade> <version> check|upload
#   scripts/publish_packages.sh platforms <version>
#
# `package` runs the publish dry run and pana, and with `upload` publishes the
# package with pub.dev's automated publishing, unless pub.dev lists the version
# already. For flutter_mapigrade it first waits up to 10 minutes until pub.dev
# lists mapigrade at the version; with `check`, it skips flutter_mapigrade
# when pub.dev doesn't list it. Run scripts/fetch_web_ffi.sh before it.
# `platforms` waits up to 30 minutes until pub.dev's tags of both packages at
# the version include Android, iOS, macOS and web.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() {
  echo "publish_packages.sh: $*" >&2
  exit 1
}

usage() {
  sed -n '5,6p' "${BASH_SOURCE[0]}" | sed 's/^# *//' >&2
  exit 2
}

listed() {
  curl -fsS -o /dev/null "https://pub.dev/api/packages/$1/versions/$2" 2> /dev/null
}

# Waits until pub.dev lists package $1 at version $2, for up to $3 seconds.
wait_listed() {
  local deadline=$((SECONDS + $3))
  until listed "$1" "$2"; do
    ((SECONDS < deadline)) || return 1
    sleep 15
  done
}

dry_run() {
  local package="$1" dir="$repo_root/packages/$1" log
  log="$(mktemp)"
  (cd "$dir" && flutter pub publish --dry-run) > "$log" 2>&1 || true
  cat "$log"
  grep -q '^Package has 0 warnings\.' "$log" \
    || fail "the dry run of $package reports warnings or errors"
  if [[ "$package" == mapigrade ]]; then
    local backend
    for backend in webgpu webgl; do
      # The dry run prints the file list as a tree drawn with box characters.
      grep -q "── $backend\$" "$log" \
        || fail "the archive of mapigrade has no assets/web/$backend/; run scripts/fetch_web_ffi.sh"
    done
  fi
  rm "$log"
}

pana() {
  local package="$1" report points
  report="$(mktemp)"
  dart pub global run pana --no-warning --json "$repo_root/packages/$package" > "$report"
  points="$(python3 -c 'import json,sys; s=json.load(open(sys.argv[1]))["scores"]; print(s["grantedPoints"], s["maxPoints"])' "$report")"
  echo "pana: $package has ${points% *} of ${points#* } points"
  if [[ "${points% *}" != "${points#* }" ]]; then
    python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("report", {}).get("sections", ""))' "$report" || true
    fail "pana grants $package ${points% *} of ${points#* } points"
  fi
  rm "$report"
}

# pub.dev's automated publishing: a GitHub OIDC token with the audience
# https://pub.dev, which the job's environment pub.dev authorizes.
upload() {
  local package="$1" token
  [[ -n "${ACTIONS_ID_TOKEN_REQUEST_URL:-}" ]] || fail "no OIDC token; upload runs only in the publish workflow"
  token="$(curl -fsS -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
    "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=https://pub.dev" \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["value"])')"
  echo "::add-mask::$token"
  PUB_TOKEN="$token" flutter pub token add https://pub.dev --env-var PUB_TOKEN
  local status=0
  (cd "$repo_root/packages/$package" && PUB_TOKEN="$token" flutter pub publish --force) || status=$?
  # The saved token makes every later pub command, such as the next package's
  # dry run, fail without PUB_TOKEN.
  flutter pub token remove https://pub.dev
  return "$status"
}

package() {
  local package="$1" version="$2" mode="$3"
  [[ "$package" == mapigrade || "$package" == flutter_mapigrade ]] || usage
  [[ "$mode" == check || "$mode" == upload ]] || usage
  local pubspec_version
  pubspec_version="$(sed -n 's/^version: //p' "$repo_root/packages/$package/pubspec.yaml")"
  [[ "$pubspec_version" == "$version" ]] || fail "$package has version $pubspec_version, not $version"
  if [[ "$mode" == upload ]] && listed "$package" "$version"; then
    echo "pub.dev lists $package $version; skipping its upload."
    return 0
  fi
  if [[ "$package" == flutter_mapigrade ]]; then
    if [[ "$mode" == check ]]; then
      listed mapigrade "$version" || {
        echo "pub.dev doesn't list mapigrade $version, which flutter_mapigrade needs; skipping its checks."
        return 0
      }
    else
      wait_listed mapigrade "$version" 600 || fail "pub.dev didn't list mapigrade $version within 10 minutes"
    fi
  fi
  dry_run "$package"
  pana "$package"
  if [[ "$mode" == upload ]]; then
    upload "$package"
  fi
}

platforms() {
  local version="$1" package deadline=$((SECONDS + 1800)) missing
  for package in mapigrade flutter_mapigrade; do
    listed "$package" "$version" || fail "pub.dev doesn't list $package $version"
  done
  while :; do
    missing=""
    for package in mapigrade flutter_mapigrade; do
      local tags
      tags="$(curl -fsS "https://pub.dev/api/packages/$package/versions/$version/score" \
        | python3 -c 'import json,sys; d=json.load(sys.stdin); print(" ".join(d.get("tags", [])))')" || tags=""
      local platform
      for platform in android ios macos web; do
        [[ " $tags " == *" platform:$platform "* ]] || missing+=" $package:$platform"
      done
    done
    [[ -z "$missing" ]] && break
    ((SECONDS < deadline)) || fail "pub.dev's tags lack:$missing"
    sleep 60
  done
  echo "pub.dev lists both packages at $version with Android, iOS, macOS and web."
}

[[ $# -ge 1 ]] || usage
case "$1" in
  package) [[ $# -eq 4 ]] || usage; package "$2" "$3" "$4" ;;
  platforms) [[ $# -eq 2 ]] || usage; platforms "$2" ;;
  *) usage ;;
esac
