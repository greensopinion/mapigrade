# Results

## Build

Every run uses the branch `experiment-flip8-map-load-stall` (worktree `mapigrade-experiment-flip8-map-load-stall`), which starts at `b07ab03` of `experiment-adreno-swap-crash`, with the hosted FFI build `maplibre-native-ffi-6d1a5ed-2` of mapigrade's pin (mln-rs `5674e95a8`).

## The test

`load` (D521) shows a map of the page's size with the style of `playback`, at the overview camera of `playback` (zoom 10.5, pitch 0), which is the camera of every stall in the earlier runs. The style has the terrain source, the hillshade layer and the root property `terrain`. The test waits at most 20 s until the map reported an idle event and rendered no frame for 500 ms, disposes the map, and repeats for 100 s. The test passes with stalled maps; its result line states the numbers.

Differences from D523, decided while applying:

- The checks at the start leave out the requests with `HttpURLConnection`. Android's `HttpURLConnection` keeps connections for the process, so a request before the first map could change what MapLibre's first requests find. The checks after the first stall and at the end of the test include them, with the header `Connection: close`.
- The checks also run at the end of each test, so that a run without a stall has the lines of every check.
- `loadTest` has a `loadLimit` parameter (20 s by default), and the test file `load_short_limit` sets it to 600 ms. Task 2.6 needed it: turning the network off produced no stall on the connected phone.

## Checks on the connected phone

Pixel 4a (5G), Adreno 620.

| Check | Task | Result |
|---|---|---|
| `playback_offline` | 1.1 | passed: 43 cycles, 9 maps, 464 windows, 4698 frames, 0 failed loads in 120 s |
| `load` | 2.1 | passed: `62 maps loaded, 0 stalled, 0 errors in 101 s`. A map loaded in 1.1 to 1.8 s with 28 to 62 frames |
| Map events and MapLibre's log in the log of `load` | 2.2 | per map: `style loaded`, `source changed` for `openmaptiles` and for `terrain`, `sprite requested` and `sprite loaded` with the sprite's URL, `glyphs requested` and `glyphs loaded` with range and fonts, tile actions of both sources (requested from cache or network, loaded, parse started, parse ended, cancelled), `frame finished` with `partial` or `full`, `loading finished`, `idle`. MapLibre's log has 2 kinds of lines: `GPU identified renderer=Adreno (TM) 620` once, and the warning below once per map |
| Java stacks and thread states, `load_threads` | 2.3 | passed: 89 maps. Each of the 3 thread logs while the first map loaded has 16 threads `HTTPFileSource` in the native list, and 32 Java stacks in all contain `HttpURLConnectionImpl`, e.g. `SocketInputStream.socketRead0 < ... < HttpURLConnectionImpl.getResponseCode`. The Java name of such a thread is `Thread-<n>`, not `HTTPFileSource`: recognize a transfer by its frames. The kernel's thread name has 15 characters, so the native list has `HTTPFileSource ` without the index |
| Addresses and connection checks in the log of `load` | 2.4 | `check start`: 3 interfaces with their addresses; 3 IPv4 addresses per host and no IPv6 address; a TCP line per address (`connected in 27 ms` to `31 ms`); an `HttpClient` line for each of the 7 URLs (HTTP 200 in 141 to 241 ms, with the address that answered). `check end`: the same and, per host, an `InetAddress` line with the platform resolver's addresses in its order, and a `HttpURLConnection` line for each of the 7 URLs (HTTP 200 in 83 to 185 ms) |
| `load_vector` | 2.5 | passed: 101 maps loaded, 0 stalled. The log has no line with `mapterhorn` and no event of the source `terrain`; the checks name only `tiles.openfreemap.org` |
| `load_no_cache` | 2.5 | passed: 91 maps loaded, 0 stalled. The log has `cache: deleted [mapigrade.db (2363392 bytes)] ...; files now: []` before the first map, and the first map's tile actions are `requested from network` |
| Network off after the first style loaded, `load_no_cache` | 2.6 | Wi-Fi and mobile data went off 2 s before map 0 was created. The run reported no stall: `109 maps loaded, 0 stalled, 0 errors`. Each tile request failed at once (`MapLibre log ... Failed to load a tile ... error=Unable to resolve host "tiles.openfreemap.org": No address associated with hostname`), and each map then became idle within 0.9 s. A network that is off is therefore not the stall, and the method of D524 can't produce one on this phone. The test also counted no error for these maps, because a failed tile is no map load error. The phone was online afterwards (ping to `tiles.openfreemap.org`, 0 % loss) |
| Stalled case, `load_short_limit` | 2.6 | Added for this check: `load_no_cache` with a load limit of 600 ms instead of 20 s, so every map counts as stalled while its transfers run. Passed: `first stall at map 0`, `0 maps loaded, 149 stalled`. The log has `map 0 stalled: ... events {CameraSettled: 2, StyleLoaded: 1}, MapLibre's network status: online`, 46 `threads stall: Java` lines, 73 `threads stall: native` lines, 95 `threads stall+20s` lines, the `check stall` lines of every kind (interface, addresses, `InetAddress`, TCP, `HttpClient` and `HttpURLConnection`, HTTP 200 for the 7 URLs), the map events and MapLibre's log |

