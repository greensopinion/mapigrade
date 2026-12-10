// The test hooks of the native core. On web, each hook throws an
// UnsupportedError.
export 'hide_for_testing.dart';
export 'test_hooks_ffi.dart' if (dart.library.js_interop) 'test_hooks_web.dart';
