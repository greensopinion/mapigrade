import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../texture/map_texture_controller.dart';
import '../mapigrade_frame.dart';
import 'mapigrade_gestures.dart';
import 'browser_events.dart';

/// The FFI's gesture recognizer, as the adapter calls it.
abstract interface class GestureSink {
  /// Passes [input] at [timeMs].
  GestureResult handle(GestureInput input, double timeMs);

  /// Ticks at [timeMs].
  GestureResult tick(double timeMs);

  /// The notches that gestures and their glides move the camera to or
  /// across (design D563 of the adopt-ffi-0-202612-5 change).
  Stream<CameraNotch> get notches;
}

/// `MLN_GESTURE_MODE_ROTATE`.
const int gestureModeRotate = 1;

/// `MLN_GESTURE_MODE_BOX_ZOOM`.
const int gestureModeBoxZoom = 2;

/// `MLN_GESTURE_MODE_ZOOM_OUT`.
const int gestureModeZoomOut = 4;

/// `MLN_GESTURE_DRAG_PAN`.
const int gestureDragPan = 0;

/// `MLN_GESTURE_DRAG_ROTATE`.
const int gestureDragRotate = 2;

/// `MLN_GESTURE_POINTER_ALLOW_PINCH`.
const int gesturePointerAllowPinch = 1;

/// `MLN_GESTURE_POINTER_ALLOW_TAP_DRAG`.
const int gesturePointerAllowTapDrag = 2;

/// The logical pixels of scrolling of one mouse wheel detent on macOS, where
/// Flutter multiplies a wheel's line delta by 20.
const double wheelDetentPixels = 20;

/// The recognizer's options for [gestures] on [platform]: on iOS and macOS
/// glides by friction with a half-life of 346 ms, as UIScrollView's normal
/// deceleration (design D240), and on Android and [web] the FFI's momentum
/// (design D561 of the adopt-ffi-0-202612-5 change).
NativeGestureOptions nativeGestureOptions(
  MapigradeGestures gestures,
  TargetPlatform platform, {
  bool web = kIsWeb,
}) => NativeGestureOptions(
  pan: gestures.pan,
  zoom: gestures.zoom,
  rotate: gestures.rotate,
  pitch: gestures.pitch,
  glides: gestures.glides,
  snapToNorth: gestures.snapToNorth,
  doubleTapZoom: gestures.doubleTapZoom && gestures.zoom ? 1 : 0,
  twoFingerTapZoom: gestures.twoFingerTapZoom && gestures.zoom ? -1 : 0,
  halfLifeMs:
      !web &&
          (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS)
      ? 346
      : 0,
);

/// What a [MapArenaRecognizer] asks of its adapter.
abstract interface class MapArenaDelegate {
  /// Whether the map takes a one-pointer drag of [event]'s pointer.
  bool takesDrag(PointerEvent event);

  /// Whether the map takes a gesture of two or more pointers.
  bool get takesMultiPointer;

  /// An event of a pointer that the map won, in order.
  void forward(PointerEvent event);

  /// The map lost [pointer] after it won it.
  void lost(int pointer, PointerEvent? last);
}

/// A member of Flutter's gesture arena for the pointers that hit the map
/// (design D238). It keeps each pointer's events until it wins or loses the
/// pointer, and forwards them to the delegate in order when it wins. It
/// accepts a pointer that moves past the pan slop when the map takes the
/// drag, and every pointer when a second one goes down, and never on a
/// pointer's lift, so that a deeper recognizer, such as a marker's tap, wins
/// a tap.
class MapArenaRecognizer extends OneSequenceGestureRecognizer {
  /// A recognizer that reports to [delegate].
  MapArenaRecognizer({required this.delegate, super.debugOwner});

  /// The adapter.
  final MapArenaDelegate delegate;

