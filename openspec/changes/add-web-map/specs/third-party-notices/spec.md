## ADDED Requirements

### Requirement: Notices on web
On web, an application that depends on `mapigrade` SHALL list, in Flutter's license registry, one license entry for each notice file in the `licenses/` directory of the package's browser modules, without calling any code of either package. Each entry SHALL contain the text of the notice file, and SHALL name the component that the file covers, or the notice file's name when the package doesn't know the component. The package SHALL NOT read the notice files before an application reads the license registry. The script that unpacks the browser modules SHALL fail and name the file when the two backends' `licenses/` directories differ. With no browser modules in the package, the application SHALL list no entry for the FFI on web.

#### Scenario: License page on web
- **WHEN** an application that depends on `mapigrade` with a hosted pin and contains no code that refers to licenses opens `showLicensePage` on web
- **THEN** the page lists one entry for each notice file of the browser modules, once, and each entry shows the text of its notice file

#### Scenario: Backends with different notices
- **WHEN** the browser archives of the pinned hosted build have `licenses/` directories that differ
- **THEN** the script that unpacks them fails and names the file
