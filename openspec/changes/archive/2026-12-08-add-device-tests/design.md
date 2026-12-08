## Context

See `proposal.md` for the motivation. Facts that shape the approach:

- `flutter test` builds only the debug build type. Cloud device services run an application APK and an instrumentation test APK. Flutter's `integration_test` package has an instrumentation runner, `FlutterTestRunner`, that doesn't need the Dart VM service.
- Flutter leaves the plugins of dev dependencies out of release builds. `integration_test` is a plugin.
- `FlutterTestRunner` reports results only after every Dart test has finished. After a crash or a hang there is no result per test.
- `adb shell am instrument` exits with 0 when tests fail, so its output has to be read.
- `RepaintBoundary.toImage` includes the map's texture, and ten integration test files use it on Android. A map 360 logical pixels wide fits common phones; some phones are narrower than 400.
- Firebase Test Lab shuts down on September 30, 2027. Its successor is Developer Device Platform (DDP), whose Device Run service is in preview. DDP runs the same kind of APKs. Pay-per-use is billed per second with a minimum of 1 minute.
- On an iPhone, the integration tests run with `flutter drive` in profile mode: `flutter test` can't start the application over a wireless connection, and since Xcode 27.2 a debug build doesn't start on the iPhone. iOS simulators don't run profile builds.
- From January 18, 2027, Device Run requires the caller to have direct permissions on the results bucket.

## Goals / Non-Goals

**Goals:**

- A failure on a cloud device means a difference on that device, because the same build passed locally just before.
- The same Dart tests run on every platform, locally and in the cloud.
- Adding a device is one line in a file.

**Non-Goals:**

- Replacing the integration tests, or sharing code with them. The duplication is a few small helpers.
- Detecting differences of a few pixels or color levels, such as antialiasing.
- A limit that the cloud provider enforces on spending.
- Cloud runs on Apple devices: the catalog has only a few recent iPhones and no iPad.
- macOS, where CI runs the integration tests.

## Decisions

### D415: A package of its own

`packages/device_tests` is a workspace package with an Android and an iOS project. It depends on `mapigrade`, and not on `flutter_mapigrade`: the layer uses the same rendering path.

```
packages/device_tests/
  integration_test/device_test.dart   the tests
  lib/                                styles and the pixel checks
  android/                            application and instrumentation entry point
  ios/                                application
  test_driver/                        driver for iPhones and iPads
  infra/                              Terraform configuration
  devices.txt                         one DDP device ID per line
  run.sh                              the command
```

- It needs `integration_test` as a regular dependency for release builds (see Context), a release build type with test settings, and its own assets.
- Alternative: a directory in `test_harness`. `scripts/integration_test_runs.sh` runs every `integration_test/*_test.dart` there, and the harness has debug-only settings.

### D416: On Android, a release build with R8, and debug as the fallback

The instrumentation APK targets the release build type (`testBuildType = "release"`), signed with the debug key. R8 runs with `mapigrade`'s keep rules, plus rules for the test classes only. Users ship this kind of build, and 0.2.0 had a defect that only it showed.

We haven't confirmed that `FlutterTestRunner` works in a release build. Task 1.2 checks it first. If it doesn't work after half a day, use a debug build, and record the reason here.

### D417: Developer Device Platform instead of Firebase Test Lab

The first run costs $0.50 to $1.00 on DDP (see `proposal.md`). Test Lab's free minutes save that amount, but a Test Lab setup has to be moved by September 2027.

- Trade-off: DDP's command is in beta. Only one function of `run.sh` calls it, so that a change of the command affects one place.
- The documentation names the option for the application `--target-app`. The help of the installed Google Cloud CLI (585.0.0) names it `--apps`. Use the option that the installed CLI accepts.

### D418: The five tests

