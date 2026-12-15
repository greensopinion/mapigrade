// Driver for running the integration tests with `flutter drive`, which works
// on a wirelessly connected iPhone where `flutter test` can't start the app:
//
//   flutter drive -d <device> --driver=test_driver/integration_test.dart \
//     --target=integration_test/map_texture_test.dart
//
// It fails a file that doesn't report the counts of initializeBinding() in
// integration_test/test_counts.dart (design D532 of the run-skipped-web-tests
// change). The driver runs on the host, so it can't import that file.
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  responseDataCallback: (data) async {
    if (data?['testCounts'] == null) {
      stderr.writeln(
        'The test file reported no test counts: call initializeBinding() of '
        'integration_test/test_counts.dart first in its main',
      );
      exit(1);
    }
    await writeResponseData(data);
  },
);
