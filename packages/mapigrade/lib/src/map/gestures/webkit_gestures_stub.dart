import 'dart:ui';

/// Safari's trackpad pinch, which it reports as `gesturestart`,
/// `gesturechange` and `gestureend` events of the page and not to Flutter.
/// Other platforms report no such events.
class WebKitGestures {
  /// Calls [start] with the gesture's position in the Flutter view when a
  /// pinch starts; when it returns true, calls [change] with the cumulative
  /// scale and clockwise rotation in degrees, and [end], and keeps the page
  /// from zooming.
  WebKitGestures({
    required bool Function(Offset position) start,
    required void Function(Offset position, double scale, double rotation)
    change,
    required void Function() end,
  });

  /// Stops calling the callbacks.
  void dispose() {}
}
