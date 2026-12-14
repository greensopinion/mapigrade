## 1. Reading and matching

- [x] 1.1 Create a branch from `origin/main`; verify that `git log origin/main..HEAD` is empty before the first commit
- [x] 1.2 Add readers for tar, `ar` and 64-bit little-endian ELF in `packages/mapigrade/bin/symbols/` (D500): sections, symbols with extended section indexes, relocations, and the functions of `.eh_frame_hdr` and `.eh_frame`; verify with unit tests on small files built in the tests, including truncated files, which fail with a message
- [x] 1.3 Add the matching of D498; verify with unit tests for a single match, an instruction with a relocation, functions with the same code that the order identifies and that it doesn't, an anchor out of order, and an exported function
- [x] 1.4 Verify that no file that `lib/mapigrade.dart` reaches imports `bin/symbols/`, and that `test/web_imports_test.dart` passes

## 2. Output

- [x] 2.1 Write the named copy (D499); verify with a unit test that the loaded segments are equal apart from the ELF header's reference to the section header table, that each symbol has its function's address and size, and that a function without a single name has the symbol `unknown_<address>`
- [x] 2.2 Verify with the NDK that `llvm-readelf -S -s` reads a named copy without a warning, and that `llvm-symbolizer` names an address inside a named function, and returns `unknown_<address>` inside an unknown one

## 3. Command

- [x] 3.1 Add `packages/mapigrade/bin/android_symbols.dart` with `--library`, `--output`, `--archive` and `--help`; verify with tests that each failure in the spec's requirement "Failures of the command" gives its message, a status other than 0 and no output file
- [x] 3.2 Get the package of the pinned build from the lock, and check it (D501); verify with a local HTTP server: a hosted pin, a release pin, a wrong checksum, a missing file and a library of another build
- [x] 3.3 Run the command in an application with a hosted dependency on `mapigrade` from a local `pub publish` archive; verify that it finds the lock, and that `flutter pub publish --dry-run` lists the executable

## 4. Check with real builds

- [x] 4.1 Run the command for `maplibre-native-ffi-6d1a5ed-2`; verify that at least 98% of the code is named, that every export has its name, and that `llvm-symbolizer` gives the function names of `0xa6e3d8`, `0xabbdf4`, `0xaadecc`, `0xaad3b4`, `0xaacf88`, `0xaab334`, `0xb2b980` and `0xaa14f4`, in this order: `HostSurfaceTarget::end_frame`, `BackendGfx::render`, `Worker::render`, `Worker::evaluate`, `Worker::run_queued`, `Worker::pump`, the closure that `Worker::on_update` posts, and `Queue::run_once_by`
- [x] 4.2 Run the command with `--archive` for upstream release v0.202612.3 and the library of its runtime AAR from Maven Central; verify that at least 98% of the code is named
- [x] 4.3 Run the command for the library of v0.202612.3 with the package of `maplibre-native-ffi-6d1a5ed-2`; verify that it fails because the libraries differ. Run the matching alone on the same files; verify that the share is below 95%

## 5. Documents

- [x] 5.1 Add a section on Android crash reports to `packages/mapigrade/README.md`: the command, where Gradle writes the library (`build/app/intermediates/merged_native_libs/release/mergeReleaseNativeLibs/out/lib/arm64-v8a/`), an example with `llvm-symbolizer`, and the limits (`arm64-v8a`, no line numbers); verify each command in it by running it
- [x] 5.2 Describe the command, its use with `--archive`, and how the matching works in `docs/ffi-builds.md`, and add a run of the command to "Switch the pin" and to "After a switch" in `.claude/skills/maplibre-ffi-pin/SKILL.md`; verify that both say to stop when the command fails
- [x] 5.3 Add an entry for the command under `## Unreleased` in `packages/mapigrade/CHANGELOG.md`; verify it against the changelog rule

## 6. Finish

- [x] 6.1 Run `flutter analyze` and `flutter test` in `packages/mapigrade`, and `openspec validate name-android-ffi-frames --strict`; verify that all pass
- [x] 6.2 Ask the user before pushing and opening a pull request; verify that every CI workflow passes
  - 2026-12-13: PR #99, and PR #100, which moved the implementation to `bin/symbols/`, were merged to main. Every check passed on both.
