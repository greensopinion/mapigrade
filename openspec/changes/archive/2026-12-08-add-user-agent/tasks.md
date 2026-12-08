## 1. User-Agent in header rules

- [x] 1.1 In `packages/mapigrade/test/http_header_rule_test.dart`, add tests that `HttpHeaderRule` accepts `User-Agent` in any letter case and still rejects every other managed name; verify that the `User-Agent` test fails before the change
- [x] 1.2 Remove `user-agent` from the managed names of `HttpHeaderRule` and update its doc comment: `User-Agent` replaces the default for the requests the rule matches, and a request after a redirect to another origin gets the default (D408); verify that `flutter test test/http_header_rule_test.dart` passes in `packages/mapigrade`

## 2. Default User-Agent in the native core

- [x] 2.1 Add the parameter `const char* user_agent` to `map_texture_create`, store the value in the map object, and set `mln_runtime_options.user_agent` when it isn't empty (D413); update the callers in `map_texture_tests.mm` and `map_texture_android.cpp`; verify that the native tests build with `-Werror` and that `ctest --test-dir build/native-tests` passes
- [x] 2.2 Update the Dart bindings of `map_texture_create` and add the named parameter `defaultUserAgent` to `MapTextureController.create` and to the platform functions of the FFI and web files; verify that `flutter analyze --fatal-infos` passes at the repository root

## 3. Validation

- [x] 3.1 Add unit tests for the check of D411: `null` and `ExampleApp/1.2 (+https://example.com)` pass, and an empty string, a string of spaces and tabs, a string with `é` and a string with a line feed each throw an `ArgumentError` whose name is `defaultUserAgent`; verify that the tests fail before the check exists
- [x] 3.2 Add the check as one function in `mapigrade` and call it from `MapTextureController.create` before any native call (D411); verify that the tests of 3.1 pass and that `map_texture_controller_test.dart` asserts that `create` throws for an invalid value

## 4. MapigradeMap

- [x] 4.1 In `packages/mapigrade/test/map/mapigrade_map_test.dart`, add tests with `debugCreateMapigradeMap`: the widget passes `defaultUserAgent` to the create function; an invalid value throws an `ArgumentError` named `defaultUserAgent` when the widget is inserted and when it is rebuilt, and no map is created; a rebuild with a different valid value creates no other map (D411, D412); verify that the tests fail before the change
- [x] 4.2 Add `defaultUserAgent` to `MapigradeMap` and to `MapigradeMapCreate`, with a doc comment that states the default, the rule override, that the value is sent as given and that it is read when the map is created; verify that the tests of 4.1 pass

## 5. MapigradeLayer

- [x] 5.1 In `packages/flutter_mapigrade/test/layer/mapigrade_layer_test.dart` and `map_texture_layer_test.dart`, add the tests of 4.1 for `MapigradeLayer`; verify that they fail before the change
- [x] 5.2 Add `defaultUserAgent` to `MapigradeLayer` and to the widget that creates its map, with the doc comment of 4.2; verify that the tests of 5.1 pass, and that the API tests of both packages pass (`test/api_test.dart`, `test/api_usage_test.dart`)

## 6. Integration tests

- [x] 6.1 In `packages/test_harness/integration_test/resource_test.dart`, make the local server record the `User-Agent` headers of each request, and add tests for the scenarios "Default sent on every request", "No default given", "Rule without a User-Agent", "Rule with a User-Agent" and "User-Agent in a rule"; each test asserts that a request has exactly one `User-Agent` header (D414); verify that the tests pass on macOS with `scripts/macos_integration_tests.sh integration_test/resource_test.dart`
- [x] 6.2 Add the test for the scenario "Redirect to another origin" with a second local `HttpServer` on another port (D414); verify that it passes on macOS
- [x] 6.3 Run `resource_test.dart` on the iPhone 13 with `flutter drive --profile`, as `CONTRIBUTING.md` states, and on an Android emulator or device; verify that every test passes on both, and close the apps afterwards. If a test fails on one platform only, stop and report it (design, Risks)
  - 2026-12-07: Android emulator (API 37, arm64): every test of `resource_test.dart` passed, including the 7 User-Agent tests. iPhone 13, after the rebase onto ec01cfe (FFI build `maplibre-native-ffi-6d1a5ed`): 14 tests passed, and the Android-only test was skipped.
- [x] 6.4 Run the complete unit and integration test suites: `flutter test` in `packages/mapigrade` and `packages/flutter_mapigrade`, and `scripts/macos_integration_tests.sh` without arguments; verify that every test passes
  - 2026-12-07: `flutter test` passed in both packages (296 and 125 tests). macOS, every file: 13 of 14 files passed. In `map_layer_test.dart`, "50 layer insert/remove cycles keep threads and memory stable" failed once: the count of threads without pools was 15 after 14, with one unnamed thread added. The file passed when run again on its own (14 after 15, one unnamed thread removed). The failure has the form that commit 1d2c351 attributes to a Grand Central Dispatch worker thread; the identity of the thread in this run wasn't checked. That commit is on the local branch `fix-thread-census-dispatch-workers`, which isn't on main. This change adds no thread.
  - 2026-12-07, after the rebase onto ec01cfe: `flutter test` passed in both packages, every file of the macOS suite passed, and `resource_test.dart` passed on the Android emulator. The native `map_texture_tests` failed once, with its log lost, and then passed 33 times; the cause is unknown.

## 7. Documentation

- [x] 7.1 In the section "Set HTTP headers" of both READMEs, add `defaultUserAgent` with an example, the form that tile providers ask for (product name and version, contact in a comment), that a rule's `User-Agent` replaces it, that a request after a redirect to another origin gets the default, and that the value is read when the map is created; verify that the README of `mapigrade` names neither `flutter_map`, `flutter_mapigrade` nor `MapigradeLayer`
- [x] 7.2 Add the entries to both CHANGELOGs under the unreleased version, written for a developer who uses the library: the new parameter with an example, and that `HttpHeaderRule` accepts `User-Agent`; verify each entry against `~/.claude/rules/changelog-entries.md`
- [x] 7.3 Run `openspec validate add-user-agent --strict`; verify that it reports no errors
  - 2026-12-07: valid.
