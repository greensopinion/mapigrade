#!/usr/bin/env python3
"""Checks that an APK's classes have the methods that mapigrade's native
library and its Kotlin classes agree on by name (design D404 of the
fix-android-jni-keep-rules change). consumer_build.sh runs it on the release
APK, which R8 has shrunk.

  check_jni_methods.py <map_texture_android.cpp> <dexdump-output>

<dexdump-output> is the output of `dexdump` for every classes*.dex of the APK.
The script reads from the native source:

- the methods that the native library looks up: the entries between the lines
  that contain JNI-LOOKUPS-BEGIN and JNI-LOOKUPS-END, each `{&variable, "name",
  "signature"}` on one line, and the class in `kMapSurfaceClass[] = "..."`;
- the `external` functions that the native library implements: the functions
  named `Java_<class>_<method>`.

It exits with 1 and names each method that the APK's classes lack, and exits
with 2 if it can't read the lookups or the functions from the source.
"""

import re
import sys

BEGIN = "JNI-LOOKUPS-BEGIN"
END = "JNI-LOOKUPS-END"
CLASS = re.compile(r'kMapSurfaceClass\[\]\s*=\s*"([^"]+)"')
ENTRY = re.compile(r'\{\s*&\w+,\s*"([^"]+)",\s*"([^"]+)"\s*\}')
EXTERNAL = re.compile(r"\bJava_(\w+)\(")
DEX_OWNER = re.compile(r"^\s+#\d+\s+: \(in L([^;]+);\)$")
DEX_NAME = re.compile(r"^\s+name\s+: '([^']+)'$")
DEX_TYPE = re.compile(r"^\s+type\s+: '(\([^']*)'$")


def source_error(message):
    print(f"check_jni_methods: {message}", file=sys.stderr)
    sys.exit(2)


def read_lookups(source):
    """The (class, name, signature) of each lookup in the marked block."""
    lines = source.splitlines()
    begins = [i for i, line in enumerate(lines) if BEGIN in line]
    ends = [i for i, line in enumerate(lines) if END in line]
    if len(begins) != 1 or len(ends) != 1 or ends[0] < begins[0]:
        source_error(f"the source doesn't have one {BEGIN} line before one {END} line")
    block = lines[begins[0] + 1 : ends[0]]
    classes = CLASS.findall("\n".join(block))
    if len(classes) != 1:
        source_error("the marked block doesn't state kMapSurfaceClass once")
    lookups = []
    for line in block:
        entries = ENTRY.findall(line)
        # A line that stores a method id and isn't a whole entry would be
        # skipped without this.
        if line.count("&") != len(entries):
            source_error(f"can't read the lookup in the line: {line.strip()}")
        lookups += [(classes[0], name, signature) for name, signature in entries]
    if not lookups:
        source_error("the marked block has no lookup")
    return lookups


def read_externals(source):
    """The (class, name) of each Java_<class>_<method> function."""
    externals = []
    for mangled in EXTERNAL.findall(source):
        # JNI writes `_1` for an underscore in a name and `_` between names.
        parts = [part.replace("\0", "_") for part in mangled.replace("_1", "\0").split("_")]
        externals.append(("/".join(parts[:-1]), parts[-1]))
    if not externals:
        source_error("the source has no Java_ function")
    return externals


def read_dex_methods(dump):
    """The (class, name, signature) of each method in the dexdump output."""
    methods = set()
    owner = name = None
    for line in dump.splitlines():
        if match := DEX_OWNER.match(line):
            owner, name = match.group(1), None
        elif match := DEX_NAME.match(line):
            name = match.group(1)
        elif (match := DEX_TYPE.match(line)) and owner and name:
            methods.add((owner, name, match.group(1)))
            name = None
    return methods


def main():
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        sys.exit(2)
    source = open(sys.argv[1], encoding="utf-8").read()
    dump = open(sys.argv[2], encoding="utf-8", errors="replace").read()
    lookups = read_lookups(source)
    externals = read_externals(source)
    methods = read_dex_methods(dump)
    named = {(owner, name) for owner, name, _ in methods}
    missing = [
        f"{owner}.{name}{signature}, which the native library looks up"
        for owner, name, signature in lookups
        if (owner, name, signature) not in methods
    ] + [
        f"{owner}.{name}, which the native library implements"
        for owner, name in externals
        if (owner, name) not in named
    ]
    for method in missing:
        print(f"The APK's classes don't have {method}", file=sys.stderr)
    if missing:
        sys.exit(1)
    print(
        f"The APK's classes have the {len(lookups)} methods that the native library "
        f"looks up and the {len(externals)} external functions that it implements"
    )


if __name__ == "__main__":
    main()
