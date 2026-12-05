/// Whether the tests run on a CI runner, from `--dart-define=CI_RUNNER=true`,
/// which the integration test scripts pass when `CI_RUNNER=true` is in their
/// environment (design D355 of the ci-apple-integration-tests change).
///
/// Use it only for a timing threshold that fails on a runner because the
/// runner renders more slowly than a development machine, and state the value
/// measured on the runner where the threshold is chosen.
const onCiRunner = bool.fromEnvironment('CI_RUNNER');
