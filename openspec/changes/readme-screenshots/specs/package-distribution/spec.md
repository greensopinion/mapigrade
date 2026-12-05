## ADDED Requirements

### Requirement: Package screenshots
Each of `mapigrade` and `flutter_mapigrade` SHALL contain its three README screenshots in `screenshots/`, and its `pubspec.yaml` SHALL list them under `screenshots`, each with a description of what the image shows, so that pub.dev shows them on the package page.

#### Scenario: Publish check
- **WHEN** `dart pub publish --dry-run` runs in either package
- **THEN** it reports no problem with the screenshots, and the archive contains the three files that the pubspec lists
