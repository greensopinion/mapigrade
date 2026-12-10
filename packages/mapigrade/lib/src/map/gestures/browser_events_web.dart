import 'dart:js_interop';
import 'dart:ui';

import 'package:web/web.dart' as web;

/// Page events that a browser doesn't report to Flutter: Safari's trackpad
/// pinch, as `gesturestart`, `gesturechange` and `gestureend` events, and
/// `contextmenu`.
class BrowserEvents {
  /// Calls [gestureStart] with a pinch's position in the Flutter view when
  /// it starts; when it returns true, calls [gestureChange] with the
  /// cumulative scale and clockwise rotation in degrees, and [gestureEnd],
  /// and keeps the page from zooming. Keeps the browser from showing its
  /// context menu where [hasContextMenu] returns false.
  BrowserEvents({
    required bool Function(Offset position) gestureStart,
    required void Function(Offset position, double scale, double rotation)
    gestureChange,
    required void Function() gestureEnd,
    required bool Function(Offset position) hasContextMenu,
  }) {
    _listen('gesturestart', (_GestureEvent event) {
      _taken = gestureStart(_position(event.clientX, event.clientY));
      if (_taken) event.preventDefault();
    });
    _listen('gesturechange', (_GestureEvent event) {
      if (!_taken) return;
      event.preventDefault();
      gestureChange(
        _position(event.clientX, event.clientY),
        event.scale,
        event.rotation,
      );
    });
    _listen('gestureend', (_GestureEvent event) {
      if (!_taken) return;
      _taken = false;
      event.preventDefault();
      gestureEnd();
    });
    _listen('contextmenu', (web.MouseEvent event) {
      final position = _position(
        event.clientX.toDouble(),
        event.clientY.toDouble(),
      );
      if (!hasContextMenu(position)) event.preventDefault();
    });
  }

  final _listeners = <(String, JSFunction)>[];
  bool _taken = false;

  void _listen<E extends web.Event>(String type, void Function(E) handler) {
    final listener = handler.toJS;
    _listeners.add((type, listener));
    web.window.addEventListener(
      type,
      listener,
      web.AddEventListenerOptions(passive: false),
    );
  }

  // Flutter's logical coordinates are CSS pixels from the view's corner.
  static Offset _position(double clientX, double clientY) {
    final rect = web.document
        .querySelector('flutter-view')
        ?.getBoundingClientRect();
    return Offset(clientX - (rect?.left ?? 0), clientY - (rect?.top ?? 0));
  }

  /// Stops listening.
  void dispose() {
    for (final (type, listener) in _listeners) {
      web.window.removeEventListener(type, listener);
    }
  }
}

extension type _GestureEvent._(web.UIEvent _) implements web.UIEvent {
  external double get scale;
  external double get rotation;
  external double get clientX;
  external double get clientY;
}