  final _kept = <int, List<PointerEvent>>{};
  final _won = <int>{};
  final _down = <int, Offset>{};
  final _last = <int, PointerEvent>{};

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      // A middle button means nothing to the map.
      event.buttons != kMiddleMouseButton && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    // The pointer route delivers the down event to handleEvent next.
    _kept[event.pointer] = [];
    _down[event.pointer] = event.localPosition;
    _last[event.pointer] = event;
    if (_down.length >= 2 && delegate.takesMultiPointer) {
      for (final pointer in _down.keys.toList()) {
        if (!_won.contains(pointer)) resolvePointer(pointer, .accepted);
      }
    }
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    _kept[event.pointer] = [];
    _last[event.pointer] = event;
    // A trackpad gesture over the map is the map's.
    resolvePointer(event.pointer, .accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    final pointer = event.pointer;
    _last[pointer] = event;
    if (_won.contains(pointer)) {
      delegate.forward(event);
    } else {
      _kept[pointer]?.add(event);
      final down = _down[pointer];
      if (event is PointerMoveEvent && down != null) {
        final slop = computePanSlop(event.kind, gestureSettings);
        if ((event.localPosition - down).distance > slop) {
          final takes = _down.length >= 2
              ? delegate.takesMultiPointer
              : delegate.takesDrag(event);
          resolvePointer(pointer, takes ? .accepted : .rejected);
        }
      }
    }
    if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _down.remove(pointer);
      stopTrackingPointer(pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (!_won.add(pointer)) return;
    for (final event in _kept.remove(pointer) ?? const <PointerEvent>[]) {
      delegate.forward(event);
    }
  }

  @override
  void rejectGesture(int pointer) {
    _kept.remove(pointer);
    _down.remove(pointer);
    if (_won.remove(pointer)) delegate.lost(pointer, _last[pointer]);
    _last.remove(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  void stopTrackingPointer(int pointer) {
    super.stopTrackingPointer(pointer);
    // A pointer that ended stays won or kept until the arena resolves it.
    if (!_kept.containsKey(pointer)) {
      _won.remove(pointer);
      _last.remove(pointer);
    }
  }

  @override
  String get debugDescription => 'MapigradeMap';
}

/// Turns the input over a `MapigradeMap` into inputs of the FFI's gesture
/// recognizer, and its results into taps, ticks, haptic feedback and the box
/// zoom rectangle (designs D237 to D240 and D245).
class MapGestureAdapter extends StatefulWidget {
  /// An adapter around [child] that sends to [sink], once there is one.
  const MapGestureAdapter({
    super.key,
    required this.sink,
    required this.gestures,
    required this.frame,
    required this.boxZoom,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.hapticFeedback = true,
    this.onActiveChanged,
  });

  /// The recognizer, or null before the map exists.
  final GestureSink? sink;

  /// Which gestures move the camera.
  final MapigradeGestures gestures;

  /// The frame displayed now, for the coordinates of taps.
  final MapigradeFrame? Function() frame;

  /// Set to the rectangle of a box zoom being drawn, or null.
  final ValueNotifier<Rect?> boxZoom;

  /// The map and its children.
  final Widget child;

  /// The map's tap callbacks.
  final void Function(MapigradeTap tap)? onTap;

  /// The map's long-press callback.
  final void Function(MapigradeTap tap)? onLongPress;

  /// The map's secondary-tap callback.
  final void Function(MapigradeTap tap)? onSecondaryTap;

  /// Whether a twist across north plays haptic feedback on iOS and Android.
  final bool hapticFeedback;

  /// Called when input starts or stops moving the camera: a pointer is down
  /// on the map, or the recognizer asks for ticks.
  final void Function(bool active)? onActiveChanged;

  @override
  State<MapGestureAdapter> createState() => MapGestureAdapterState();
}

/// The state of a [MapGestureAdapter].
class MapGestureAdapterState extends State<MapGestureAdapter>
    with SingleTickerProviderStateMixin
    implements MapArenaDelegate {
  late final Ticker _ticker = createTicker(_onTick);
  Timer? _tickTimer;
  final _focus = FocusNode(debugLabel: 'MapigradeMap');
  // The pointers down on the map that it won, and the buttons of each.
  final _pointers = <int, int>{};
  // A trackpad gesture's last cumulative scale and rotation.
  // Trackpad pan-zoom pointers, whose loss cancels their deltas (D286).
  final _panZooms = <int>{};
  double _panZoomScale = 1;
  double _panZoomRotation = 0;
  double _lastTimeMs = 0;
  GestureNextTick _nextTick = GestureNextTick.none;
  bool _active = false;
  int _modes = 0;
  // A tap held until a double tap is ruled out (design D239).
  Timer? _tapTimer;
  MapigradeTap? _heldTap;
  final _listenerKey = GlobalKey();
  BrowserEvents? _browserEvents;
  bool _webKitActive = false;
  double _webKitScale = 1;
  double _webKitRotation = 0;

  StreamSubscription<CameraNotch>? _notches;

  @override
  void initState() {
    super.initState();
    _notches = widget.sink?.notches.listen(_onNotch);
    if (kIsWeb) {
      _browserEvents = BrowserEvents(
        gestureStart: webKitStart,
        gestureChange: webKitChange,
        gestureEnd: webKitEnd,
        hitsMap: hitsMap,
      );
    }
  }

  @override
  void didUpdateWidget(MapGestureAdapter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.sink, oldWidget.sink)) {
      _notches?.cancel();
      _notches = widget.sink?.notches.listen(_onNotch);
    }
  }

  void _onNotch(CameraNotch notch) {
    if (notch.axis == CameraAxis.bearing &&
        widget.hapticFeedback &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.android)) {
      HapticFeedback.selectionClick();
    }
  }

