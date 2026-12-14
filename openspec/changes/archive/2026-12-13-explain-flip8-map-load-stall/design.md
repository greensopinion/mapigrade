## Context

See `proposal.md` for the motivation. The evidence is in `openspec/changes/fix-adreno-terrain-resize-crash/results.md` (runs 1, 4 and 5) and in the archived `reproduce-playback-swap-crash` (run 6).

**What the earlier runs found**

- Each affected map rendered 34 to 38 frames in its first 350 ms, reported `StyleLoaded` and `CameraSettled`, and then rendered nothing. It reported no idle event and no error within 90 s.
- Every map of the process was affected, also a map created 15 s or 30 s later.
- The test's own requests through Dart's `HttpClient`, for one tile of the style's vector source, returned HTTP 200 in less than 350 ms during the stall.
- MapLibre's network status was `online` and its mode `automatic`. Setting the mode to online changed nothing.
- The application's UID made 36 DNS requests in 46 s in an affected run, and 32 in the first 9 s of a run that loaded.
- MapLibre wrote no line to the device's log.
- Run 13 of `fix-adreno-terrain-resize-crash` loaded its maps. So a run is affected or not as a whole, in 5 of 12 network runs so far.
- The tests without the network never showed it.

**What the code does (mln-rs `5674e95a8`, read for this design)**

- On Android, MapLibre makes HTTP requests with `HttpURLConnection` through JNI, each as a blocking transfer on one of a fixed set of worker threads named `HTTPFileSource <i>` (`crates/core/engine/src/storage/http_url_connection_transport.rs`).
- Connecting and each read have a timeout of 30 s (`TIMEOUT_MILLISECONDS`). A timeout is a connection error, which MapLibre retries.
- "Before `init`, every request fails": the transport needs `mln_android_init`. mapigrade logs a failed `mln_android_init` and continues (review finding of 2026-12-13).
- The style of the test is `https://tiles.openfreemap.org/styles/liberty`, and its terrain source is `https://tiles.mapterhorn.com/tilejson.json`. The earlier network check requested a tile of the first host only.

**Constraints**

- A cloud run gives the device's log and the files that the test writes. No shell on the device, and no packet capture.
- One cloud session runs one process, so a run is one sample.
- The branch `experiment-adreno-swap-crash` (`b07ab03`) has the playback tests, the network check, the cloud scripts and the fix of `fix-adreno-terrain-resize-crash`.

## Goals / Non-Goals

**Goals:**

- A run that stalls states which step didn't happen: no request started, a request started and didn't complete, or responses arrived and weren't used.
- The cause named in `results.md`, or the candidates of D522 that the runs excluded.

**Non-Goals:**

- The fix, and a workaround in an application.
- A reproduction on a device we own. If the cause turns out to be a network property, D524 states how to check it locally.
- Devices other than `b8q-37`.

## Decisions

### D520: A new experiment branch, no specs

The work is on a branch `experiment-flip8-map-load-stall` from `experiment-adreno-swap-crash`, in its own worktree, and is not merged. The change sets `skip_specs`, as `reproduce-playback-swap-crash` did.

Alternative: continue on `experiment-adreno-swap-crash`. That branch is the record of the crash experiments, and the hooks of this change are unrelated to it.

### D521: The test `load` only loads maps

`integration_test/stress/load.dart` shows a map of the page's size with the network style of `playback`, at the camera of `playback`'s preparation, with terrain. It waits at most 20 s for the map to be fully loaded, records the time or the stall, disposes the map and repeats for 100 s. It never changes the map's size and never plays.

