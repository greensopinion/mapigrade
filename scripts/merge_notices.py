"""Merges the versions of one MapLibre Native FFI notice file that presets of
one platform family have, such as the rust.md of android-arm64 and android-x64
(design D278 of the hosted-ffi-builds change).

    python3 -I scripts/merge_notices.py <preset>=<file> <preset>=<file> ...

A version consists of a preamble, the text before its first line that starts
with "## ", and sections. A section is a heading line that starts with "## ",
a line that starts with "Used by: " and lists components separated by ", ",
and the rest of its lines, the license text. Cargo resolves the crates per
target, so the versions of rust.md list other crates for some licenses, and
some license texts only on some targets.

The merge has the preamble and every section of every version: the sections of
the first version in its order, then each section that only a later version
has, in that version's order. Sections are the same when their headings and
license texts are, and when they are the same occurrence of that heading and
license text in their versions: upstream can list a license text in separate
sections for separate components. A section's "Used by: " line lists the union of the
components that the versions list for it, sorted, as upstream sorts them. It
prints the merge to standard output.

The script exits with status 1, and names the file and the preset, when the
versions' preambles differ or a version isn't made of such sections.
"""

import sys

USED_BY = "Used by: "


def parse(preset, path):
    # newline="" keeps the CRLF line ends that some license texts have.
    lines = open(path, encoding="utf-8", newline="").read().splitlines(keepends=True)
    starts = [i for i, line in enumerate(lines) if line.startswith("## ")]
    if not starts:
        fail(f"{path} of {preset} has no section")
    preamble = "".join(lines[: starts[0]])
    sections = []
    seen = {}
    for start, end in zip(starts, starts[1:] + [len(lines)]):
        body = lines[start + 1 : end]
        used_by = [i for i, line in enumerate(body) if line.startswith(USED_BY)]
        if len(used_by) != 1:
            fail(
                f"{path} of {preset}: the section {lines[start].strip()!r} "
                f"has {len(used_by)} lines that start with {USED_BY.strip()!r}, not one"
            )
        line = body[used_by[0]]
        components = line[len(USED_BY) :].rstrip("\n").split(", ")
        license_text = "".join(body[: used_by[0]] + body[used_by[0] + 1 :])
        identity = (lines[start], used_by[0], license_text)
        seen[identity] = seen.get(identity, 0) + 1
        key = (*identity, seen[identity])
        sections.append((key, components))
    return preamble, sections


def fail(message):
    print(f"merge_notices.py: {message}", file=sys.stderr)
    sys.exit(1)


def main(arguments):
    if len(arguments) < 2 or any("=" not in argument for argument in arguments):
        fail("usage: merge_notices.py <preset>=<file> <preset>=<file> ...")
    versions = []
    for argument in arguments:
        preset, path = argument.split("=", 1)
        versions.append((preset, path, *parse(preset, path)))

    first_preset, first_path, preamble, _ = versions[0]
    for preset, path, other_preamble, _ in versions[1:]:
        if other_preamble != preamble:
            fail(f"{path} of {preset} has another preamble than {first_path} of {first_preset}")

    order = []
    components = {}
    for _, _, _, sections in versions:
        for key, listed in sections:
            if key not in components:
                order.append(key)
                components[key] = set()
            components[key].update(listed)

    out = [preamble]
    for key in order:
        heading, used_by_index, license_text, _ = key
        body = license_text.splitlines(keepends=True)
        body.insert(used_by_index, USED_BY + ", ".join(sorted(components[key])) + "\n")
        out.append(heading)
        out.extend(body)
    sys.stdout.buffer.write("".join(out).encode("utf-8"))
    sys.stdout.flush()


if __name__ == "__main__":
    main(sys.argv[1:])
