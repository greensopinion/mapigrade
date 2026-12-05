## 1. Bundles

- [x] 1.1 Generate `integration_test/bundle.g.dart` in `scripts/integration_test_runs.sh` from the files of a call, each file's `main()` in a group named after the file, and add the file to the test harness's `.gitignore` (D360); verify with `bash -n`, with `flutter analyze --fatal-infos` on a generated file, and that `git status` doesn't list it
- [x] 1.2 Run the files of a call as one bundle, `engines_test.dart` in its own call, and each file in its own call with `BUNDLE=false` (D360); verify with a local macOS run of `notices_test.dart`, `resource_test.dart` and `engines_test.dart`, checking that the output names each test with its file and that the app builds twice
- [x] 1.3 Apply D361: the 8-minute limit from the last test result, the 45-minute limit per call, and sorting the files of a failed or stopped call into failed, second run and passed; verify with local macOS runs of a bundle in which one file is made to fail, one file is made to hang, and one file is made to exit the app, checking each file's outcome and the summary line
- [x] 1.4 Keep the working files in `build/integration-test-runs/` and only evidence in `build/integration-test-evidence/` (D364); verify that after a passing local run the evidence directory is empty, and after the runs of 1.3 it has the evidence of the failed file and of the file before its second run
- [x] 1.5 Add `EXCLUDE` to the platform scripts (D362); verify with a local run that lists the files it runs with `EXCLUDE` set to two files

## 2. Workflows

- [x] 2.1 Make the `macos` job of `integration-tests.yml` a matrix of two shards with the files of D362, a check name and artifact name per shard, and the upload with `if: always()` and `if-no-files-found: ignore` (D364); verify with `actionlint` if it is installed. actionlint isn't installed; both workflow files parse as YAML
- [x] 2.2 Make the `android-x86_64` job of `consumer-build.yml` a matrix of two shards with the files of D362, an artifact name per shard, the upload of D364 and the Gradle cache prefix `gradle-harness-` (D363); verify with `actionlint` if it is installed. actionlint isn't installed; both workflow files parse as YAML
- [x] 2.3 Replace the `macos` job of `consumer-build.yml` with the four jobs of D363, the Android job with the Gradle cache prefix `gradle-consumer-`; verify with `actionlint` if it is installed. actionlint isn't installed; both workflow files parse as YAML
- [x] 2.4 Push the branch and open a pull request with base `ci-apple-integration-tests` (ask first); verify that each new job and shard passes, and record each job's time in the tables of D362 and D363 next to the estimate
- [x] 2.5 Where a shard takes more than 5 minutes longer than another shard of its platform, move files between the shards (D362); verify on the next run. No shard was: the emulator's shard 1 took 3.6 minutes longer than its rest shard, and the macOS shards differed by 0.4 minutes

## 3. Documentation

- [x] 3.1 Update `CONTRIBUTING.md` where it describes the integration test scripts: bundles, `BUNDLE=false`, `EXCLUDE`, the evidence of a second run, and the shards; verify by reading the section against the scripts and workflows
- [x] 3.2 Update the header comments of `scripts/integration_test_runs.sh` and the platform scripts for D360, D361 and D364, and the comment in `macos_integration_tests.sh` about several files in one call; verify by reading them against the code
- [x] 3.3 Verify the change with `openspec validate faster-ci-runs --strict`