### MapLibre can't register its network callback

Every runtime logs this warning, on the Pixel with every test:

```
MapLibre log, severity 2, event 0, code -1: Could not register Android default network callback (check ACCESS_NETWORK_STATE permission) error=Java exception was thrown
```

The manifest of `packages/mapigrade` declares `INTERNET` and not `ACCESS_NETWORK_STATE`. mln-rs (`storage/network_monitor/android.rs`) then starts no network monitor and assumes that the device is online, which is why `networkStatusForTesting` returned `online` in every earlier run. MapLibre therefore doesn't learn that a network was lost or that the default network changed, and doesn't retry failed requests at once when the network changes. The earlier runs didn't show the line because they didn't set a log callback with every severity. Whether this relates to the stall is open; the cloud runs show it. It is a defect of mapigrade either way, and needs its own change.

## Candidates

The candidates of D522, with the evidence that a stalled run must show for each. The verdicts rest on the stalled cloud runs 1 and 4 and on runs 2 and 3, which didn't stall.

| # | Candidate | Evidence for it in a stalled run | Verdict |
|---|---|---|---|
| C1 | An address of a host doesn't answer, for example an IPv6 route without connectivity. `HttpURLConnection` waits up to 30 s per attempt; Dart's `HttpClient` tries the addresses concurrently and succeeds | `threads stall` lines of `HTTPFileSource` threads with a Java frame in `connect`; `check stall TCP` lines that fail for the addresses of one family and connect for the other; `check stall HttpURLConnection` lines that fail or take seconds while `check stall HttpClient` lines state HTTP 200 | **The cause.** Runs 1 and 4: each IPv6 address of both hosts fails (`check start TCP: failed: ... Connection timed out ... in 5001 ms`), each IPv4 address connects; `threads stall` has 4 Java threads in `HttpURLConnectionImpl.getResponseCode < ... < Socket.connect`; `check stall HttpURLConnection: HTTP 200 ... in 30247 ms` (3 attempts of 10 s, then IPv4); `check stall HttpClient: HTTP 200 ... from 104.26.6.23 in 221 ms`. Runs 2 and 3, where each IPv6 address connects, have no stall |
| C2 | The worker threads are blocked elsewhere: in a DNS lookup, a JNI call, or a read that never ends | `threads stall` and `threads stall+20s` lines of the `HTTPFileSource` threads in that call, the same in both | Excluded. The threads that wait are in `Socket.connect`, which is C1. Name lookups took 3 to 6 ms (`check stall InetAddress: ... in 4 ms`), and no stack is in a lookup or a read |
| C3 | MapLibre starts no request: its scheduler, its online check or the ambient cache's database waits | no `tile action: requested from network` event after `style loaded`; `HTTPFileSource` threads without a transfer frame; `load_no_cache` loads where `load` stalls | Excluded. MapLibre started the requests: 4 of its threads are in a transfer at the stall, and its network status is `online`. Map 0 has no tile action because the TileJSON of its sources hasn't arrived |
| C4 | One host fails and the other doesn't, for example the terrain source's TileJSON | `check stall` lines that fail for one host only; tile actions of one source only; `load_vector` loads where `load` stalls | Excluded. Both hosts behave the same: 3 IPv6 addresses that fail and 3 IPv4 addresses that connect, and the checks return HTTP 200 for the URLs of both |
| C5 | Requests fail and MapLibre retries without reporting: `mln_android_init` failed, or the network security configuration refuses a URL | `MapLibre log` lines with the failures; the line `mln_android_init failed` | Excluded. The stalled runs have no `MapLibre log` line other than the network callback warning and `GPU identified`, and no `mln_android_init failed` line. The same URLs return HTTP 200 through `HttpURLConnection`, so the network security configuration refuses none |

