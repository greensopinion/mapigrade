import 'dart:js_interop';
import 'dart:typed_data';

bool get isAndroid => false;

String get operatingSystem => 'web';

// ignore: avoid_print
void writeOut(String line) => print(line);

// ignore: avoid_print
void writeError(String line) => print(line);

Future<void> flushError() async {}

Future<void> flushOut() async {}

Never exitProcess(int code) =>
    throw UnsupportedError('the process can\'t exit on web');

Future<String> writeTemporaryFileOnce(String path, Uint8List bytes) =>
    throw UnsupportedError('no files on web');

@JS('navigator.userAgent')
external String get _userAgent;

@JS('crossOriginIsolated')
external bool? get _crossOriginIsolated;

@JS('location.assign')
external void _assign(String url);

Map<String, Object> browserConditions() => {
  'userAgent': _userAgent,
  'crossOriginIsolated': _crossOriginIsolated ?? false,
};

void loadPage(String url) => _assign(url);
