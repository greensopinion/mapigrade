## Context

See proposal.md for the motivation. "The target file" is `packages/mapigrade/android/src/main/cpp/map_texture_android.cpp`.

### Evidence

- One crash report has the fault address: the driver read address 0x10, which the system reports as a null pointer dereference. That report is from 0.2.0-beta.6, which could still close a reader in use. The driver function in its frame 1 is also the crashing function in a stack from 0.2.2-beta.3, so the cause is likely the same.
- We have five distinct stacks. Four crash in `EndDemands`, which a target task calls before it replaces the window. The fifth crashes in `ServiceDriver`, the normal render.
- `EndDemands` runs about once per window replacement or feature query, and `ServiceDriver` runs continuously. Crashes are therefore associated with window replacement.
- Most of the crash reports come from phones that we believe have an Adreno 8xx GPU. We inferred the GPU from the model name. Most run Android 17, from three manufacturers.

### Hypotheses

| | Hypothesis | Status |
|---|---|---|
| H1 | One of the first swaps into a new window crashes | Fits all five stacks if the fifth came soon after a replacement, which the stacks don't show |
| H2 | `SetNonBlockingSwap` makes the new window surface current on the share context before the session uses it, and this leaves the driver in a state that crashes in a later swap | A possible mechanism of H1 |
| H3 | The creation or closing of a reader on another thread during the swap interferes with the driver | Doesn't explain the fifth stack, unless a resize was in progress |

### Constraints

- mln-rs calls `eglSwapBuffers` inside `mln_render_session_service_driver_work`. mapigrade doesn't see the call, only the frame result after it.
- `run.sh` and Device Run stop a run after 3 minutes, and a crash ends the run.
- `run.sh cloud` starts a cloud run only after the same build passes on a connected Android device. The connected Pixel has an Adreno 620 and has never crashed.
- The listed Galaxy S25, `pa1q-36`, has Android 16.

## Goals / Non-Goals

**Goals:**
- Reproduce the crash, or record how many windows and frames the device rendered without it.
- If it is reproduced, find out which step it depends on.

**Non-Goals:**
- A fix. It gets its own change.
- A Vulkan render target, or a list of devices on which maps are turned off.
- A permanent stress test in `device_test.dart` or in CI.

## Decisions

### D491: Keep the code on an experiment branch

The branch `experiment-adreno-swap-crash` starts from main, in its own worktree. It isn't merged. Only this change's documents go to main.

Alternative: add the stress test to `device_test.dart`. The `device-tests` spec requires the same result in every run and at most 2 minutes for the whole suite.

### D492: The stress test resembles the application's use

The test runs for 120 seconds and leaves the rest of the 3 minutes for the start of the application. It repeats this cycle with a new map each time:

1. Create a `MapigradeMap` and resize it before its first frame.
2. Resize it in bursts of four sizes up to almost the full screen, and move the camera before and after each resize. The waits within a burst vary from 0 to 12 ms.
3. Move the camera for some frames without a resize, so that normal renders follow replacements.
4. Dispose the map.

The style has the layers of the `layer_types` test, because the swap also submits pending drawing work. A single background color might not reach the same driver code. All sources are inline or files.

The test checks no pixels. It fails when the map reports an error or no frame arrives for 20 seconds. At its end it logs the number of windows and frames.

The starting point is "resizes with pending frames report no render error" in `packages/test_harness/integration_test/map_texture_test.dart`.

### D493: Log windows and frames to the device log

The log survives a crash, and Device Run saves it. The map thread writes a line for:

- each window installation: generation, size, and the result of the replacement;
- the first driver work call for each frame id: the frame id, the window's generation, the number of frames already rendered into that window, and the caller (`EndDemands`, another wait, or the normal render);
- each rendered frame result.

The main thread writes a line when it creates or closes a reader.

In a crash, the last driver work line without a frame result names the frame whose swap crashed. Its number of earlier frames tests H1, and the reader lines near it test H3.

Alternative: log the swap in mln-rs. It would be exact, but needs a new FFI build, which would no longer be the library in which the crash occurs.

### D494: Each variant changes one step

| Variant | Change | Question |
|---|---|---|
| `baseline` | None | Does the crash occur? |
| `no_resize` | The same camera moves and map creations, without resizes after the first frame | Does it need window replacement? |
| `no_share_bind` | `SetNonBlockingSwap` isn't called, so the swap interval stays 1 | Is H2 correct? |
| `no_presentation_time` | `eglPresentationTimeANDROID` isn't called | Does it need the timestamp? |

- Each variant has its own small test file, which calls the shared test. `run.sh` reads the test file from the environment variable `TEST_FILE`, so the build needs no other parameter.
- `no_share_bind` can deadlock, as the comment on `SetNonBlockingSwap` describes. A run that times out gives no result for the crash.
- Without the presentation time an image doesn't state its frame. `no_presentation_time` assigns each image to the latest frame id, which can be wrong. This is acceptable, because the test checks no pixels.

Alternative: keep one window for all resizes. It needs another reader design, and `no_resize` answers the same question.

### D495: The order of the cloud runs depends on the results

```
run 1: baseline
  |
  +-- crash --> run 2: baseline
  |               |
  |               +-- crash --> no_resize, no_share_bind, no_presentation_time
  |               |             then repeat a variant that didn't crash
  |               |
  |               +-- no crash --> stop and ask the user
  |
  +-- no crash --> run 2: baseline with sleep and wake
                    |
                    +-- crash --> stop and ask the user
                    +-- no crash --> stop: not reproduced
```

- The user approves the total before run 1. The maximum is 7 runs. Another run needs another approval.
- A crash counts only if its backtrace has `eglSwapBuffers` in `libGLESv2_adreno.so`. Stop for any other failure and find its cause.
- A variant supports a conclusion only after two runs without a crash, when both `baseline` runs crashed. Record it as likely, not confirmed, because two runs can pass by chance.

### D496: Prefer a device that matches the crash reports

Before run 1, list the cloud devices. If the catalog has a Galaxy S25 or a Snapdragon Galaxy S26 with Android 17, propose it to the user in place of `pa1q-36`.

Outcome on 2026-12-12: the catalog has no Galaxy S25 or S26 with Android 17. The user approved the Galaxy Z Flip8 `b8q-37` (Android 17), with the Galaxy S26 `m1q-36` (Android 16) as the fallback if the log of run 1 shows that its GPU isn't an Adreno. Of the 28 `native crash map=1` reports from 2026-12-01 to 2026-12-12, 18 have Samsung's Android 17 build `CP2A.260605.016`, on GPUs from Adreno 740 to Adreno 840, and none comes from a Galaxy S25 with Android 16. The Android release therefore matches the reports better than the GPU model does.

## Risks / Trade-offs

- [The crash needs Android 17 or a newer driver, so `pa1q-36` can't reproduce it] → D496. Record the driver version of each run. Two clean runs don't clear the driver.
- [The crash is too rare for 120 seconds] → The test replaces windows far more often than the application does. The result states the number of windows and frames.
- [Logging changes the timing and hides the crash] → One line per frame, and none in the 1 ms wait loop.
- [The log is truncated, or has no backtrace] → Check both locally with a forced SIGSEGV before run 1.
- [A variant crashes for another reason] → D495 compares the backtrace.
