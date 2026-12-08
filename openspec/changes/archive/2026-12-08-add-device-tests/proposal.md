## Why

We have tested Mapigrade on one physical Android device, a Pixel 4a (5G) with an Adreno 620 GPU, on which Flutter uses OpenGL ES. Mapigrade's Android rendering depends on the GPU driver and on the graphics API that Flutter uses. A driver-specific defect can show as a blank or incorrect map, which production crash reports don't detect. Apple GPUs differ too: on A9 devices, maps were blank or lacked lines until 0.2.2-beta.2. The integration tests take too long, and depend too much on timing and the network, to run on many devices.

## What Changes

- A new workspace package, `packages/device_tests`, contains five tests of device compatibility, separate from the integration tests. They read rendered pixels, use no network, and are to take at most 2 minutes of test execution per device.
- The tests run locally on any connected Android device, iPhone or iPad, or on an emulator or simulator, without a cloud account.
- The same tests run on listed Android cloud devices, started from a developer's machine.
- On Android the tests run as a release build that R8 shrinks, where Flutter's instrumentation runner supports it. On iPhones and iPads they run as a profile build.
- Terraform configuration creates the cloud resources in an existing Google Cloud project: the Device Run API of Developer Device Platform, a results bucket, access to it, and a budget alert.
- The first cloud runs use one device, until the tests and the cloud setup work. The device list then has three devices with GPUs of three vendors: Adreno, Mali and PowerVR.

Out of scope: running the device tests in CI, cloud runs on Apple devices, macOS, performance and memory measurements, a schedule, and changes to the integration tests or to the published packages.

## Capabilities

### New Capabilities

- `device-tests`: the device compatibility tests, their reliability rules, the command that runs them locally and on cloud devices, and the setup of the cloud resources.

### Modified Capabilities

None. `continuous-integration` prohibits CI from sending test results outside GitHub. The device tests don't run in CI, so that requirement is unchanged.

## Impact

- New: `packages/device_tests/`. Changed: the workspace list in `pubspec.yaml`, and `CONTRIBUTING.md`.
- New dependencies for a developer who runs the cloud tests: Terraform, the Google Cloud CLI with its beta component, and a Google Cloud billing account. Local runs need none of them; on iPhones and iPads they need Xcode, as the integration tests do.
- Cost: $0.50 to $1.00 for a run of 3 devices at $0.083 per device minute, and $1.20 to $2.40 at the announced $0.20 from the end of April 2027. The lower values are for 2 billed minutes per device. The higher values are for 4, if the service also bills the installation and the retrieval of results, which we don't know.
- No change to the published packages, so no CHANGELOG entry.
