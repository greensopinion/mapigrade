import 'dart:io';
import 'dart:typed_data';

/// Whether the app runs on Android.
bool get isAndroid => Platform.isAndroid;

/// The name of the operating system.
String get operatingSystem => Platform.operatingSystem;

/// Writes [line] to standard output.
void writeOut(String line) => stdout.writeln(line);

/// Writes [line] to standard error.
void writeError(String line) => stderr.writeln(line);

/// Waits until standard error is written.
Future<void> flushError() => stderr.flush();

/// Waits until standard output is written.
Future<void> flushOut() => stdout.flush();

/// Ends the process with [code].
Never exitProcess(int code) => exit(code);

/// Writes [bytes] to [path] under the temporary directory unless the file
/// exists, and returns the directory as a `file://` URL.
Future<String> writeTemporaryFileOnce(String path, Uint8List bytes) async {
  final file = File('${Directory.systemTemp.path}/$path');
  if (!file.existsSync()) {
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }
  return Uri.directory(Directory.systemTemp.path).toString();
}

/// The browser's user agent and whether the page is cross-origin isolated;
/// empty outside a browser.
Map<String, Object> browserConditions() => const {};

/// Loads [url] in place of the page. Only on web.
void loadPage(String url) =>
    throw UnsupportedError('there is no page outside a browser');
