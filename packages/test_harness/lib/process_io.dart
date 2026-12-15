import 'dart:io';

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

/// The browser's user agent and whether the page is cross-origin isolated;
/// empty outside a browser.
Map<String, Object> browserConditions() => const {};

/// Loads [url] in place of the page. Only on web.
void loadPage(String url) =>
    throw UnsupportedError('there is no page outside a browser');
