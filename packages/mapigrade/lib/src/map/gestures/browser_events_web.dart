import 'dart:js_interop';
import 'dart:ui';

import 'package:web/web.dart' as web;

/// Page events that a browser doesn't report to Flutter: Safari's trackpad
/// pinch, as `gesturestart`, `gesturechange` and `gestureend` events,
/// `contextmenu`, and Firefox's Ctrl-click on macOS, which has no
/// `pointerdown`.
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
      if (hitsMap(
        _position(event.clientX.toDouble(), event.clientY.toDouble()),
      )) {
        event.preventDefault();
      }
    });
    _listen('pointermove', (web.PointerEvent event) {
      if (event.pointerType == 'mouse') _mousePointerId = event.pointerId;
    });
    _listen('pointerdown', (web.PointerEvent event) {
      if (event.pointerType == 'mouse') _mouseDown = true;
    });
    _listen('pointerup', (web.PointerEvent event) {
      if (event.pointerType == 'mouse') _mouseDown = false;
    });
    _listen('mousedown', (web.MouseEvent event) {
      if (_mouseDown || !event.ctrlKey) return;
      final position = _position(
        event.clientX.toDouble(),
        event.clientY.toDouble(),
      );
      final target = event.target;
      if (!hitsMap(position) || target is! web.EventTarget) return;
      _mouseDown = true;
      target.dispatchEvent(
        web.PointerEvent(
          'pointerdown',
          web.PointerEventInit(
            bubbles: true,
            cancelable: true,
            composed: true,
            pointerId: _mousePointerId,
            pointerType: 'mouse',
            isPrimary: true,
            button: 0,
            buttons: 1,
            clientX: event.clientX,
            clientY: event.clientY,
            screenX: event.screenX,
            screenY: event.screenY,
            ctrlKey: true,
            pressure: 0.5,
          ),
        ),
      );
    });
  }

  final _listeners = <(String, JSFunction)>[];
  bool _taken = false;
  bool _mouseDown = false;
  int _mousePointerId = 1;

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