  @override
  void dispose() {
    _notches?.cancel();
    _browserEvents?.dispose();
    _ticker.dispose();
    _tickTimer?.cancel();
    _tapTimer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  bool get _holdsTaps => widget.gestures.doubleTapZoom && widget.gestures.zoom;

  @override
  bool takesDrag(PointerEvent event) {
    final g = widget.gestures;
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kSecondaryMouseButton != 0 ||
            _keyModes() & gestureModeRotate != 0)) {
      return g.rotate || g.pitch;
    }
    if (_keyModes() & gestureModeBoxZoom != 0 &&
        event.kind == PointerDeviceKind.mouse) {
      return g.zoom;
    }
    return g.pan;
  }

  @override
  bool get takesMultiPointer {
    final g = widget.gestures;
    return g.pan || g.zoom || g.rotate || g.pitch;
  }

  int _keyModes() {
    final keys = HardwareKeyboard.instance;
    var modes = 0;
    if (keys.isShiftPressed) modes |= gestureModeBoxZoom | gestureModeZoomOut;
    if (keys.isControlPressed) modes |= gestureModeRotate;
    return modes;
  }

  double _time(Duration timeStamp) {
    final ms = timeStamp.inMicroseconds / 1000;
    if (ms > _lastTimeMs) _lastTimeMs = ms;
    return _lastTimeMs;
  }

  static int _id(int pointer) => pointer & 0xffffffff;

  static int _kind(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.mouse => 0,
    PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus => 2,
    _ => 1,
  };

  void _send(GestureInput input, double timeMs) {
    final sink = widget.sink;
    if (sink == null) return;
    _apply(sink.handle(input, timeMs), timeMs);
  }

  // Sends the modes of the held keys when they changed.
  void _sendModes(double timeMs) {
    final modes = _keyModes();
    if (modes == _modes) return;
    _modes = modes;
    _send(GestureInput(type: GestureInputType.modes, modes: modes), timeMs);
  }

  @override
  void forward(PointerEvent event) {
    final time = _time(event.timeStamp);
    final id = _id(event.pointer);
    switch (event) {
      case PointerDownEvent():
        if (event.kind == PointerDeviceKind.mouse) {
          _focus.requestFocus();
          _sendModes(time);
        }
        _pointers[event.pointer] = event.buttons;
        _setActive();
        _send(
          GestureInput(
            type: GestureInputType.pointerDown,
            pointerId: id,
            pointerKind: _kind(event.kind),
            position: event.localPosition,
            dragAction: event.buttons & kSecondaryMouseButton != 0
                ? gestureDragRotate
                : gestureDragPan,
            flags: event.kind == PointerDeviceKind.touch
                ? gesturePointerAllowPinch | gesturePointerAllowTapDrag
                : 0,
          ),
          time,
        );
      case PointerMoveEvent():
        _send(
          GestureInput(
            type: GestureInputType.pointerMove,
            pointerId: id,
            position: event.localPosition,
          ),
          time,
        );
      case PointerUpEvent():
        if (event.kind == PointerDeviceKind.mouse) _sendModes(time);
        _send(
          GestureInput(
            type: GestureInputType.pointerUp,
            pointerId: id,
            position: event.localPosition,
          ),
          time,
        );
        _pointers.remove(event.pointer);
        _secondaryPointers.remove(id);
        _setActive();
      case PointerCancelEvent():
        _cancel(event.pointer, time);
      case PointerPanZoomStartEvent():
        _panZoomScale = 1;
        _panZoomRotation = 0;
        _pointers[event.pointer] = 0;
        _panZooms.add(event.pointer);
        _setActive();
      case PointerPanZoomUpdateEvent():
        final g = widget.gestures;
        final pan = g.pan ? event.localPanDelta : Offset.zero;
        final zoom = g.zoom
            ? math.log(event.scale / _panZoomScale) / math.ln2
            : 0.0;
        final bearing = g.rotate
            ? -(event.rotation - _panZoomRotation) * 180 / math.pi
            : 0.0;
        _panZoomScale = event.scale;
        _panZoomRotation = event.rotation;
        if (pan != Offset.zero || zoom != 0 || bearing != 0) {
          _send(
            GestureInput(
              type: GestureInputType.delta,
              position: event.localPosition,
              pan: pan,
              zoom: zoom,
              bearing: bearing,
            ),
            time,
          );
        }
      case PointerPanZoomEndEvent():
        _send(const GestureInput(type: GestureInputType.deltaEnd), time);
        _pointers.remove(event.pointer);
        _panZooms.remove(event.pointer);
        _setActive();
      default:
        break;
    }
  }

  @override
  void lost(int pointer, PointerEvent? last) {
    _cancel(pointer, last == null ? _lastTimeMs : _time(last.timeStamp));
  }

  void _cancel(int pointer, double time) {
    if (_pointers.remove(pointer) == null) return;
    _send(
      _panZooms.remove(pointer)
          ? const GestureInput(type: GestureInputType.deltaCancel)
          : GestureInput(
              type: GestureInputType.pointerCancel,
              pointerId: _id(pointer),
            ),
      time,
    );
    _setActive();
  }

  void _onSignal(PointerSignalEvent event) {
    final g = widget.gestures;
    final GestureInput input;
    switch (event) {
      // On macOS and iOS Flutter reports a trackpad's scroll as a pan-zoom.
      // On web every scroll zooms: Flutter tells a trackpad from a wheel
      // only by guessing, and in Firefox not at all.
      case PointerScrollEvent()
          when (kIsWeb || event.kind != PointerDeviceKind.trackpad) && g.zoom:
        input = GestureInput(
          type: GestureInputType.delta,
          position: event.localPosition,
          discrete: true,
          zoom: -event.scrollDelta.dy / wheelDetentPixels / 3,
        );
      // Browsers report a trackpad pinch as scale events; Safari may also
      // report it as gesture events, which take precedence.
      case PointerScaleEvent() when g.zoom && !_webKitActive:
        input = GestureInput(
          type: GestureInputType.delta,
          position: event.localPosition,
          zoom: math.log(event.scale) / math.ln2,
        );
      default:
        return;
    }
    // The resolver gives the event to the deepest registration only, so an
    // enclosing scrollable doesn't also scroll.
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (event) => _send(input, _time(event.timeStamp)),
    );
  }

  /// Whether the map takes a Safari trackpad pinch at [position] in the
  /// Flutter view: whether the map is hit there.
  @visibleForTesting
  bool webKitStart(Offset position) {
    final g = widget.gestures;
    if (!(g.zoom || g.rotate) || !hitsMap(position)) return false;
    _webKitActive = true;
    _webKitScale = 1;
    _webKitRotation = 0;
    _setActive();
    return true;
  }

  /// Whether the map, or a widget above it within the map, is hit at
  /// [position] in the Flutter view. There the browser shows no context
  /// menu, so that a right click or a Ctrl-click can turn the map.
  @visibleForTesting
  bool hitsMap(Offset position) {
    final target = _listenerKey.currentContext?.findRenderObject();
    if (!mounted || target == null) return false;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      position,
      View.of(context).viewId,
    );
    return result.path.any((entry) => entry.target == target);
  }

  /// A Safari trackpad pinch at [position] in the Flutter view has the
  /// cumulative [scale] and the cumulative clockwise [rotation] in degrees.
  @visibleForTesting
  void webKitChange(Offset position, double scale, double rotation) {
    final box = context.findRenderObject() as RenderBox?;
    if (!_webKitActive || box == null) return;
    final g = widget.gestures;
    final zoom = g.zoom && scale > 0
        ? math.log(scale / _webKitScale) / math.ln2
        : 0.0;
    final bearing = g.rotate ? -(rotation - _webKitRotation) : 0.0;
    if (scale > 0) _webKitScale = scale;
    _webKitRotation = rotation;
    if (zoom == 0 && bearing == 0) return;
    _send(
      GestureInput(
        type: GestureInputType.delta,
        position: box.globalToLocal(position),
        zoom: zoom,
        bearing: bearing,
      ),
      _time(SchedulerBinding.instance.currentSystemFrameTimeStamp),
    );
  }

  /// A Safari trackpad pinch ended.
  @visibleForTesting
  void webKitEnd() {
    if (!_webKitActive) return;
    _webKitActive = false;
    _send(
      const GestureInput(type: GestureInputType.deltaEnd),
      _time(SchedulerBinding.instance.currentSystemFrameTimeStamp),
    );
    _setActive();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final time = _time(event.timeStamp);
    _sendModes(time);
    if (!widget.gestures.keyboard ||
        (event is! KeyDownEvent && event is! KeyRepeatEvent)) {
      return KeyEventResult.ignored;
    }
    final g = widget.gestures;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final key = event.logicalKey;
    GestureInput? input;
    GestureInput delta({
      Offset pan = Offset.zero,
      double zoom = 0,
      double bearing = 0,
      double pitch = 0,
    }) => GestureInput(
      type: GestureInputType.delta,
      position: (context.size ?? Size.zero).center(Offset.zero),
      discrete: true,
      pan: pan,
      zoom: zoom,
      bearing: bearing,
      pitch: pitch,
    );
    if (shift && key == LogicalKeyboardKey.arrowLeft && g.rotate) {
      input = delta(bearing: -15);
    } else if (shift && key == LogicalKeyboardKey.arrowRight && g.rotate) {
      input = delta(bearing: 15);
    } else if (shift && key == LogicalKeyboardKey.arrowUp && g.pitch) {
      input = delta(pitch: 10);
    } else if (shift && key == LogicalKeyboardKey.arrowDown && g.pitch) {
      input = delta(pitch: -10);
    } else if (!shift && g.pan && key == LogicalKeyboardKey.arrowLeft) {
      input = delta(pan: const Offset(100, 0));
    } else if (!shift && g.pan && key == LogicalKeyboardKey.arrowRight) {
      input = delta(pan: const Offset(-100, 0));
    } else if (!shift && g.pan && key == LogicalKeyboardKey.arrowUp) {
      input = delta(pan: const Offset(0, 100));
    } else if (!shift && g.pan && key == LogicalKeyboardKey.arrowDown) {
      input = delta(pan: const Offset(0, -100));
    } else if (g.zoom &&
        (key == LogicalKeyboardKey.equal ||
            key == LogicalKeyboardKey.add ||
            key == LogicalKeyboardKey.numpadAdd)) {
      input = delta(zoom: 1);
    } else if (g.zoom &&
        (key == LogicalKeyboardKey.minus ||
            key == LogicalKeyboardKey.numpadSubtract)) {
      input = delta(zoom: -1);
    }
    if (input == null) return KeyEventResult.ignored;
    _send(input, time);
    return KeyEventResult.handled;
  }

  void _apply(GestureResult result, double timeMs) {
    for (final event in result.events) {
      _onGestureEvent(event, result.events);
    }
    widget.boxZoom.value = result.boxZoom;
    _nextTick = result.nextTick;
    _tickTimer?.cancel();
    _tickTimer = null;
    switch (result.nextTick) {
      case GestureNextTick.frame:
        if (!_ticker.isActive) _ticker.start();
      case GestureNextTick.at:
        if (_ticker.isActive) _ticker.stop();
        final delay = math.max(0.0, result.nextTickMs - timeMs);
        _tickTimer = Timer(
          Duration(microseconds: (delay * 1000).round()),
          () => _tick(result.nextTickMs),
        );
      case GestureNextTick.none:
        if (_ticker.isActive) _ticker.stop();
    }
    _setActive();
  }

  void _onTick(Duration _) {
    // The frame's time is on the clock of the pointer events.
    _tick(_time(SchedulerBinding.instance.currentSystemFrameTimeStamp));
  }

  void _tick(double timeMs) {
    final sink = widget.sink;
    if (sink == null || !mounted) return;
    if (timeMs > _lastTimeMs) _lastTimeMs = timeMs;
    _apply(sink.tick(_lastTimeMs), _lastTimeMs);
  }

  void _setActive() {
    final active =
        _pointers.isNotEmpty ||
        _webKitActive ||
        _nextTick != GestureNextTick.none;
    if (active == _active) return;
    _active = active;
    widget.onActiveChanged?.call(active);
  }

  MapigradeTap _tapAt(Offset position) => MapigradeTap(
    position: position,
    coordinate: widget.frame()?.unproject(position),
  );

  void _onGestureEvent(GestureEvent event, List<GestureEvent> all) {
    switch (event.type) {
      case GestureEventType.tap:
        final tap = _tapAt(event.position);
        final secondary = _secondaryPointers.remove(event.pointerId);
        if (secondary) {
          widget.onSecondaryTap?.call(tap);
        } else if (!_holdsTaps) {
          widget.onTap?.call(tap);
        } else if (!all.any((e) => e.type == GestureEventType.doubleTap)) {
          _releaseHeldTap();
          _heldTap = tap;
          _tapTimer = Timer(kDoubleTapTimeout, _releaseHeldTap);
        }
      case GestureEventType.doubleTap:
        if (_holdsTaps) {
          _tapTimer?.cancel();
          _heldTap = null;
        }
      case GestureEventType.longPress:
        widget.onLongPress?.call(_tapAt(event.position));
    }
  }

  // The recognizer's ids of the pointers that went down with the secondary
  // button, whose taps are secondary taps.
  final _secondaryPointers = <int>{};

  void _releaseHeldTap() {
    _tapTimer?.cancel();
    _tapTimer = null;
    final tap = _heldTap;
    _heldTap = null;
    if (tap != null) widget.onTap?.call(tap);
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _focus,
    onKeyEvent: _onKey,
    child: Listener(
      key: _listenerKey,
      onPointerSignal: _onSignal,
      onPointerDown: (event) {
        if (event.buttons & kSecondaryMouseButton != 0) {
          _secondaryPointers.add(_id(event.pointer));
        }
      },
      child: RawGestureDetector(
        behavior: HitTestBehavior.opaque,
        gestures: {
          MapArenaRecognizer:
              GestureRecognizerFactoryWithHandlers<MapArenaRecognizer>(
                () => MapArenaRecognizer(delegate: this, debugOwner: this),
                (_) {},
              ),
        },
        child: widget.child,
      ),
    ),
  );
}