- The result line states the number of maps that loaded and the number that stalled. A run with a stall is a stalled run.
- After the first stall, the test takes the logs of D523 once, and then continues, so that the log shows whether later maps stall too.
- Variants, each a test file, used only after a stalled run of `load`: `load_vector` (the style without the terrain and hillshade sources, so only `tiles.openfreemap.org`), and `load_no_cache` (the ambient cache's files deleted before the first map).

Alternative: keep using `playback`. Its 90 s preparation and its resizes add steps that the stall doesn't need, and a stalled run then ends without the logs.

### D522: The candidates, and what distinguishes them

| # | Candidate | Evidence for it in a stalled run |
|---|---|---|
| C1 | An address of a host doesn't answer, for example an IPv6 route without connectivity. `HttpURLConnection` waits up to 30 s per attempt; Dart's `HttpClient` tries the addresses concurrently and succeeds | Java stacks of `HTTPFileSource` threads in `connect`; a connection check that fails for one address family and succeeds for the other |
| C2 | The worker threads are blocked elsewhere: in a DNS lookup, a JNI call, or a read that never ends | Java stacks of the worker threads in that call |
| C3 | MapLibre starts no request: its scheduler, its online check or the ambient cache's database waits | No tile action "request started" event after `StyleLoaded`; worker threads idle |
| C4 | One host fails and the other doesn't, for example the terrain source's TileJSON | Per-host checks; `load_vector` loads where `load` stalls |
| C5 | Requests fail and MapLibre retries without reporting: `mln_android_init` failed, or the network security configuration refuses a URL | MapLibre's log with the failures; the log line of `mln_android_init` |

C1 fits the earlier evidence best: few DNS requests, no error within 90 s with 30 s timeouts and retries, Dart's requests succeed, and the Pixel on another network isn't affected. It is a candidate and not a finding.

### D523: The logs

All on the experiment branch, behind test hooks.

- **Map events.** A hook makes the native core write every runtime event of a map to the device's log, with its payload: tile actions with source, tile and operation, source changes, sprite and glyph requests and results, loading failures.
- **MapLibre's log.** `mln_log_set_callback` with every severity, written to the device's log.
- **Java stacks.** A Kotlin hook writes `Thread.getAllStackTraces()` to the device's log. The transfers of MapLibre are Java calls on attached threads, so the stacks show a transfer that waits and in which call.
- **Native thread states.** The name and state of each thread from `/proc/self/task`, for the threads without a Java frame.
- **Addresses.** From Dart: the addresses of the device's network interfaces, and the addresses that each host's name resolves to.
- **Connection checks.** For each host of the style (style, both TileJSON documents, sprite, a glyph range, one tile of each source): a request with Dart's `HttpClient`, a request with `HttpURLConnection` from the Kotlin hook, and a TCP connection to each resolved address on port 443 with a timeout of 5 s. Each line states the duration and the result.
- **When.** Addresses and connection checks at the start, after the first stall and at the end of the test; stacks and thread states after the first stall and 20 s later. The checks at the start leave out the requests with `HttpURLConnection`, and the later ones send them with `Connection: close`: Android's `HttpURLConnection` keeps connections for the process, so a request before the first map could change what MapLibre's first requests find.

Alternative: a packet capture. A cloud session has none.

### D524: At most 8 cloud runs, approved before the first

1. Verify the test and every log on the Pixel first, with the network on and with Wi-Fi and mobile data turned off after the style loaded. The second case must show a stall with the logs of D523, so that a cloud run that stalls has complete logs.
2. Ask the user to approve at most 8 runs, about $2.00.
3. Run `load` until 2 runs stalled, at most 5 runs. If none of the first 4 stalls, stop and ask the user.
4. With the candidate that the stalled runs point to, use the remaining runs for the variant that tests it (`load_vector` for C4, `load_no_cache` for C3).
5. If the cause is a property of the device's network (C1), check it locally before the result is recorded: the same connection checks on the Pixel in a network with the property, if we can make one, or state that it wasn't checked.

A run that doesn't stall is a sample without a result and counts towards the limit.

### D525: The result and the next step

`results.md` of this change has a row per run, the logs' relevant lines for each stalled run, the verdict per candidate of D522, and the cause as far as shown. The change then proposes the fix as its own change, or states why none is possible in mapigrade, and updates entry 14 of `docs-local/open-gaps.md`. If the cause is in mln-rs or the FFI, a draft of a report goes to `docs-local/`, and we post it only with the user's approval.

## Risks / Trade-offs

- [The stall doesn't occur in the approved runs] → Stop after 4 runs without one and ask the user. The rate so far is 5 of 12.
- [The stall needs a step of `playback` that `load` lacks] → `playback`'s preparation stalled before any resize or playback, so the load alone should suffice. If `load` never stalls in 4 runs, run `playback` with the logs of D523 instead.
- [The logs change the timing and hide the stall] → The verbose logs start at the first stall, except the map events and MapLibre's log.
- [The cause is the cloud lab's network and no application user has it] → The result still states which network property stalls a map without an error, and that is a defect in the error reporting.
- [The Java stack hook itself blocks] → It runs on the main thread after the stall is recorded, and the result line is written first.

## Open Questions

- Whether the device lab's network differs between sessions. The address log answers it.
