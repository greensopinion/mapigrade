## MODIFIED Requirements

### Requirement: Notices on web
On web, an application that depends on `mapigrade` SHALL list, in Flutter's license registry, one license entry for each notice file of the package's browser modules, without calling any code of either package. The notice files of the browser modules are the files in the `licenses/` directories of the pinned hosted build's browser archives or, with a release pin, of the release's npm packages `@maplibre/native-ffi-runtime-webgpu` and `@maplibre/native-ffi-runtime-webgl`. The package SHALL contain one copy of each: the file as it is when only one archive or npm package has it or both have the same bytes, and the merge of the two versions, as the requirement "Notices equal to the FFI build" defines it, when they differ. Each entry SHALL contain the text of the package's copy, and SHALL name the component that the file covers, or the notice file's name when the package doesn't know the component. The package SHALL NOT read the notice files before an application reads the license registry. The script that unpacks the browser modules SHALL fail and name the file when its versions don't merge. With no browser modules in the package, the application SHALL list no entry for the FFI on web.

#### Scenario: License page on web
- **WHEN** an application that depends on `mapigrade` and contains no code that refers to licenses opens `showLicensePage` on web
- **THEN** the page lists one entry for each notice file of the browser modules, once, and each entry shows the text of its notice file

#### Scenario: Backends with different notices
- **WHEN** the `rust.md` of the WebGPU archive or npm package lists crates that the WebGL2 one's doesn't
- **THEN** the package's copy of `rust.md` lists the crates of both, and the license page on web shows that copy once

#### Scenario: Notices that don't merge
- **WHEN** the two browser archives or npm packages have versions of a notice file that don't merge
- **THEN** the script that unpacks them fails, names the file, and leaves the package's browser modules unchanged
