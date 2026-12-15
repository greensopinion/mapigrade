#!/usr/bin/env python3
"""The parts of a release that need no network (design D540 of the
automate-releases change): the version, the CHANGELOG step and the BREAKING
entries. scripts/release.sh calls it.

  release_plan.py version <current> [--minor] [--prerelease]
  release_plan.py breaking <repo root> <version>
  release_plan.py changelog <repo root> <version>

`breaking` prints the BREAKING entries under `## Unreleased` and exits with 3
when the version needs the maintainer's confirmation (design D545).
`changelog` exits with 4 when neither CHANGELOG has an entry under
`## Unreleased`.
"""

import re
import sys
from pathlib import Path

PACKAGES = ("mapigrade", "flutter_mapigrade")
UNRELEASED = "## Unreleased"
_VERSION = re.compile(r"^(\d+)\.(\d+)\.(\d+)(?:-(.+))?$")
_BETA = re.compile(r"^beta\.(\d+)$")


class PlanError(Exception):
    pass


def _parse(version):
    match = _VERSION.match(version)
    if not match:
        raise PlanError(f"{version} isn't a version such as 1.0.3 or 1.1.0-beta.1")
    major, minor, patch, pre = match.groups()
    return int(major), int(minor), int(patch), pre


def next_version(current, minor=False, prerelease=False):
    """The version after [current], as pub_semver's nextPatch and nextMinor
    compute it, with `-beta.<n>` for a prerelease (design D544)."""
    major, mnr, patch, pre = _parse(current)
    if minor:
        base = (major, mnr, 0) if pre and patch == 0 else (major, mnr + 1, 0)
    else:
        base = (major, mnr, patch) if pre else (major, mnr, patch + 1)
    stable = "%d.%d.%d" % base
    if not prerelease:
        return stable
    beta = 1
    if pre and (major, mnr, patch) == base:
        match = _BETA.match(pre)
        if match:
            beta = int(match.group(1)) + 1
    return f"{stable}-beta.{beta}"


def _changelog(root, package):
    return Path(root) / "packages" / package / "CHANGELOG.md"


def unreleased_entries(text):
    """The non-empty lines under `## Unreleased`, or [] without that heading."""
    lines = text.splitlines()
    if UNRELEASED not in lines:
        return []
    entries = []
    for line in lines[lines.index(UNRELEASED) + 1 :]:
        if line.startswith("## "):
            break
        if line.strip():
            entries.append(line)
    return entries


def last_stable(text):
    """The newest version heading without a prerelease suffix, or None."""
    for line in text.splitlines():
        match = re.match(r"^## (\d+\.\d+\.\d+)\s*$", line)
        if match:
            return match.group(1)
    return None


def breaking_entries(root):
    found = []
    for package in PACKAGES:
        for line in unreleased_entries(_changelog(root, package).read_text()):
            if "**BREAKING**" in line:
                found.append(f"{package}: {line.strip()}")
    return found


def needs_confirmation(root, version):
    """Whether [version] has BREAKING entries but raises neither the major nor
    the minor version of the last stable version (design D545)."""
    if not breaking_entries(root):
        return False
    stable = last_stable(_changelog(root, "mapigrade").read_text())
    if stable is None:
        return False
    major, minor, _, _ = _parse(version)
    s_major, s_minor, _, _ = _parse(stable)
    return (major, minor) <= (s_major, s_minor)


def apply_changelog(root, version):
    """Renames `## Unreleased` to the version in both CHANGELOGs, and gives a
    package without entries the "No changes" entry (design D546)."""
    texts = {p: _changelog(root, p).read_text() for p in PACKAGES}
    entries = {p: unreleased_entries(t) for p, t in texts.items()}
    if not any(entries.values()):
        raise PlanError("neither CHANGELOG has an entry under ## Unreleased")
    for package, text in texts.items():
        heading = f"## {version}"
        if entries[package]:
            new = re.sub(r"^## Unreleased$", heading, text, count=1, flags=re.M)
        else:
            (other,) = [p for p in PACKAGES if p != package]
            body = f"{heading}\n\n- No changes; released with `{other}` {version}.\n"
            lines = text.splitlines(keepends=True)
            if UNRELEASED + "\n" in lines:
                start = lines.index(UNRELEASED + "\n")
                end = start + 1
                while end < len(lines) and not lines[end].startswith("## "):
                    end += 1
                new = "".join(lines[:start]) + body + "\n" + "".join(lines[end:])
            else:
                new = body + "\n" + text
        _changelog(root, package).write_text(new)


def main(argv):
    try:
        if argv[:1] == ["version"] and len(argv) >= 2:
            options = set(argv[2:])
            unknown = options - {"--minor", "--prerelease"}
            if unknown:
                raise PlanError(f"unknown option {sorted(unknown)[0]}")
            print(
                next_version(
                    argv[1],
                    minor="--minor" in options,
                    prerelease="--prerelease" in options,
                )
            )
            return 0
        if argv[:1] == ["breaking"] and len(argv) == 3:
            for entry in breaking_entries(argv[1]):
                print(entry)
            return 3 if needs_confirmation(argv[1], argv[2]) else 0
        if argv[:1] == ["changelog"] and len(argv) == 3:
            try:
                apply_changelog(argv[1], argv[2])
            except PlanError as error:
                print(error, file=sys.stderr)
                return 4
            return 0
    except PlanError as error:
        print(error, file=sys.stderr)
        return 2
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
