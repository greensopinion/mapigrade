import 'dart:ui';

/// Page events that a browser doesn't report to Flutter: Safari's trackpad
/// pinch, as `gesturestart`, `gesturechange` and `gestureend` events,
/// `contextmenu`, and Firefox's Ctrl-click on macOS, which has no
/// `pointerdown`. Other platforms report no such events.
class BrowserEvents {
  /// Calls [gestureStart] with a pinch's position in the Flutter view when
  /// it starts; when it returns true, calls [gestureChange] with the
  /// cumulative scale and clockwise rotation in degrees, and [gestureEnd],
  /// and keeps the page from zooming. Where [hitsMap] returns true, keeps
  /// the browser from showing its context menu, and gives Flutter the
  /// `pointerdown` that Firefox leaves out of a Ctrl-click.
  BrowserEvents({
    required bool Function(Offset position) gestureStart,
    required void Function(Offset position, double scale, double rotation)
    gestureChange,
    required void Function() gestureEnd,
    required bool Function(Offset position) hitsMap,
  });

  /// Stops listening.
  void dispose() {}
}
