## Context

See proposal.md for the motivation.

- The change is based on `ci-apple-integration-tests` (pull request #37). That change adds `integration-tests.yml` with a `macos` job on `macos-26`, and `scripts/integration_test_runs.sh`, which the three platform scripts source (D352, D353). We removed its `ios-simulator` job after the first run; the iOS simulator script stays for local runs, and the change `ci-ios-simulator-integration-tests` adds the job again on top of this change. Its D353 runs each test file in its own `flutter` call, with a stop after 8 minutes without a test result, a stop after 25 minutes, and a second run of a file in which no test finished.
- The first run of pull request #37 (runs 47553210101 and 47553210060), split into the time before a file's first test result (build, install, start and the first test) and the rest:

  | Job | Runner | Total | Setup | Before first result | Rest |
  |---|---|---|---|---|---|
  | Integration tests, macOS | `macos-26` | 18 min | 1.5 min | 10.6 min (first file 128 s, then 34–53 s per file) | 5.3 min |
  | Integration tests, iOS simulator | `macos-26` | over 37 min | 3.5 min | first file 516 s, then 67–145 s per file | 3–37 s per file, `map_texture_test` 132 s |
  | Integration tests, x86_64 emulator | `ubuntu-24.04` | 24 min | 1.5 min | 7.7 min (first file 224 s, then 17–23 s per file) | 12.2 min, `map_texture_test` 452 s |
  | Consumer build | `macos-26` | 28 min | 3.5 min | Android 7.4, iOS 6.4, macOS 4.9, web and Chrome tests 4.0, notices 0.5 | |

- On the iOS simulator, `polyline_layer_test.dart` reported no result for 8 minutes after its build, was stopped, and ran a second time. The workflows upload evidence only when the job fails.
- `macos_integration_tests.sh` states that one `flutter test` call with several files starts the app of the first file only on macOS. It runs `engines_test.dart` with `flutter drive`, because under `flutter test` the root library is a generated bootstrap in which a second engine on macOS finds no entry point.
- Every test file's `main()` calls `IntegrationTestWidgetsFlutterBinding.ensureInitialized()` and declares its tests, with `setUp`, `tearDown` and `setUpAll` at the top level of `main()`. The thread checks of `map_layer_test.dart` and `map_texture_test.dart` compare the threads after an action with those before it.
- A free account runs at most 5 macOS jobs at the same time, across all its repositories.
- Design numbers continue after D359.

## Goals / Non-Goals

**Goals:**
- The time from a push until the last check finishes, at most about 15 minutes for a pull request that runs every workflow.
- More, shorter jobs where a job is long: a job that waits for a macOS runner starts when another macOS job finishes, and the C++ core job finishes in about 2 minutes.

**Non-Goals:**
- The iOS simulator job; the change `ci-ios-simulator-integration-tests` adds it with bundles and shards. The cause of the `polyline_layer_test.dart` stall on the simulator belongs to that change. D364 makes sure that the next stall leaves evidence.
- Caching Xcode or Gradle build products between runs. The first build of each job stays a fixed cost (about 2.2 minutes on macOS, 3.7 on the emulator, 8.6 on the iOS simulator); we measure it again after this change and decide on a cache then.
- Changing the triggers or path filters of the workflows.
- Running integration tests on more platforms.

## Decisions

### D360. A generated entry file per bundle

The platform scripts run the test files of a call as a bundle: before the call, the script writes `integration_test/bundle.g.dart`, which imports each test file with a prefix and calls each file's `main()` inside `group('<file name>', ...)`, and runs `flutter test` on it. The app builds, installs and starts once per bundle. `setUp`, `tearDown` and `setUpAll` of a file apply to that file's group only. The output and the JSON results name each test as `<file name> <test name>`, so a failure names its file. Git ignores the generated file; its name doesn't match `integration_test/*_test.dart`, so a run without arguments doesn't pick it up as a test file.

`engines_test.dart` always runs in its own call, with `flutter drive` on macOS as today and with `flutter test` on the other platforms, so that its second engine finds its entry point as it does today.

A bundle is the default for local runs too. `BUNDLE=false` runs each file in its own call, as before, for a developer who wants per-file isolation.

Alternatives: `flutter test` with several files, which builds and installs the app for each file, and on macOS starts only the first file's app; a prebuilt app with `--use-application-binary`, whose Dart entry point is still fixed at build time, so it needs the generated entry file anyway; a hand-written entry file, which a new test file can be left out of.

### D361. Run handling per bundle

The limits of D353 apply to a call, and the 8-minute limit counts from the last test result, not only from the start: a call is stopped when no test has finished for 8 minutes. A call is stopped after 45 minutes; the 25 minutes of D353 were for one file. The script runs `flutter test` with the JSON reporter on standard output, which prints each test's start and result as it happens, and `scripts/integration_test_results.py` prints those events as people read them; the file reporter of D353 writes its results only when the call ends. After a call that fails or is stopped, the script reads the events and sorts the files of the bundle:

- a file with a failed test or a failed set-up or tear-down, or with a test that was running when the call ended while another test of the file had passed: failed;
- a file in which no test passed or failed, including one whose first test was running when the call was stopped: runs again in its own call, as the second run of D353;
- the other files: passed.

A test fails only with an error event. When the app ends, the tool reports each test that hadn't run as an error without an error event, and each skipped test as skipped, so neither counts as passed or failed. A bundle that fails to build or start therefore falls back to one call per file, with the same second run as today. A crash in one file reruns the files that the crash kept from running.

Alternative: run the whole bundle again, which repeats tests that passed and can repeat a crash.

### D362. Shards that name their files, with a rest shard

A shard is a job of a matrix that runs some of a platform's test files. Each shard except the last names its files; the last shard runs every test file that no other shard names (`EXCLUDE` in the environment of the script). A new test file runs in the last shard without a change to the workflow, and no test file can be left out.

| Platform | Shard | Files | Estimate | Measured |
|---|---|---|---|---|
| macOS | 1 | `map_texture_test.dart`, `polyline_layer_test.dart` (bundle) | ~7 min | 5.9 min |
| macOS | rest | the other files (bundle), then `engines_test.dart` with `flutter drive` | ~7 min | 6.3 min |
| x86_64 emulator | 1 | `map_texture_test.dart` | ~13 min | 16.3 min |
| x86_64 emulator | rest | the other files (bundle), `engines_test.dart` | ~10 min | 12.7 min |

The measured times are those of the run of pull request #40 on commit `d56d91f`. In that run, the last check finished 16.3 minutes after the push; on the first run of pull request #37 it was about an hour.

After that run, we shortened the pan of "a pan of 600 Flutter frames keeps rendering" in `map_texture_test.dart` to 60 frames: it took 260 of the file's 477 seconds on the emulator, at about 0.5 s per map render in software. We also replaced the named shards with shards by index: with `SHARD=<k>/<n>`, the script runs every n-th test file of the sorted file list, starting with the k-th, and `EXCLUDE` is gone. A workflow that names test files fails or goes out of balance when files are added, renamed or removed. We keep each test file short instead of giving a long file a shard of its own. The emulator runs 3 shards, macOS 2.

We chose the files by the test times of the first run of pull request #37 and revise them when a shard takes more than 5 minutes longer than another shard of its platform.

Each shard's check name and evidence artifact name include the shard, for example `Integration tests on macOS (1)`.

Alternatives: shards by a hash or an index of the file name, which can't keep `map_texture_test.dart` on a shard of its own; a separate workflow per shard, which repeats the setup steps, the triggers and the concurrency group in each file.

### D363. Consumer build in four jobs

`consumer-build.yml` replaces its `macos` job with:

| Job | Runner | Steps | Estimate | Measured |
|---|---|---|---|---|
| Android build | `ubuntu-24.04` | NDKs and CMake, Gradle cache, `consumer_build.sh … android` | ~10 min | 5.5 min |
| iOS build | `macos-26` | `consumer_build.sh … ios` | ~11 min | 5.9 min |
| macOS build | `macos-26` | `consumer_build.sh … macos` | ~9 min | 9.2 min |
| Web build | `ubuntu-24.04` | `consumer_build.sh … web`, the two Chrome tests, `fetch_ffi_release.sh` and the notices test | ~7 min | 3.5 min |

The Android build needs no Mac: the emulator job already builds the test harness's APK on `ubuntu-24.04`. The Gradle cache keys get a prefix per job (`gradle-consumer-` and `gradle-harness-`), so that the two Linux jobs don't restore each other's dependencies. Each job runs `consumer_build.sh` with its own platforms, which already builds only the platforms that it is given.

With this split and D362, a pull request that runs every workflow starts 5 macOS jobs: the C++ core tests, the iOS and macOS consumer builds, and two macOS integration test shards.

Alternative: one job for the iOS and macOS builds (about 15 minutes), which saves a macOS job and makes that job the longest of the run.

### D364. Evidence of a second run

The script keeps the working files of each call (JSON results and verbose log) in `build/integration-test-runs/` and copies to `build/integration-test-evidence/` only the evidence of a failed file and of a file before its second run, as `save_evidence` does today. The upload step runs with `if: always()` and `if-no-files-found: ignore`, so a run that passed after a second run still keeps the evidence of the first run.

Alternative: upload only on failure, as today, which loses the evidence of a stall that passed on its second run.

## Risks / Trade-offs

- [A test file leaves state behind, and a test of a later file in its bundle fails] → The failure names the later file. We find the file that left the state with `BUNDLE=false` and fix it; we don't move the file out of the bundle as a workaround.
- [A stall in a bundle costs 8 minutes plus a second run of the files that hadn't run] → The same 8 minutes as a stall today; the second runs are per file, as today.
- [Shard times drift as tests are added to the rest shards] → D362 states when to revise the files of a shard. Since the shards by index, we shorten a test file that makes its shard much longer than the others.
- [Two pull requests that run CI at the same time need 10 macOS jobs, and `ci-ios-simulator-integration-tests` adds more] → Jobs wait in the queue and start as other macOS jobs finish. The goals hold for one pull request at a time.
- [The Android consumer build behaves differently on Linux] → The emulator job already builds the plugin on `ubuntu-24.04` with the same NDKs; the first run of this change shows whether the release APK build differs.

## Migration Plan

The change is a pull request stacked on #37. Its first run measures every job; we compare it with the table in Context and revise D362's files when a shard misses the estimate by more than 5 minutes. Rollback is a revert of the pull request.
