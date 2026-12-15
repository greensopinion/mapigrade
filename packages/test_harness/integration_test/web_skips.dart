// Skips of the tests that can't run on web (task 4.1 of the add-web-map
// change).
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// The reason for a test that uses the native core's test hooks.
const nativeHooks = 'the test uses the native test hooks';

/// The reason for a test that runs an HTTP server in the app.
const appServer = 'the test runs an HTTP server in the app';

/// The reason for a test that reads the map's pixels from a capture of the
/// widget tree, which doesn't contain the map's canvas element on web.
const mapPixels = 'a capture of the widget tree has no map pixels on web';

/// The reason for a test that loads a PMTiles asset: the server of
/// `flutter drive` on web answers a range request with the whole file, and
/// the map rejects that answer.
const pmtilesAsset =
    'the debug web server ignores the HTTP range requests that PMTiles needs';

/// Whether the app runs on Android, iOS or macOS; false on web.
bool get onAndroid => !kIsWeb && Platform.isAndroid;
bool get onIOS => !kIsWeb && Platform.isIOS;
bool get onMacOS => !kIsWeb && Platform.isMacOS;

/// On web, marks the running test skipped for [reason] and returns true.
bool skipOnWeb(String reason) {
  if (!kIsWeb) return false;
  markTestSkipped(reason);
  return true;
}
