## 1. Package and release-mode check

- [x] 1.1 Create `packages/device_tests` with an Android and an iOS project, add it to the workspace, and add one test that displays a map (D415). Verify that `flutter analyze --fatal-infos` passes at the repository root
- [x] 1.2 Add the instrumentation entry point and the release build with R8 (D416). Verify on a local device that `am instrument` reports `OK (1 test)`, that it reports a failure when the test is changed to fail, and that R8 wrote `mapping.txt`. After half a day without success, use a debug build and record the reason in D416

## 2. Tests

- [x] 2.1 Write the check that reads pixels until they match, the saved images and the logged test names, and remove the `INTERNET` permission from the Android release build (D419, D421). Verify that a deliberately wrong color fails after 20 s, names the expected and actual colors, and leaves the image on the device
- [x] 2.2 Write the Colors and Layer types tests (D418). Verify that they pass locally, and that removing one layer from the style gives a failure that names only that layer type
- [x] 2.3 Write the Terrain test (D418). Verify that it passes locally, and fails when the style has no `terrain`
- [x] 2.4 Write the Enlarge and Lifecycle tests (D418). Verify that they pass locally, that Enlarge fails when the map isn't enlarged and when a stretched image of the earlier size replaces the enlarged map, and that Lifecycle fails when the style isn't changed
- [x] 2.5 Log the GPU's vendor, renderer and driver version (D421). Verify that logcat has them

## 3. Local runs and reliability

- [x] 3.1 Write `run.sh local` for Android, with `--repeat` and the selection of a device (D420, D424). Verify that it exits with 0 for a pass, with 1 for a failed test, a crash and a hang of more than 3 minutes, that with several devices and no `-d` it lists them and runs nothing, and that `run.sh` without a command prints the usage and exits with 64
- [x] 3.2 Add iPhones, iPads and iOS simulators to `run.sh local`, with the images of D421. Verify on the iPhone 13 and on a simulator that the tests pass, that the images are saved, and that a failed test exits with 1
- [x] 3.3 Run `run.sh local --repeat 50` on the Pixel 4a (5G) and on the iPhone 13. Verify 50 passes on each, and record the duration of one run on each here. Find the cause of any failure, and start the 50 runs again after the fix. Result (2026-12-08): 50 of 50 passed on each. One run took 10 to 15 s on the Pixel 4a (5G), except the first at 84 s, and 26 to 28 s on the iPhone 13, except one at 39 s. The Pixel's times exclude the build
- [x] 3.4 Run the tests on the A9 iPad. Verify that they pass, and that the Layer types test fails there with the FFI build of 0.2.1, which has the A9 defects. Result (2026-12-08): they pass with the current build. With 0.2.1, every test except Lifecycle fails: Layer types reports the line shader's vertex buffer stride, and the others read pixels where nothing was drawn. 0.2.1 passes on the iPhone 13
- [x] 3.5 Run the tests on the Pixel 4a (5G) in airplane mode, connected by cable. Verify that they pass

## 4. Cloud resources

- [x] 4.1 Write the Terraform configuration and the ignore rules (D422). Verify that `terraform validate` passes, and that `git status` shows neither the state nor `terraform.tfvars`
- [x] 4.2 Show the user the output of `terraform plan`, and apply it after the user approves. Verify that a second `terraform plan` shows no changes, and that `gcloud beta device-run devices list` works in the new project

## 5. Cloud run on one device

- [x] 5.1 Confirm the device ID of the Pixel 5 (D423). Verify with `gcloud beta device-run devices describe`
- [x] 5.2 Write `run.sh cloud` with its exit statuses (D420). Verify each status with saved or constructed session results: all passed, one failed, one timed out, one without a result, and one device missing from the session. Verify that `run.sh cloud` with neither or both of `-d` and `-f` prints the usage, exits with 64, and builds and uploads nothing
- [x] 5.3 After the user approves the cost, run on the Pixel 5 (`run.sh cloud -d`) at most 10 times, and fix the tests and the cloud setup until they work. Verify three successive passes with the log, the GPU and the images, and look at each image. Record here the duration, Flutter's graphics API, and the billed time and cost when they are shown. Ask the user before an 11th run. Result (2026-12-08): the first 3 runs passed with complete evidence and correct images. The sessions took 119, 79 and 74 s, of which the device executions took 68, 23 and 24 s. GPU Adreno 620; Flutter used OpenGL ES. The session doesn't state the billed time or the cost

## 6. Cloud run on three devices

- [x] 6.1 Confirm the device IDs of D423's table and write them to `devices.txt`. Verify with `gcloud beta device-run devices describe` for each
- [x] 6.2 After the user approves the cost, run on the three devices once (`run.sh cloud -f devices.txt`). Verify that each has complete evidence, and look at each image. Record here each device's result, GPU, Flutter graphics API and duration. Result (2026-12-08): all three passed with complete evidence and correct images, and Flutter used Vulkan on each. The session took 103 s. Device executions: Galaxy S25 (Adreno 830) 26 s, Pixel 6 (Mali-G78) 30 s, Pixel 10 (PowerVR D-Series DXT-48-1536) 38 s
- [x] 6.3 For each failure of 6.2, find whether the cause is a test or a defect, and run again only on the devices that failed. Fix a test within this change, and propose a separate change for a defect. Verify that each failure has a recorded cause. Result: 6.2 had no failure

## 7. Documentation

- [x] 7.1 Add the package, the setup, the command and the rules of D419 to `CONTRIBUTING.md`. Verify each documented command by running it
