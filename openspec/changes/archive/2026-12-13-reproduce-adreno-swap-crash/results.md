# Results

The stress test and its variants are on the branch `experiment-adreno-swap-crash`. Run one with `TEST_FILE=integration_test/stress/<name>.dart ./run.sh` from `packages/device_tests`.

## Local runs

Pixel 4a (5G), Adreno 620, driver `V@0490.0`, Android 14, on 2026-12-12. Every run passed in 129 to 131 s, with no error or warning line from mapigrade.

| Test | Maps | Windows | Rendered frame results | Check |
|---|---|---|---|---|
| `baseline` | 77 | 734 | 2078 | 368 driver work lines from `EndDemands`, 2078 from the normal render |
| `baseline_sleep` | 74 | 779 | 2024 | 74 sleeps and 74 wakes |
| `no_resize` | 224 | 225 | 6259 | 1 replacement with a session, no line from `EndDemands` |
| `no_presentation_time` | 78 | 733 | 2104 | no driver work line states a presentation time |
| `no_share_bind` | 79 | 734 | 2148 | no window has a swap interval; no deadlock |
| `baseline`, 3 runs in succession | 78 each | 728 to 746 | about 2015 each | |

`forced_crash` sends SIGSEGV to the application 20 s into the test. `run.sh` reported a failure, and the saved log has the backtrace and every mapigrade line from the first reader of the first map.

## Cloud device

Galaxy Z Flip8, `b8q-37`: Adreno 840, driver `OpenGL ES 3.2 V@0842.19.11 (GIT@2e66171171, I1fac26e44e, 1777575019) (Date:05/01/26)`, Android 17 (API level 37). The evidence doesn't state the system build ID. Flutter renders with Impeller on Vulkan; the map renders with OpenGL ES.

## Cloud runs

| Run | Test | Session | Result | Maps | Windows | Rendered frame results | `EndDemands` driver work lines |
|---|---|---|---|---|---|---|---|
| 1 | `baseline` | `session-0eddf1cd` | passed, no crash | 195 | 2380 | 5709 | 1053, of which 769 for the first frame of a window |
| 2 | `baseline_sleep` | `session-2ffb4278` | passed, no crash | 203 | 2773 | 6168 | 1194, of which 884 for the first frame of a window; 203 sleeps and wakes |

Both logs are complete from the start of the test to its end, and have no error or warning line from mapigrade. D495 ends the runs here. 2 of the 7 approved runs were used, at an estimated cost of $0.50.

## Conclusion

The crash was not reproduced. On an Adreno 840 with Android 17, the stress test installed 5153 windows and rendered 11877 frames in 240 s without it.

| | Hypothesis | What the runs say |
|---|---|---|
| H1 | One of the first swaps into a new window crashes | Nothing certain. 1653 driver work calls from `EndDemands` for the first frame of a new window didn't crash, so a new window alone is not sufficient on this device. Another condition that the test lacks can still be necessary. |
| H2 | `SetNonBlockingSwap` leaves the driver in a state that crashes in a later swap | Nothing. `no_share_bind` wasn't run on the cloud device, because `baseline` didn't crash. |
| H3 | The creation or closing of a reader on another thread interferes with the swap | Nothing certain. Readers were created and closed about 10000 times during the two runs without a crash. |

What the runs don't cover:

- The system build. 18 of 28 reports have Samsung's build `CP2A.260605.016`. The evidence doesn't state the cloud device's build ID, and the catalog has no Galaxy S24, S25 or S26 with Android 17.
- The application's conditions: its style with glyphs and network tiles, sessions longer than 2 minutes, feature queries, memory pressure, and a real stop and start of the activity. The test's sleep uses the test hook, and the activity stays in the foreground.
- A rare crash. 7 accounts reported it in 84 hours of build 2629.

## Next step

The user reviewed this result on 2026-12-12 and agreed to the next step: read the native crash tombstones that app 3.0.16 reports (fault address, registers, backtrace and the last log lines), to learn what the application did before the crash and what the stress test lacks. No further cloud run and no fix is planned before that.

If the tombstones name a condition, add it to the stress test on the experiment branch and run it on `b8q-37`; 5 of the 7 approved runs remain, and they need a new approval. If they don't, the remaining option is a change that avoids the driver's OpenGL path on the affected devices without a reproduction.