| Test | Content | Check |
|---|---|---|
| Colors | Background and a fill that covers half of the map | Both colors, within 8/255 per channel |
| Layer types | A grid with a cell for each layer type, on one background | The middle of each cell has the cell's color; the message lists each cell that doesn't |
| Terrain | The cone of `terrain_test.dart`, pitched, with a colored circle draped on it | The circle's center is where the raised ground puts it, not where flat ground does, within 12 logical pixels |
| Enlarge | A colored background with a square of fixed logical size in the center, enlarged in height and then in width, with the same style | The center has the square's color; the four corners, and points just outside each side of the square, have the background's color |
| Lifecycle | Cover with an opaque page, change the style's color, and uncover; then dispose and create, 3 times, each with another color | The color of the current style |

Terrain reads the red pixels' center as `terrain_test.dart` does. In the other tests a cell is at least 80 logical pixels wide, and the check reads a square of 5 by 5 logical pixels in its middle. All 25 pixels have to match. For the layers that shade or antialias, the check accepts the hue of the cell: one channel over 150 and the others under 100. The symbol cell draws an icon, not text, as a solid square, so that it needs no font. `heatmap` and `hillshade` are left out because they have no solid color.

Enlarge keeps its style, because a style change makes the map render more frames, which can hide a clipped first frame after an enlargement. A frame clipped to the earlier size lacks the background in a corner. A stretched frame of the earlier size draws the square over the points just outside it, so each enlargement is to at least 1.5 times the earlier height or width. The square is an icon of a symbol layer, which has the same logical size in a map of any size.

The tests listen to `MapigradeMap.onError` and fail on any report.

### D419: Rules against flaky tests

- Every style is inline JSON with GeoJSON sources. Raster and elevation tiles are PNG files that the test writes to its temporary directory, as in `terrain_test.dart`. The merged manifest of the Android release build doesn't have the `INTERNET` permission, so that a test can't use the network. iOS has no such permission, and runs the same tests.
- Style transitions have duration 0, and cameras are set as the map's initial camera.
- A check reads the image every 100 ms until it passes, for at most 20 s. No test waits for a fixed time. A check that waits can't accept the content from before the action: each step of Lifecycle changes the style's color, and the checks of Enlarge fail on a frame of the earlier size (D418).
- The cloud command's `--flaky-test-attempts` isn't given, so that no test is repeated, and no test is skipped for a device. Fix or remove a test that fails without a defect in Mapigrade, Flutter or the device.
- Before the first cloud run the tests pass 50 times in succession locally (`run.sh local --repeat 50`). Do this again when a test is added or changed.

### D420: The command

```
run.sh local [-d <device id>] [--repeat <n>]
run.sh cloud (-d <DDP device id> | -f <file>) [--check-on <device id>]
```

`run.sh` without a command, and `run.sh cloud` with neither or both of `-d` and `-f`, print the usage and exit with 64 before they build anything. A cloud run costs money, so no default selects its devices: otherwise leaving out an argument would select the most expensive run. There is no confirmation prompt, which would hinder automation later. The file has one DDP device ID per line; the package has `devices.txt`, and can have more lists.

`run.sh local` finds the connected devices and their platforms with `flutter devices --machine`, and ignores desktop and web devices. It runs the tests as D424 states for the platform.

`run.sh cloud` does the following:

1. builds both APKs and runs them as `run.sh local` does on the Android device that `--check-on` names, or on the only connected one, and stops unless the tests pass;
2. submits the same APKs to Device Run for the device of `-d` or the devices of the file, after it prints them, with `--instrumentation-timeout=3m`, and waits;
3. reads the result of each device from the session, prints a table and the location of the evidence, and downloads the evidence into `build/device-tests/`.

The exit status is 0 when every device passed, 1 when a device failed or timed out or the local run failed, 2 when no device failed but one has no result, and 64 when the arguments are wrong or don't select a device. A requested device that the session doesn't list has no result. A local run has the same limit of 3 minutes, from the start of the tests.

`run.sh cloud` reads the project and the bucket from `terraform output`.

### D421: Evidence

- Each test saves the last image that it read as a PNG file, also when it passes, so that a person can look at the first runs. On Android the files are in the application's external files directory. `adb pull` retrieves them locally and `--paths-to-pull` in the cloud. If Device Run uninstalls the application before it retrieves files, use a directory under `/sdcard/Download` instead. On iOS the tests report the images to the driver, which writes the files on the Mac.
- On Android the instrumentation class creates an OpenGL ES context before the tests start, and logs `GL_VENDOR`, `GL_RENDERER` and `GL_VERSION`. This needs no change to `mapigrade`. Flutter logs which graphics API it uses. On iOS the device model determines the GPU.
- Each test logs its name when it starts, because after a crash there is no result per test (see Context).

