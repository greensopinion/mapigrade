## 1. Setup

- [ ] 1.1 Create the branch `experiment-flip8-map-load-stall` from `experiment-adreno-swap-crash` in a new worktree (D520); verify that `playback_offline` passes there on the connected Android phone
- [ ] 1.2 Create `results.md` in this change with a table for the runs and a table of the candidates of D522; verify that each candidate has a row with its evidence

## 2. The test and the logs

- [ ] 2.1 Add the test `load` (D521); verify on the connected phone that it passes and that its result line states the maps that loaded and stalled
- [ ] 2.2 Add the hook that writes every map event with its payload to the device's log, and MapLibre's log (D523); verify on the connected phone that the log of one loaded map has tile actions of both sources, a sprite request and a glyph request
- [ ] 2.3 Add the Kotlin hook for the Java stacks and the native thread states (D523); verify on the connected phone that the log has the `HTTPFileSource` threads, with a Java frame of `HttpURLConnection` while a transfer runs
- [ ] 2.4 Add the address log and the connection checks per host and per address, from Dart and from the Kotlin hook (D523); verify on the connected phone that each host of the style has a line per check with duration and result
- [ ] 2.5 Add the variants `load_vector` and `load_no_cache` (D521); verify on the connected phone that each passes, that `load_vector` logs no request to the terrain source's host, and that `load_no_cache` starts without the cache's files
- [ ] 2.6 Verify the stalled case on the connected phone (D524): turn Wi-Fi and mobile data off after the first style loaded, and verify that the run reports a stall and that its log has every log of D523. Turn the network on again and verify that the phone is online

## 3. Cloud runs

- [ ] 3.1 Ask the user to approve at most 8 cloud runs and the estimated cost (D524); don't start a cloud run before the approval. Verify that `b8q-37` is available
- [ ] 3.2 Run `load` on `b8q-37` until 2 runs stalled, at most 5 runs; verify that `results.md` has a row per run and, for each stalled run, the lines of the stacks, the connection checks and the last map events. If none of the first 4 runs stalls, stop and ask the user
- [ ] 3.3 State in `results.md` the verdict per candidate of D522 after the stalled runs, and choose the variant for the remaining runs; verify that each verdict cites the log lines it rests on
- [ ] 3.4 Run the chosen variant within the limit (D524); verify that `results.md` has its rows
- [ ] 3.5 If the cause is a property of the device's network, check it on the connected phone in a network with that property, or record that it wasn't checked and why (D524)

## 4. Result

- [ ] 4.1 Record the cause as far as the runs show it in `results.md` (D525); verify that the user has read it. If no cause is found, record what was excluded and ask the user how to continue
- [ ] 4.2 Propose the fix as its own change, or record why none is possible in mapigrade; if the cause is in mln-rs or the FFI, write the draft of a report in `docs-local/` and ask the user whether to post it
- [ ] 4.3 Update entry 14 of `docs-local/open-gaps.md` with the result and the follow-up change; verify that the entry names this change
- [ ] 4.4 Commit the test and the hooks on `experiment-flip8-map-load-stall`; verify that `git status` in its worktree lists only `packages/device_tests/infra/.terraform`
