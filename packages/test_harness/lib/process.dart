// The process calls of the harness's benchmarks and logs. On web, output goes
// to the browser console, and the process can't exit or write files.
export 'process_io.dart' if (dart.library.js_interop) 'process_web.dart';
