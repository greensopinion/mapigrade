import 'dart:js_interop';
import 'dart:ui';

import 'package:web/web.dart' as web;

/// Safari's trackpad pinch, which it reports as `gesturestart`,
/// `gesturechange` and `gestureend` events of the page and not to Flutter.
/// Other browsers report no such events.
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
  }) {
    _onStart = ((_GestureEvent event) {
      _taken = start(_position(event));
      if (_taken) event.preventDefault();
    }).toJS;
    _onChange = ((_GestureEvent event) {
      if (!_taken) return;
      event.preventDefault();
      change(_position(event), event.scale, event.rotation);
    }).toJS;
    _onEnd = ((_GestureEvent event) {
      if (!_taken) return;
      _taken = false;
      event.preventDefault();
      end();
    }).toJS;
    final options = web.AddEventListenerOptions(passive: false);
    web.window.addEventListener('gesturestart', _onStart, options);
    web.window.addEventListener('gesturechange', _onChange, options);
    web.window.addEventListener('gestureend', _onEnd, options);
  }

  late final JSFunction _onStart;
  late final JSFunction _onChange;
  late final JSFunction _onEnd;
  bool _taken = false;

  // Flutter's logical coordinates are CSS pixels from the view's corner.
  static Offset _position(_GestureEvent event) {
    final rect = web.document
        .querySelector('flutter-view')
        ?.getBoundingClientRect();
    return Offset(
      event.clientX - (rect?.left ?? 0),
      event.clientY - (rect?.top ?? 0),
    );
  }

  /// Stops calling the callbacks.
  void dispose() {
    web.window.removeEventListener('gesturestart', _onStart);
    web.window.removeEventListener('gesturechange', _onChange);
    web.window.removeEventListener('gestureend', _onEnd);
  }
}

extension type _GestureEvent._(web.UIEvent _) implements web.UIEvent {
  external double get scale;
  external double get rotation;
  external double get clientX;
  external double get clientY;
}