## Cloud runs

Galaxy Z Flip8, `b8q-37`. The limit is 8 runs (D524). A run that doesn't stall is a sample without a result and counts towards the limit.

| Run | Test | Session | Maps loaded | Maps stalled | Result |
|---|---|---|---|---|---|
| 1 | `load` | `session-cef842f6` | 48 | 1 (map 0) | stalled. IPv6 without connectivity, see below |
| 2 | `load` | `session-1dcf407f` | 107 | 0 | no stall. Each IPv6 address connected (`check start TCP: connected in 4 ms` to `7 ms`); map 0 loaded in 1522 ms |
| 3 | `load` | `session-8b7b5ba7` | 104 | 0 | no stall. Each IPv6 address connected (`check start TCP: connected in 5 ms` to `8 ms`); map 0 loaded in 1170 ms. The phone's IPv6 prefix was `2001:4860:101d:fe07`, in runs 1 and 2 `2001:4860:1022:fe03` |
| 4 | `load` | `session-12005bb9` | 51 | 1 (map 0) | stalled, as run 1. IPv6 prefix `2001:4860:101d:fe07`, the prefix of run 3 |
| 5 | `load_wait` | `session-a22aac3b` | 105 | 0 | no stall, so no result for the variant. Each IPv6 address connected in 15 to 20 ms. IPv6 prefix `2001:4860:101d:fe02` |
| 6 | `load_wait` | `session-14756343` | 9 | 1 (map 0) | stalled. Map 0 loaded 91 s after its creation without any request of the test through `HttpURLConnection`; see below |

### Run 1, stalled

The lines are from `build/device-tests/cloud/session-cef842f6/job-000/execution-000/logcat.txt` in the worktree.

