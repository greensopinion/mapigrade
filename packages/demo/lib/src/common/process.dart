// The process calls of the screenshot and recording modes, which run only
// on macOS. On web, the modes are off.
export 'process_io.dart' if (dart.library.js_interop) 'process_web.dart';
