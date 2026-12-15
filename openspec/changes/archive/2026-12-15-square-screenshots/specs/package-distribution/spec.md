# Spec Delta

## MODIFIED Requirements

### Requirement: Package screenshots
Each of `mapigrade` and `flutter_mapigrade` SHALL contain its README screenshots in `screenshots/`, and its `pubspec.yaml` SHALL list each of them under `screenshots`, each with a description of what the image shows, so that pub.dev shows them on the package page. The screenshots SHALL be square, so that the thumbnail that pub.dev makes from the first one shows the whole image. `mapigrade`'s pubspec SHALL list `globe.jpg` first.

#### Scenario: Publish check
- **WHEN** `dart pub publish --dry-run` runs in either package
- **THEN** it reports no problem with the screenshots, and the archive contains the files that the pubspec lists: four for `mapigrade` and three for `flutter_mapigrade`

#### Scenario: Thumbnail
- **WHEN** pub.dev shows the package's thumbnail
- **THEN** the thumbnail shows the whole first screenshot without empty bars, and for `mapigrade` the first screenshot is the globe
