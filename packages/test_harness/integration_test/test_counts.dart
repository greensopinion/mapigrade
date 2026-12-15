// Fails a test file whose tests didn't run (design D532 of the
// run-skipped-web-tests change). The binding reports success when a setUp or
// a setUpAll failed, because it records a test only when its body runs.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/common.dart';
import 'package:integration_test/integration_test.dart';

/// The key of [IntegrationTestWidgetsFlutterBinding.reportData] with the
/// counts, which test_driver/integration_test.dart requires.
const testCountsKey = 'testCounts';

/// Initializes the binding and registers the checks of the counts. Call it
/// first in a test file's main, instead of
/// [IntegrationTestWidgetsFlutterBinding.ensureInitialized].
///
/// With `flutter test`, which reports each test itself, the binding exists
/// before main runs, and the function returns it without the checks.
IntegrationTestWidgetsFlutterBinding initializeBinding() {
  if (_binding == null && _bindingExists()) {
    return IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  }
  final binding = _binding ??= _CountingBinding();
  var ended = 0;
  var startedBefore = 0;
  setUpAll(() => startedBefore = binding.started);
  tearDown(() => ended++);
  // Registered after the binding's tearDownAll, so it runs before it.
  tearDownAll(() {
    final ran = binding.started - startedBefore;
    binding.reportData ??= <String, dynamic>{};
    binding.reportData![testCountsKey] = {'ended': ended, 'ran': ran};
    final failure = testCountsFailure(ended: ended, ran: ran);
    if (failure != null) {
      binding.results['(test counts)'] = Failure('(test counts)', failure);
    }
  });
  return binding;
}

/// The failure for a file in which [ended] tests ended and [ran] of them ran
/// their body, or null if every test that ended ran.
@visibleForTesting
String? testCountsFailure({required int ended, required int ran}) {
  if (ran == 0) {
    return 'the file ran no test: $ended tests ended, and none of them ran; '
        'a setUpAll or a setUp failed, or every test is skipped';
  }
  if (ran < ended) {
    return '$ended tests ended, but $ran of them ran; '
        'a setUp failed for ${ended - ran}';
  }
  return null;
}

_CountingBinding? _binding;

bool _bindingExists() {
  try {
    WidgetsBinding.instance;
    return true;
  } on Object {
    return false;
  }
}

/// Counts the test bodies that started. The binding's results can't count
/// them: two tests with the same name have one result.
class _CountingBinding extends IntegrationTestWidgetsFlutterBinding {
  int started = 0;

  @override
  Future<void> runTest(
    Future<void> Function() testBody,
    VoidCallback invariantTester, {
    String description = '',
    @Deprecated('Use the timeout parameter of testWidgets.') Duration? timeout,
  }) {
    started++;
    return super.runTest(testBody, invariantTester, description: description);
  }
}
