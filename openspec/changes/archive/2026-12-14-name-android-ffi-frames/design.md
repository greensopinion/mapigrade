## Context

See proposal.md for the motivation. The current state:

- The FFI's build strips the Android library while Cargo links it: `cmake/mln_ffi_mln_rs.cmake` passes `-C strip=symbols` for ELF targets. No later step sees an unstripped library, so neither `package-native` nor `build_hosted_ffi.sh` has one to keep.
- The library has no GNU build ID. It has `.eh_frame_hdr` and `.eh_frame`, which state the start and size of each function.
- Each package `maplibre-native-c-android-arm64.tar.gz` contains the library and the static archive `lib/libmaplibre-native-c.a`. The archive has one relocatable object, made from Cargo's static library with `ld -r`, and the object keeps the names of its local functions.
- The library in the runtime AAR on Maven Central is the same file as the one in the release's package (v0.202612.3, equal SHA-256). The library in Gradle's `merged_native_libs` directory is the same file too: the one that the Epic Ride Weather app saved for its build 2632 equals the one in `maplibre-native-ffi-6d1a5ed-2`. Gradle strips the library again for the APK. That file has another section name table and another section header table offset, and otherwise the same loaded segments.

We tested the matching of D498 with a Python prototype on 2026-12-13:

| Library | Static archive | Functions named | Share of the code |
|---|---|---|---|
| `maplibre-native-ffi-6d1a5ed-2` | same package | 16,848 of 18,348 | 98.06% |
| v0.202612.3 | same package | 14,680 of 15,899 | 98.44% |
| v0.202612.3 | `maplibre-native-ffi-6d1a5ed-2` | 6,806 of 15,899 | 28.86% |

In the first two rows, no exported function got a wrong name: 198 of 210 and 131 of 135 got their exported name, and the others got none. In the crash of build 2632, all 8 frames without a name got one, and the functions call each other in the order of the stack. The prototype took 3 s.

## Goals / Non-Goals

**Goals:**

- One command for both kinds of pin, for new and for existing application versions.
- No wrong names: a missing name is better than a wrong one in a crash analysis.

**Non-Goals:**

- A change to the FFI's build. An upstream package with the unstripped library would give every name; the command would then be unnecessary for later releases.
- A file for the upload to Play Console. We haven't tested whether Play Console accepts the named copy.

## Decisions

### D497: Take the names from the static archive

The command matches the stripped library with the static archive of the same package.

Alternatives:

- *Keep the unstripped library in hosted builds.* It needs a change to the FFI's link step in our fork, doesn't cover release pins, and doesn't cover builds that exist already.
- *Build the release's commit again without stripping.* It takes a full build for each release. The result is usable only if the compiler and linker give the same code as the release's CI, which we haven't tested.

### D498: Match by code, then by order

1. Read the start and size of each function of the library from `.eh_frame_hdr` and `.eh_frame`.
2. For each function symbol of the archive's object, compare its code with the library's functions of the same size. Ignore each 4-byte instruction that has a relocation in the object, because the linker writes the final address there, and can change the instruction.
3. A function whose code matches one function of the archive only is an *anchor*. The linker keeps the order of the functions: 12,442 of 12,445 anchors were in the same order in the library and in the object. Use the longest sequence of anchors in the same order, and leave out the other anchors as positions. They keep their names.
4. For each function with several matches, keep the matches between the nearest anchors before and after it. Name it if all that remain have the same name.
5. Give the exported functions their names from `.dynsym`.

A function without a single name gets the symbol `unknown_<address>`. Symbolizers otherwise return the name of the nearest symbol before the address, which would be wrong.

The command fails when the named share is less than 95% of the code. The measurements give 98% for the same build and 29% for another.

### D499: A copy of the library with a symbol table

The command appends `.symtab`, `.strtab`, a new section name table and a new section header table to a copy of the library, and updates the ELF header. It moves no existing byte, so the addresses stay correct. The first loaded segment contains the ELF header, so its reference to the section header table differs from the library's. Each symbol has the size of its function.

The result replaces the stripped library in an application's symbol store, and needs no new tool for symbolizing. The names are the mangled Rust names; `llvm-symbolizer` demangles them.

Alternatives: a text file with addresses and names, which needs a tool of its own; `llvm-objcopy --add-symbol`, which the prototype used, needs the NDK and writes symbols without sizes.

### D500: An executable of the package

The command is `packages/mapigrade/bin/android_symbols.dart`, with its implementation in `bin/symbols/`, so that `lib/` contains only code for applications. It finds the package's own `maplibre_ffi.lock` with `Isolate.resolvePackageUri`, so it uses the pin that the application was built with. It imports no Flutter library, because `dart run` can't load one. A test in a scratch application showed that `dart run` runs the package's build hook and then the command, without an error.

A script in `scripts/` would not be in the published package, so an application's release script couldn't call it.

The implementation uses `dart:io` for the download and for gzip, and has its own readers for tar, `ar` and ELF, limited to what these files need. No dependency is added, because every application would resolve it.

### D501: The library identifies the build

The command compares the loaded segments of the application's library with those of the library in the package, address by address and byte by byte, before it matches. It ignores the ELF header's reference to the section header table (offset, count and name table index), because Gradle changes it when it strips the library for the APK. So the command accepts the library from `merged_native_libs` and the one from an APK. This shows that the static archive belongs to the application's build. It covers release pins too, for which the lock has no checksum of the Android packages. For a hosted pin, the command also checks the package against `MAPLIBRE_FFI_ANDROID_CHECKSUMS`.

The package's URL is `<MAPLIBRE_FFI_ASSETS_URL>/maplibre-native-c-android-arm64.tar.gz` for both kinds of pin.

## Risks / Trade-offs

- [The FFI changes how it makes the static archive, for example by stripping it or with separate link-time optimization for each library] → The command fails with the share that matched. We run it after each pin switch, so we find out before a release of `mapigrade`.
- [An application's build changes the library, so it differs from the package] → The command refuses it when the loaded segments differ. Gradle's own stripping doesn't change them in the build that we checked.
- [About 2% of the code stays without a name] → These are mostly small functions with the same code. The unknown symbol states this, and the frames around it keep their names.
- [A function exists in the library and not in the archive, and has the same code as another function in the archive] → It could get a wrong name. The order check limits this to functions between the same two anchors, and no exported function got a wrong name.
- [GitHub isn't reachable during an application's release build] → The command fails with the URL. The developer can run it later, because it needs only the saved library.

## Migration Plan

None for applications. After the release of `mapigrade` with this change, the Epic Ride Weather app can call the command in `build-release.sh`, and correct that script's comment, which says that all the saved libraries are unstripped.