### D422: Terraform for the cloud resources

`infra/main.tf` links an existing project to the billing account, enables the Device Run, Cloud Storage and billing budget APIs, creates the results bucket with deletion after 30 days, grants the developer and Device Run's service agent access to the bucket, and creates a budget of 10 units of the billing account's currency per month with an email alert.

- Inputs: the project ID, the billing account ID and the developer's account, from `terraform.tfvars`. Git ignores that file and the state. Commit `.terraform.lock.hcl`.
- Credentials: the developer's own sign-in, `gcloud auth login` and `gcloud auth application-default login`. There is no service account key.
- A project of its own keeps permissions and costs apart from other projects. The developer creates it, so that `terraform destroy` removes the resources and the link to the billing account, but not the project.
- A budget alerts but doesn't stop spending. The limit of 3 minutes per device limits a run of three devices to 9 device minutes of testing, about $0.75, plus installation and the retrieval of results if the service bills them.
- Alternative: a script of `gcloud` commands. It needs its own logic for resources that exist already.
- Later, GitHub Actions can use Workload Identity Federation, which stores no key. That needs a change to the `continuous-integration` spec.

### D423: One cloud device first, then three

The first cloud runs use only the Pixel 5 (expected DDP ID `redfin-30`). It has the GPU of our Pixel 4a (5G), the Adreno 620, on which the tests have passed 50 times by then. A failure is therefore most likely in the cloud setup or the tests, not in a driver. After three successive passes with complete evidence, `devices.txt` lists these:

| Device | Expected DDP ID | GPU |
|---|---|---|
| Galaxy S25 | `pa1q-36` | Adreno 830 |
| Pixel 6 | `oriole-32` | Mali-G78 |
| Pixel 10 | `frankel-36` | PowerVR DXT |

Test Lab lists all four with high capacity, so we expect short waits. The GPUs are from general knowledge, and the runs log them (D421). Confirm the IDs with `gcloud beta device-run devices list`. `devices-extended.txt` lists three more devices, whose availability is low: the Galaxy A10 (`a10-29`, Mali-G71, API level 29, 32-bit only), the Galaxy A03s (`a03su-33`, PowerVR GE8320) and the Galaxy S24 with an Exynos processor (`e1s-36`, Xclipse 940). They passed on 2026-12-08.

### D424: How a local run starts the tests

| Device | Build | Started with |
|---|---|---|
| Android device or emulator | the build of D416 | `adb shell am instrument -w`; passes only if the output has `OK (` |
| iPhone or iPad | profile | `flutter drive --profile` |
| iOS simulator | debug | `flutter drive` |

- Android uses the same APKs locally and in the cloud, so that the local run checks what is uploaded.
- `flutter drive --profile` is how the integration tests run on iPhones. The device has to be unlocked.
- An iPad with iPadOS 16 needs an earlier Xcode. `run.sh` uses the Xcode that the environment selects.

## Risks / Trade-offs

- [`FlutterTestRunner` doesn't work in a release build] → D416's fallback.
- [DDP is in preview and changes its command or prices] → One function calls it; the APKs also run on other services.
- [A cloud device shows a system dialog over the application] → `toImage` reads Flutter's own rendering, which a dialog doesn't cover. If the activity is stopped, the check times out, and the log shows why.
- [`toImage` doesn't read what the screen shows] → A defect in the system's composition of Flutter's surface isn't detected. The defects we look for are in MapLibre's rendering and Flutter's use of its buffers, which `toImage` includes.
- [A check that waits passes although the map shows incorrect frames first] → Accepted, so that slow devices pass.
- [Five tests don't detect every driver defect] → Accepted. Add a check when a real defect isn't detected.

## Migration Plan

Nothing that users have changes. To undo the change, run `terraform destroy` and remove the package.
