// Runs the device tests with `flutter drive`, writes the images that they
// report to build/device-tests/images/, and prints the failures.
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  writeResponseOnFailure: true,
  responseDataCallback: (data) {
    final dir = Directory('build/device-tests/images')
      ..createSync(recursive: true);
    for (final MapEntry(:key, :value) in (data ?? {}).entries) {
      if (key == 'failures') {
        (value as List).forEach(stdout.writeln);
        continue;
      }
      File('${dir.path}/$key.png')
          .writeAsBytesSync(base64Decode(value as String));
    }
  },
);