- **Addresses.** `wlan0` had two global IPv6 addresses (`2001:4860:1022:fe03:...`) and `10.12.239.250`. Each host resolved to 3 IPv6 addresses followed by 3 IPv4 addresses: `check start addresses: 2606:4700:20::681a:717 2606:4700:20::ac43:4a38 2606:4700:20::681a:617 104.26.6.23 172.67.74.56 104.26.7.23 in 3 ms, tiles.openfreemap.org`. `check stall InetAddress` has the same order.
- **TCP.** Each of the 6 IPv4 addresses connected in 23 to 27 ms. Each of the 6 IPv6 addresses failed: `check start TCP: failed: SocketException: Connection timed out ... in 5001 ms, tiles.openfreemap.org 2606:4700:20::681a:717 port 443`. The same at the stall.
- **`HttpClient`.** HTTP 200 for the 7 URLs in 220 to 628 ms, each from an IPv4 address.
- **`HttpURLConnection`.** HTTP 200 for the 7 URLs, each after 30.2 s: `check stall HttpURLConnection: HTTP 200, 43311 bytes in 30247 ms, https://tiles.openfreemap.org/styles/liberty`. The check sets a connect timeout of 10 s, so 30 s is 3 failed attempts, one per IPv6 address, before the first IPv4 address.
- **Map events.** Map 0 had `loading started`, `sprite requested` and `style loaded` at 19:09:10.427 and no `source changed`, no tile action and no `sprite loaded` until the test disposed it at 19:10:00. The stall line: `map 0 stalled: not loaded within 20000 ms, 33 frames, the last 19686 ms ago, events {CameraSettled: 2, StyleLoaded: 1}`.
- **Stacks.** `threads stall` at 19:09:30 has 4 Java threads in `HttpURLConnectionImpl.getResponseCode < ... < RealConnection.connectSocket < ... < Socket.connect < ... < IoBridge.connect < IoBridge.isConnected < Linux.poll`, and 16 native threads `HTTPFileSource` in state S. The 4 requests are those that a map makes before its tiles: the sprite's two files and the TileJSON of the two sources.
- **MapLibre's log.** No line about a request. mln-rs sets connect and read timeouts of 30 s (`http_url_connection_transport.rs`, `TIMEOUT_MILLISECONDS`), so its first requests reach an IPv4 address after 90 s, later than the 20 s limit of the test.
- **After the stall.** Maps 1 to 48 loaded, map 1 in 2378 ms, starting 0.1 s after the `HttpURLConnection` checks had returned. We haven't verified why. The likely reason is that Android's `HttpURLConnection` (OkHttp) records the routes that failed for the process and tries them last, and that the checks' failed attempts recorded the IPv6 routes.
- **`threads stall+20s`** was logged at 19:10:20, after the 30 s of checks, when maps loaded again. It has no thread in a connect. We changed the test after this run so that the 20 s start before the checks.

### Run 4, stalled

The lines are from `build/device-tests/cloud/session-12005bb9/job-000/execution-000/logcat.txt`. The run repeats run 1: each IPv6 address timed out at the start and at the stall, map 0 had no event after `style loaded` (19:31:15.566), `threads stall` has 4 Java threads in `Socket.connect` and 16 native threads `HTTPFileSource`, `HttpClient` returned HTTP 200 from IPv4 addresses in about 0.3 s, and each `HttpURLConnection` check returned HTTP 200 after 30.3 to 30.5 s. `threads stall+20s`, logged at 19:31:55 during the checks, has 11 threads in `Socket.connect`: the 4 of MapLibre, 20 s after the stall, and the 7 of the checks. Map 1 loaded 2.6 s after the checks had returned, and maps 2 to 51 after it.

### The variant for the remaining runs

`load_wait` (task 3.4) tests two things that runs 1 and 4 can't show, because the `HttpURLConnection` checks at the stall make their own failed attempts:

1. whether the stalled map loads without them after about 90 s, which is 3 addresses with the connect timeout of 30 s that mln-rs sets;
2. whether Android then tries the addresses that failed last, so that later requests don't wait. The checks at the end of the test show it: `check end HttpURLConnection` lines within a second.

After the first stall, the variant makes no request with `HttpURLConnection`, waits up to 100 s for the stalled map, and logs `map 0, <n> s after its creation: loaded` or `not loaded`. With the user's agreement we run it at most twice and skip the fifth run of `load`, since two runs of `load` stalled.

### Run 6, the variant, stalled

The lines are from `build/device-tests/cloud/session-14756343/job-000/execution-000/logcat.txt`.

- Each IPv6 address timed out at the start, at the stall and at the end of the test (`check end TCP: failed`, 6 lines). IPv6 prefix `2001:4860:101d:fe07`.
- `map 0 stalled: not loaded within 20000 ms, 32 frames, the last 19686 ms ago, events {CameraSettled: 2, StyleLoaded: 1}`. `threads stall` (19:49:26) and `threads stall+20s` (19:49:46) each have 4 Java threads in `Socket.connect`.
- The checks at the stall made no `HttpURLConnection` request (`check stall: done in 5006 ms`).
- `map 0, 91 s after its creation: loaded, events {CameraSettled: 2, StyleLoaded: 1, MapIdle: 1}` at 19:50:37. `threads after wait` has no thread in `Socket.connect`. This confirms the 90 s: 3 IPv6 addresses with the connect timeout of 30 s of mln-rs.
- Maps 1 to 9 then loaded in 880 to 1479 ms each.
- `check end HttpURLConnection`: HTTP 200 for the 7 URLs in 44 to 427 ms, with `Connection: close`, while the IPv6 addresses still timed out. So after the first fallback, new connections of the process don't wait for the IPv6 addresses. The likely mechanism is that Android's OkHttp records the routes that failed and tries them last. We haven't read its code.

