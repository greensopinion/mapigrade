#!/usr/bin/env python3
"""Copies the browser binding of an unpacked @maplibre/native-ffi package into
a directory (design D481 of the adopt-ffi-0-202612-3 change).

    unpack_npm_binding.py <package directory> <output directory>

It copies dist/browser.mjs and the modules that it imports, directly or
indirectly, with the extension .js, because some web servers have no
JavaScript media type for .mjs. browser.mjs becomes binding.js. The relative
imports in the copies name the renamed files. It fails when a module imports
something that isn't a relative path within dist/.
"""
import os
import posixpath
import re
import sys

ENTRY = "browser.mjs"

# The specifiers of static imports and re-exports, and of dynamic imports of a
# string. A dynamic import of an expression, such as the URL of the wasm
# module, has no specifier to rename.
IMPORT = re.compile(
    r"""(?P<before>
        ^[ \t]*(?:import|export)\b[^;'"]*?\bfrom\s*
      | ^[ \t]*import\s*
      | \bimport\(\s*(?:/\*.*?\*/\s*)*
    )(?P<quote>['"])(?P<specifier>[^'"\n]+)(?P=quote)""",
    re.X | re.M | re.S)


def output_name(module):
    return "binding.js" if module == ENTRY else posixpath.splitext(module)[0] + ".js"


def main():
    package, output = sys.argv[1:]
    dist = os.path.join(package, "dist")
    pending, texts = [ENTRY], {}
    while pending:
        module = pending.pop()
        if module in texts:
            continue
        with open(os.path.join(dist, module), encoding="utf-8") as file:
            text = file.read()

        def rename(match, module=module):
            specifier = match["specifier"]
            directory = posixpath.dirname(module)
            target = posixpath.normpath(posixpath.join(directory, specifier))
            if not specifier.startswith(("./", "../")) or target.startswith("../"):
                sys.exit(f"dist/{module} imports {specifier!r}, which isn't a relative path in dist/")
            pending.append(target)
            renamed = posixpath.relpath(output_name(target), directory or ".")
            if not renamed.startswith("../"):
                renamed = "./" + renamed
            return match["before"] + match["quote"] + renamed + match["quote"]

        texts[module] = IMPORT.sub(rename, text)

    for module, text in texts.items():
        path = os.path.join(output, output_name(module))
        if os.path.exists(path):
            sys.exit(f"dist/{module} and another module both become {output_name(module)}")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as file:
            file.write(text)


if __name__ == "__main__":
    main()
