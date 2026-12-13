# device-tests Specification

## Purpose

Defines the tests that check that Mapigrade displays maps correctly on Android, iPhone and iPad devices with different GPUs, drivers and OS versions, and how a developer runs them on a connected device and on cloud devices.

## Requirements

### Requirement: Device compatibility checks
The device tests SHALL check the following through pixels of the displayed map, in maps created through the public API of `mapigrade`:
- a map displays a background and a fill in the colors of its style;
- a map displays background, fill, line, circle, symbol, fill-extrusion and raster layers;
- a pitched map displays terrain;
- a map that is enlarged displays its content over the whole new size;
- a pitched map that displays terrain displays the terrain at the last size, after its height changed in each Flutter frame of an animation, first to a larger height and then back;
- a map displays its content after an opaque page covered it and was removed, and after the map was disposed and created again.

The device tests SHALL fail when a map reports an error.

#### Scenario: Layer type that a device doesn't draw
- **WHEN** a device draws every layer type except one
- **THEN** the device tests fail on that device, and the failure names that layer type

#### Scenario: Blank map
- **WHEN** a map displays no content on a device
- **THEN** the device tests fail on that device

#### Scenario: Enlarged map that is clipped to its earlier size
- **WHEN** an enlarged map displays content only in the area of its earlier size
- **THEN** the device tests fail

#### Scenario: Enlarged map that shows a stretched frame
- **WHEN** an enlarged map keeps displaying a frame of its earlier size, stretched to the new size
- **THEN** the device tests fail

#### Scenario: Crash
- **WHEN** the application crashes during the device tests
- **THEN** the run reports that the device tests failed on that device

#### Scenario: Crash during a height animation with terrain
- **WHEN** a device's graphics driver crashes while a pitched map that displays terrain changes its height in each Flutter frame
- **THEN** the run reports that the device tests failed on that device

### Requirement: Reliable results
The device tests SHALL give the same result in every run of the same build on the same device. They SHALL NOT use the network, require a minimum rendering speed, simulate gestures, or have an expected result that depends on the device model. A check SHALL wait until its expected result appears, for at most 20 seconds. A run SHALL NOT repeat a failed test.

#### Scenario: No network
- **WHEN** the device tests run on a device without a network connection
- **THEN** they pass

#### Scenario: Slow device
- **WHEN** a device takes 10 seconds to display the expected content
- **THEN** the check passes

#### Scenario: Test that fails
- **WHEN** a test fails on a device
- **THEN** the run reports the failure without running the test again

#### Scenario: Repeated runs
- **WHEN** the device tests run 50 times in succession on a local device
- **THEN** they pass 50 times

### Requirement: Duration
The device tests SHALL take at most 2 minutes on each listed device when they pass, excluding the build, the wait for a device, the installation and the retrieval of results. A run SHALL stop the device tests on a device after 3 minutes and report that they timed out.

#### Scenario: Test that hangs
- **WHEN** a test doesn't finish on a device
- **THEN** the run stops the device tests on that device after 3 minutes and reports that they timed out

### Requirement: Local runs on any connected device
A developer SHALL be able to run the device tests with one command on any connected Android device, iPhone or iPad, and on an Android emulator or iOS simulator, that `mapigrade` supports. The command SHALL accept the ID of the device. Without an ID it SHALL use the only such device, or, when there are several or none, SHALL list them and run nothing. A local run SHALL need no cloud account.

#### Scenario: Named device
- **WHEN** a developer names a connected iPad, and other devices are connected
- **THEN** the device tests run on that iPad only

#### Scenario: Several devices and no name
- **WHEN** an Android device and an iPhone are connected, and the developer names neither
- **THEN** the command lists both devices and runs nothing

#### Scenario: No cloud account
- **WHEN** a developer without a cloud account runs the device tests on a connected device
- **THEN** the device tests run, and the command reports their result

### Requirement: Cloud runs
A developer SHALL be able to run the device tests with one command on every cloud device that a file lists, or on one cloud device. The developer SHALL name the file or the device; without either, or with both, the command SHALL explain its use and run nothing. The command SHALL print the selected cloud devices before it starts a cloud run. It SHALL first run the same build on a connected Android device or emulator, and SHALL NOT start a cloud run when that local run fails.

#### Scenario: Local run fails
- **WHEN** the device tests fail on the connected device
- **THEN** the command uploads nothing and reports the failure

#### Scenario: Neither a file nor a device
- **WHEN** a developer runs the command for a cloud run and names neither a file nor a device
- **THEN** the command explains its use, and runs and uploads nothing

#### Scenario: File of devices
- **WHEN** a developer names a file that lists three cloud devices
- **THEN** after the local run passes, the device tests run on those three

#### Scenario: One named cloud device
- **WHEN** a developer names one cloud device
- **THEN** after the local run passes, the device tests run on that cloud device only

### Requirement: Result of each device
The command SHALL report the result of each device, and SHALL end with a different exit status for each of: every device passed; the device tests failed or timed out on at least one device; no device failed, but at least one gave no result because of the cloud service.

#### Scenario: Test fails on one cloud device
- **WHEN** the device tests fail on one of three cloud devices
- **THEN** the command names that device, reports that the other two passed, and ends with the exit status for a failed test

#### Scenario: Cloud device unavailable
- **WHEN** the cloud service gives no result for one device, and the tests pass on the others
- **THEN** the command names that device and ends with the exit status for a missing result

### Requirement: Evidence for diagnosis
A cloud run SHALL save, for each device that ran the tests, the device log, the GPU's vendor, renderer and driver version, and the last image that each test read. A local run SHALL save the output of the tests and, unless the application crashed or the run timed out, those images. The command SHALL print where they are.

#### Scenario: Incorrect rendering
- **WHEN** a test reads incorrect pixels on a cloud device
- **THEN** the developer can see the image that the test read, and the device's GPU, without another run

### Requirement: Cloud resources from configuration
Configuration in the repository SHALL create every cloud resource that a run needs, apart from the developer's account, its sign-in, its billing account and an empty project. The resources SHALL be in a project of their own, results SHALL be deleted automatically after 30 days, and a budget SHALL alert the developer by email. The repository SHALL contain no credentials, no billing account ID and no state of the created resources.

#### Scenario: First setup
- **WHEN** a signed-in developer who has a billing account and an empty project applies the configuration
- **THEN** the command can run the device tests on cloud devices without another setup step

#### Scenario: Removal
- **WHEN** the developer destroys the resources with the configuration
- **THEN** the bucket with the stored results, the budget and the link to the billing account are removed, and the project remains

### Requirement: Locked Android device
A local run SHALL dismiss the lock screen of an Android device that needs no PIN, pattern or password. When the lock screen still shows, the command SHALL NOT run the device tests, SHALL report that the device is locked, and SHALL end with the exit status for a failed test.

#### Scenario: Device with a PIN
- **WHEN** a developer runs the device tests on a connected Android device that is locked with a PIN
- **THEN** the command reports that the device is locked, and doesn't run the device tests
