// Reports what the maps did when a test times out, to find the cause of an
// intermittent failure.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/testing.dart';

/// Records the events of the maps of each test. Call it in a test file's main.
void recordMapEvents() {
  setUp(() => setTraceForTesting(true));
  tearDown(() => setTraceForTesting(false));
}

/// Fails the test because of a timeout while waiting for [what], with the
/// maps' [errors] and recorded events.
Never failTimedOut(String what, {List<Object> errors = const []}) {
  addTraceForTesting('timed out');
  fail(
    [
      'timed out waiting for $what',
      if (errors.isNotEmpty) 'errors: ${errors.join(', ')}',
      'map events:',
      traceForTesting(),
    ].join('\n'),
  );
}
