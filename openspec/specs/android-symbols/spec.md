# android-symbols Specification

## Purpose

Lets developers of applications that use `mapigrade` name the MapLibre Native FFI functions in Android crash reports, although the FFI library that applications contain is stripped.

## Requirements

### Requirement: Named copy of the Android library
`mapigrade` SHALL have a command, run with `dart run mapigrade:android_symbols` in an application that depends on the package, that writes a *named copy* of the FFI library `libmaplibre-native-c.so` for `arm64-v8a`. `--library` SHALL name the application's library, and `--output` the file to write.

The named copy SHALL contain the code of the library at unchanged addresses, and a symbol table, so that a symbolizer given an address from a crash report returns the name of the function at that address. The command SHALL NOT change the file that `--library` names.

The command SHALL print how many of the library's functions it named and which share of the code they have.

The command SHALL need only the Dart SDK, and not the Android NDK.

#### Scenario: Crash report of an application
- **WHEN** a developer runs the command for the `arm64-v8a` library of hosted build `maplibre-native-ffi-6d1a5ed-2`, and passes the address `0xa6e3d8` and the named copy to `llvm-symbolizer`
- **THEN** it returns `<mln_gl::borrowed_target::HostSurfaceTarget as mln_gfx::frame::FrameTarget>::end_frame`

#### Scenario: Same code
- **WHEN** the command has written a named copy
- **THEN** the loaded segments of the named copy have the same addresses as those of the library, and the same bytes apart from the ELF header's reference to the section header table

### Requirement: Both kinds of pin
The command SHALL get the names from the package of the FFI build that the application's version of `mapigrade` pins, for a hosted pin and for a release pin. With `--archive`, it SHALL get them from the given FFI package instead, and make no network request.

#### Scenario: Release pin
- **WHEN** `mapigrade` pins an upstream FFI release, and a developer runs the command for the library that the application's build took from Maven Central
- **THEN** the command writes the named copy with the names from that release's package

#### Scenario: Earlier application version
- **WHEN** a developer runs the command with the library of an earlier application version and `--archive` with the package of the FFI build that this version contained
- **THEN** the command writes the named copy, whichever build the current version of `mapigrade` pins

### Requirement: No wrong names
The command SHALL name a function only when the compiled code and the order of the functions identify it. It SHALL give every other function a symbol that states that its name is unknown, so that a symbolizer doesn't return the name of a neighboring function.

#### Scenario: Functions with the same code
- **WHEN** several functions have the same code, and their order doesn't show which one is at an address
- **THEN** a symbolizer given that address and the named copy returns a name that states that the function is unknown

#### Scenario: Exported functions
- **WHEN** the command has written a named copy
- **THEN** each function that the library exports has its exported name

### Requirement: Failures of the command
The command SHALL fail, write no output file, and exit with a status other than 0 when:

- an argument is missing or unknown, or a file can't be read or written; the message names the argument or the file;
- the library isn't an `arm64-v8a` library; the message names its architecture;
- the loaded segments of the library differ from those of the library in the package, apart from the ELF header's reference to the section header table; the message names the FFI build, and states that an application version with another pin needs `--archive`;
- a hosted pin's package doesn't match the checksum in the lock;
- the package can't be downloaded; the message has its URL;
- the package has no static archive, or its functions don't match at least 95% of the library's code.

#### Scenario: Library of another FFI build
- **WHEN** a developer runs the command without `--archive` for the library of an application version whose `mapigrade` had another pin
- **THEN** the command fails, names the pinned FFI build and `--archive`, and writes no file

#### Scenario: Library from an APK
- **WHEN** a developer runs the command for the library in an APK, which the application's build stripped again
- **THEN** the command writes the named copy

#### Scenario: Another architecture
- **WHEN** `--library` names the `x86_64` library
- **THEN** the command fails, states that it supports `arm64-v8a` only, and writes no file

#### Scenario: Static archive of another build
- **WHEN** the functions in the package's static archive match less than 95% of the library's code
- **THEN** the command fails, states the share that matched, and writes no file
