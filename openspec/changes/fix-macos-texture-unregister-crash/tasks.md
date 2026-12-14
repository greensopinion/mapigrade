# Tasks

## 1. A test that crashes

- [ ] 1.1 On a branch from `main`, add the two test hooks of D530 to the native core's test hooks and `test_hooks_ffi.dart`, with the unsupported version in `test_hooks_web.dart`; verify with `flutter analyze` and the native tests
- [ ] 1.2 Add integration tests to `map_texture_test.dart` for the scenarios of the requirement "Texture release while Flutter reads a texture": the sleep test and the dispose test on macOS and iOS, the others on macOS only; verify that on macOS the sleep test and the dispose test each crash in 3 of 3 runs without the fix, with the stack of `design.md`. If one doesn't crash, change the test until it does, or stop and report

## 2. The fix

- [ ] 2.1 Close textures and record the run loop in `MLTFlutterTexture` (D527), and unregister after the raster thread has left the read, for `WillSleep()` and `Unregister()` on macOS (D528); verify that the sleep and dispose tests pass in 10 of 10 runs
- [ ] 2.2 Register new texture objects in `WillWake()` on macOS (D529); verify that the tests of a wake right after a sleep and of the number of registrations pass
- [ ] 2.3 Run the sleep test and the dispose test, with the slower read, 3 times on the iPhone 13 (D530); verify that they pass, and that the iOS code of `WillSleep()`, `WillWake()` and `Unregister()` is unchanged. If one crashes, stop and report: iOS then needs a fix too
- [ ] 2.4 Describe the release of textures on macOS in `docs/architecture.md`, and add a "Fixed" entry to the CHANGELOGs of `mapigrade` and `flutter_mapigrade`; verify each entry against the rules for CHANGELOG entries

## 3. Checks

- [ ] 3.1 Run all macOS integration tests twice, with the test window in front; verify that every test passes and that no crash report of `test_harness` is written
- [ ] 3.2 Merge the change into a scratch branch of `adopt-ffi-0-202612-3`, and run 100 sleeps at idle 10 times; verify that no run crashes. In the same setup without the fix, 2 of 4 runs crashed
- [ ] 3.3 Run `flutter analyze` and the unit tests of all packages, and `openspec validate fix-macos-texture-unregister-crash --strict`; verify that all pass

## 4. Flutter issue and pull request

- [ ] 4.1 Search Flutter's issues for this race, and write `flutter-issue.md` (D531); verify that its sample crashes without mapigrade, or state in the draft that it has no sample
- [ ] 4.2 Ask the user before posting the Flutter issue; verify that the issue is posted, or record that the user declined
- [ ] 4.3 Ask the user before pushing and opening a pull request to `main`; verify that every CI workflow passes
