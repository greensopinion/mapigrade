import 'web/web_runtime.dart';

/// Whether a map can be created on this page: the package has browser
/// modules, and the browser has WebGPU or WebGL2 (design D453 of the
/// add-web-map change).
bool get nativeLibraryAvailable => webMapSupported;
