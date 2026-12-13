import 'dart:io';
import 'dart:isolate';

import 'package:mapigrade/src/symbols/android_symbols_command.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runAndroidSymbols(
    arguments,
    readLock: _readLock,
    output: stdout,
    errors: stderr,
  );
}

/// Reads the lock of the package version that the application resolves.
Future<String> _readLock() async {
  final library = await Isolate.resolvePackageUri(
    Uri.parse('package:mapigrade/mapigrade.dart'),
  );
  if (library == null) {
    throw const FormatException("Can't find the package mapigrade");
  }
  return File.fromUri(library.resolve('../maplibre_ffi.lock'))
      .readAsStringSync();
}