The variant used 2 runs (5 and 6). The cloud runs ended at 6 of the 8 that the user approved.

## Check on the connected phone in such a network (task 3.5)

Not checked. The cause is a property of the device's network: IPv6 addresses on which a TCP connection is neither established nor refused. The connected phone's Wi-Fi gives it no global IPv6 address, and the name lookups there return IPv4 addresses only, so the phone can't show the stall. A check needs a network that advertises IPv6 and drops its packets, which we don't have. Run 6 measured on the cloud device what the check would have shown.

## The cause (task 4.1)

**The stall is 3 connection attempts of 30 s each to IPv6 addresses, made one after the other by Android's `HttpURLConnection`, on a network where a TCP connection to an IPv6 address is neither established nor refused.**

- The device lab's Wi-Fi gives the phone two global IPv6 addresses. In 3 of 6 sessions (runs 1, 4 and 6), no TCP connection to any IPv6 address of the tile hosts was established within 5 s, while each IPv4 address connected in about 25 ms. In the other 3 sessions (runs 2, 3 and 5) each IPv6 address connected within 20 ms and no map stalled.
- `tiles.openfreemap.org` and `tiles.mapterhorn.com` each resolve to 3 IPv6 addresses followed by 3 IPv4 addresses.
- mln-rs requests through `HttpURLConnection` on Android, with a connect timeout of 30 s (`TIMEOUT_MILLISECONDS` in `http_url_connection_transport.rs`). `HttpURLConnection` tries the addresses in order and waits for each. The first requests of a process to a host therefore take 90 s. Run 6 measured it: map 0 loaded 91 s after its creation.
- During that time a map has its style and no sprite, TileJSON or tile. MapLibre reports no error and logs nothing, because no request has failed yet.
- After the first fallback to IPv4, new connections of the process don't wait (run 6: maps 1 to 9 in 0.9 to 1.5 s, `check end HttpURLConnection` within 0.5 s).
- A request that is cancelled during the connect keeps its worker thread until it has tried every address (the comment in `exchange`: "A connection that hasn't connected yet ignores `disconnect`"). This explains the earlier `playback` runs, in which maps that were replaced after 15 s never loaded: each new map started 4 more requests that waited.
- Dart's `HttpClient`, `NSURLSession`, browsers and mln-rs's ureq transport (`HappyEyeballsConnector`, commit `68cd61d34`) connect to the addresses concurrently, which is why the test's own requests succeeded and why iOS, macOS and the web aren't affected.

Not the cause: the device, its GPU or driver, the style, the terrain source, the ambient cache, and the missing `ACCESS_NETWORK_STATE` permission (the stall occurs while MapLibre's status is online, which is also what a registered callback would report).

Reported as maplibre/mln-rs#1875 on 2026-12-13; the text is in `docs-local/mln-rs-issue-android-sequential-connect.md`.

Cost: 6 cloud runs, 110 to 140 s of device time each, about $1.50 at $0.119 per minute.

The user read this section on 2026-12-13 and confirmed it.

## The fix (task 4.2)

No change is proposed in mapigrade. The user decided on 2026-12-13 to wait for the fix in mln-rs (maplibre/mln-rs#1875) and to adopt it with an FFI update. The alternative, serving Android's requests in mapigrade through `mln_runtime_set_resource_provider`, was considered and not chosen. The missing `ACCESS_NETWORK_STATE` permission is recorded in entry 14 of `docs-local/open-gaps.md` and has no change yet.
