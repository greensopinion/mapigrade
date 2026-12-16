// The map controller on web (design D451 of the add-web-map change): the map
// renders on the page thread through the FFI's browser module into a canvas
// element of its own (D454). It does in Dart what the C++ core does on the
// other platforms: it records each rendered frame with its camera and
// sequence number, keeps the marker positions of the last frames, owns the
// camera with its commands and events, and passes input to the gesture
// recognizer. It keeps the overlays and the feature state across style loads,
// and answers queries with the last rendered frame (designs D458 to D460 of the
// add-web-map-features change).
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding;
import 'package:latlong2/latlong.dart';
import 'package:web/web.dart' as web;

import '../url_pattern.dart';
import 'map_texture_controller.dart';
import 'overlay/feature_state_store.dart';
import 'overlay/overlay.dart';
import 'overlay/overlay_state.dart';
import 'pending_style_calls.dart';
import 'web/binding.dart';
import 'web/web_runtime.dart';

/// Creates the map of [MapTextureController.create] on web.
///
/// The default `User-Agent` isn't sent, because the browser sets it (design
/// D455). [copyFree] has no effect: the map renders into its canvas element.
Future<MapTextureController> createMapTextureController({
  required double pixelRatio,
  required bool copyFree,
  required List<HeaderRule> httpHeaders,
  String? defaultUserAgent,
  NativeCamera? initialCamera,
  NativeLimits? limits,
  int? terrainDrapeMemoryLimitBytes,
}) async {
  final WebModule module;
  try {
    module = await loadWebModule();
  } on Object catch (e) {
    throw MapTextureException('the browser module failed to load: $e');
  }
  final controller = WebMapTextureController._(
    module,
    pixelRatio: pixelRatio,
    copyFree: copyFree,
    ownsCamera: initialCamera != null,
  );
  try {
    await controller._start(
      httpHeaders,
      initialCamera,
      limits,
      terrainDrapeMemoryLimitBytes,
    );
  } on Object catch (e) {
    controller.dispose();
    if (e is MapTextureException) rethrow;
    throw MapTextureException('the map failed to start: $e');
  }
  return controller;
}

/// Has no effect on web, where the browser's HTTP cache holds the map's
/// downloads (design D455).
void setMaximumCacheSize(int bytes) {}

// FFI default 2.5 (design D489 of the adopt-ffi-0-202612-3 change). Keep it
// equal to the native core's value.
const _lodZoomTolerance = 1.0;

// The `RuntimeEventFlag` bits of the events that a map reports.
const _eventStyleLoaded = 16;
const _eventLoadingFailed = 128;
const _eventIdle = 256;
const _eventRenderError = 512;
const _eventGlyphsError = 2097152;
const _eventLoadingStarted = 32;
const _eventTileAction = 32768;
const _eventSourceChanged = 65536;
const _eventSpriteRequested = 4194304;
const _eventSpriteLoaded = 8388608;
const _eventSpriteError = 16777216;
const _eventCameraWillChange = 2;
const _eventCameraDidChange = 8;
const _eventCameraNotch = 33554432;
const _mapEventMask =
    _eventStyleLoaded |
    _eventLoadingFailed |
    _eventIdle |
    _eventRenderError |
    _eventGlyphsError |
    _eventLoadingStarted |
    _eventTileAction |
    _eventSourceChanged |
    _eventSpriteRequested |
    _eventSpriteLoaded |
    _eventSpriteError;

// `RuntimeEventType` values.
const _typeCameraWillChange = 1;
const _typeCameraDidChange = 3;
const _typeStyleLoaded = 4;
const _typeLoadingFailed = 7;
const _typeIdle = 8;
const _typeRenderError = 9;
const _typeGlyphsError = 21;
const _typeLoadingStarted = 5;
const _typeTileAction = 15;
const _typeSourceChanged = 16;
const _typeSpriteRequested = 22;
const _typeSpriteLoaded = 23;
const _typeSpriteError = 24;
const _typeCameraNotch = 25;

// `TileOperation.error`.
const _tileError = 6;

// `RenderResult` values.
const _resultRendered = 0;
const _resultFailed = 4;

// `Status` values.
const _invalidArgument = -1;
const _invalidState = -2;
const _cancelled = -6;
const _targetLost = -8;
const _notFound = -10;

// `RenderState.failed`.
const _renderFailed = 5;

// `ViewLocationInfoField` bits.
const _locationOccluded = 1;
const _locationElevation = 2;

// `RenderDriverKind.callerGraphicsThread`.
const _callerGraphicsThread = 2;

// `MapMode.continuous`.
const _continuous = 0;

// While the map waits for the camera to settle, it checks at least this often,
// for a gesture that ends without a camera event; kSettleCheckMs of the C++
// core.
const _settleCheck = Duration(milliseconds: 50);

// The rendered frames that are kept besides the displayed one, as in
// FrameGround::kFrames of the C++ core.
const _keptFrames = 8;

@JS('Object.assign')
external JSObject _objectAssign(JSObject target, JSObject source);

// `GestureEvent` kinds of the binding, by their `mln_gesture_event_type`.
const _gestureEventTypes = {
  'tap': GestureEventType.tap,
  'doubleTap': GestureEventType.doubleTap,
  'twoFingerTap': GestureEventType.twoFingerTap,
  'longPress': GestureEventType.longPress,
};

/// A rendered frame, with the view that its conversions need and the
/// positions of the marker lists on its ground.
class _Frame {
  _Frame(this.camera, this.view);

  final FrameCamera camera;
  final MapViewJs view;
  final positions = <int, ({Float64List points, int version})>{};
}

/// The controller of a map on web. Public only for the package's tests, which
/// read [canvas] and [viewType].
class WebMapTextureController implements MapTextureController {
  WebMapTextureController._(
    this._module, {
    required double pixelRatio,
    required this.copyFree,
    required bool ownsCamera,
  }) : _mapScaleFactor = pixelRatio,
       _ownsCamera = ownsCamera; // ignore: prefer_initializing_formals

  static int _views = 0;

  final WebModule _module;
  final bool _ownsCamera;
  final double _mapScaleFactor;
  late final RuntimeHandleJs _runtime;
  late final MapHandleJs _map;

  /// The canvas element that the map renders into.
  final web.HTMLCanvasElement canvas = web.HTMLCanvasElement()
    ..style.pointerEvents = 'none'
    ..style.display = 'block';

  /// The view type of the platform view of [canvas].
  late final String viewType;

  @override
  final bool copyFree;

  final _events = StreamController<MapEvent>.broadcast();
  final _frames = StreamController<FrameCamera>.broadcast();
  final _readyFrames = StreamController<FrameCamera>.broadcast();
  final _attribution = ValueNotifier<List<String>>(const []);
  AppLifecycleListener? _lifecycle;
  bool _disposed = false;

  // The size that resize() set last, and the size of the map's target.
  Size? _logicalSize;
  double? _pixelRatio;
  Size? _targetSize;
  double? _targetRatio;
  // Whether an attach or detach runs, whether the map has a target, and
  // whether that target can render.
  bool _attaching = false;
  bool _hasTarget = false;
  bool _attached = false;

  // Sleep (requirement "Maps sleep on web").
  bool _hidden = false;
  bool _pageHidden = false;
  bool get _asleep => _hidden || _pageHidden;

  // The frame loop: whether the map asked for a frame, the id of the
  // scheduled Flutter frame callback, which dispose cancels, and whether a
  // service call is running.
  bool _redraw = false;
  int? _frameCallbackId;
  bool _inFlutterFrame = false;
  bool _servicing = false;
  bool _serviceAgain = false;

  // The frame record (design D454).
  int _nextFrameId = 1;
  final _kept = List<_Frame?>.filled(_keptFrames, null);
  _Frame? _displayed;
  FrameCamera? _newest;
  // The newest rendered frame; selectNewest() doesn't clear it.
  FrameCamera? _queryFrame;
  FrameCamera? _selectedFrame;
  FrameCamera? _displayedFrame;
  FrameCamera? _readyFrame;
  MapViewJs? _lastView;
  // The map's momentum and detents after its creation: the FFI's defaults.
  JSObject? _baseMomentum;
  JSObject? _baseDetents;

  // Dart's cameras: the last sequence number, the cameras whose update hasn't
  // completed, and the render update generation and sequence number of each
  // that completed, oldest first.
  int _seq = 0;
  int _camerasPending = 0;
  final _cameraGenerations = <({int generation, int seq})>[];
  int _appliedSeq = 0;

  // The camera that a map owns: the source of the last camera change, and
  // whether the map waits for the camera to settle.
  int _cameraSource = 0;
  bool _settlePending = false;
  Timer? _settleTimer;

  GestureRecognizerJs? _recognizer;

  // The marker lists, by list.
  final _markers = <int, ({List<LatLng> coordinates, int version})>{};
  int _nextMarkerVersion = 0;

  // Counters for stats().
  int _renderedFrames = 0;
  int _presentedFrames = 0;
  // Rendered frames that replaced a frame no build had selected.
  int _renderAheadFrames = 0;
  int _serviceCount = 0;
  Duration _serviceTotal = Duration.zero;
  Duration _serviceMax = Duration.zero;
  int _needsRepaintFrames = 0;
  int _sleeps = 0;
  int _sessionAttachments = 0;
  late final JSObject _createOptions;

  Future<void> _start(
    List<HeaderRule> httpHeaders,
    NativeCamera? initialCamera,
    NativeLimits? limits,
    int? terrainDrapeMemoryLimitBytes,
  ) async {
    _runtime = _module.binding.runtimeHandle.create(JSObject());
    await _runtime
        .setEventHandler({'callback': _onEvents.toJS}.jsify()! as JSObject)
        .toDart;
    if (httpHeaders.isNotEmpty) {
      await _runtime.setResourceTransform(_headerTransform(httpHeaders)).toDart;
    }
    final mask =
        _mapEventMask |
        (_ownsCamera
            ? _eventCameraWillChange | _eventCameraDidChange | _eventCameraNotch
            : 0);
    final options =
        {
              'initialExtent': {
                'width': 256,
                'height': 256,
                'scaleFactor': _mapScaleFactor,
              },
              'mapMode': _continuous,
            }.jsify()!
            as JSObject;
    options['eventMask'] = intToBigInt(mask);
    if (terrainDrapeMemoryLimitBytes != null) {
      options['terrainDrapeMemoryLimit'] = intToBigInt(
        terrainDrapeMemoryLimitBytes,
      );
    }
    _createOptions = options;
    _map = _runtime.createMap(options);
    await _map.ready.toDart;
    final mapOptions = limits == null ? JSObject() : _limitsOf(limits);
    // MapLibre's default locks the bearing to 0 at low zoom (design D482 of
    // the adopt-ffi-0-202612-3 change).
    mapOptions['bearingLimit'] = {'kind': 'free'}.jsify();
    mapOptions['lodZoomTolerance'] = _lodZoomTolerance.toJS;
    await _map.setOptions(mapOptions).toDart;
    if (_ownsCamera) {
      final settings = _map.getSnapshot().cameraSettings;
      _baseMomentum = settings.momentum;
      _baseDetents = settings.detents;
      final camera = initialCamera!;
      if (camera.fields != 0) {
        await _map
            .updateCamera(
              {'mode': 0, 'camera': _cameraOptionsOf(camera)}.jsify()!
                  as JSObject,
            )
            .toDart;
      }
    }
    viewType = 'mapigrade-map-${_views++}';
    ui_web.platformViewRegistry.registerViewFactory(
      viewType,
      (int _) => canvas,
    );
    // The map notices a lost context only when it renders.
    canvas.addEventListener(
      'webglcontextlost',
      ((web.Event _) => _onRedraw()).toJS,
    );
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _onLifecycle(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  // HeaderTransform of the C++ core: the headers of the first rule that
  // matches the request's URL (design D488 of the adopt-ffi-0-202612-3
  // change).
  static JSObject _headerTransform(List<HeaderRule> rules) =>
      {
            'callback':
                ((int kind, String url, ResourceTransformRequestJs request) {
                  final headers = rules
                      .where((rule) => matchesUrlPattern(rule.url, url))
                      .firstOrNull
                      ?.headers;
                  request.complete(
                    {
                          'headers': [
                            for (final MapEntry(:key, :value)
                                in (headers ?? const {}).entries)
                              {'name': key, 'value': value},
                          ],
                        }.jsify()!
                        as JSObject,
                  );
                }).toJS,
          }.jsify()!
          as JSObject;

  static JSObject _limitsOf(NativeLimits limits) =>
      {
            'minZoom': limits.minZoom,
            'maxZoom': limits.maxZoom,
            'minPitch': limits.minPitch,
            // The same at every zoom (design D483 of the
            // adopt-ffi-0-202612-3 change).
            'maxPitch': {'kind': 'fixed', 'value': limits.maxPitch},
            if (limits.hasBounds)
              'bounds': {
                'southwest': {
                  'latitude': limits.south,
                  'longitude': limits.west,
                },
                'northeast': {
                  'latitude': limits.north,
                  'longitude': limits.east,
                },
              }
            else
              'unbounded': true,
          }.jsify()!
          as JSObject;

  static Map<String, Object> _cameraOptionsOf(NativeCamera camera) {
    final fields = camera.fields;
    bool has(int bit) => fields & bit != 0;
    return {
      if (has(1))
        'center': {'latitude': camera.latitude, 'longitude': camera.longitude},
      if (has(2)) 'zoom': camera.zoom,
      if (has(4)) 'bearing': camera.bearing,
      if (has(8)) 'pitch': camera.pitch,
      if (has(16)) 'centerAltitude': camera.centerAltitude,
      if (has(32)) 'focus': {'x': camera.focusX, 'y': camera.focusY},
      if (has(128)) 'roll': camera.roll,
      if (has(256)) 'fieldOfView': camera.fieldOfView,
    };
  }

  // The FFI's options for [options], as GestureOptionsOf() of the C++ core
  // makes them.
  static JSObject _gestureOptionsOf(NativeGestureOptions options) {
    Map<String, Object> tapZoom(double zoomLevels) => {
      'enabled': zoomLevels != 0,
      'zoomLevels': zoomLevels,
    };
    return {
          'axes': {
            'pan': options.pan,
            'zoom': options.zoom,
            'bearing': options.rotate,
            'pitch': options.pitch,
          },
          'gestures': {
            'doubleTap': tapZoom(options.doubleTapZoom),
            'twoFingerTap': tapZoom(options.twoFingerTapZoom),
          },
        }.jsify()!
        as JSObject;
  }

  // The map's momentum and detents for [options], from the FFI's defaults
  // that the map had after its creation, as MotionOptionsOf() of the C++ core
  // makes them (designs D561 and D562).
  JSObject _motionOptionsOf(NativeGestureOptions options) {
    final momentum = JSObject();
    for (final axis in const ['pan', 'zoom', 'bearing', 'pitch']) {
      momentum[axis] = _axisMomentumOf(
        _baseMomentum![axis]! as JSObject,
        options,
      );
    }
    final detents = _copyOf(_baseDetents!);
    if (!options.snapToNorth) {
      detents['bearing'] = {
        'spacing': 0,
        'offset': 0,
        'width': 0,
        'strength': 0,
        'snapTolerance': 0,
        'snapDurationMs': 0,
      }.jsify();
    }
    return JSObject()
      ..['momentum'] = momentum
      ..['detents'] = detents;
  }

  static JSObject _axisMomentumOf(JSObject base, NativeGestureOptions options) {
    if (!options.glides) {
      return {
            'data': {'kind': 'none'},
            'minSpeed': 0,
            'maxSpeed': 0,
            'maxDistance': 0,
          }.jsify()!
          as JSObject;
    }
    final axis = _copyOf(base);
    final data = axis['data']! as JSObject;
    if (options.halfLifeMs > 0 &&
        (data['kind']! as JSString).toDart == 'friction') {
      final friction = _copyOf(data['value']! as JSObject)
        ..['halfLifeMs'] = options.halfLifeMs.toJS;
      axis['data'] = JSObject()
        ..['kind'] = 'friction'.toJS
        ..['value'] = friction;
    }
    return axis;
  }

  static JSObject _copyOf(JSObject object) => _objectAssign(JSObject(), object);

  void _applyMotion(NativeGestureOptions options) {
    _map
        .setOptions(_motionOptionsOf(options))
        .toDart
        .then(
          (_) {},
          onError: (Object e) => _report('mln_map_set_options: $e'),
        );
  }

  // ---------------------------------------------------------------------
  // Events.

  void _onEvents(JSArray<RuntimeEventJs> events) {
    if (_disposed) return;
    for (final event in events.toDart) {
      final message = event.message;
      switch (event.type) {
        case _typeStyleLoaded:
          // The overlays are installed in the new style before it renders.
          _styleLoadEvents++;
          _attributionDirty = true;
          _signal();
          _events.add(const StyleLoaded());
        case _typeSourceChanged:
          // GeoJSON sources of overlays have no attribution, and each update
          // of their data raises this event.
          final payload = event.payload;
          if (payload.kind == 'sourceChanged' &&
              _overlaySourceKinds[(payload.value!['sourceId']! as JSString)
                      .toDart] !=
                  SourceKind.geoJson) {
            _attributionDirty = true;
            _signal();
          }
        case _typeLoadingStarted:
          _spritesPending.clear();
        case _typeSpriteRequested || _typeSpriteLoaded || _typeSpriteError:
          final payload = event.payload;
          if (payload.kind == 'sprite') {
            final id = (payload.value!['id']! as JSString).toDart;
            if (event.type == _typeSpriteRequested) {
              _spritesPending.add(id);
            } else {
              _spritesPending.remove(id);
            }
            _signal();
          }
        case _typeTileAction:
          // A failed tile of an overlay's source is a load failure. The event
          // has no cause.
          final payload = event.payload;
          if (payload.kind != 'tileAction') break;
          final action = payload.value!;
          final source = (action['sourceId']! as JSString).toDart;
          if ((action['operation']! as JSNumber).toDartInt != _tileError ||
              !_overlaySourceKinds.containsKey(source)) {
            break;
          }
          final tile = action['tileId']! as JSObject;
          int coordinate(String name) => (tile[name]! as JSNumber).toDartInt;
          _events.add(
            LoadingFailed(
              'Failed to load the tile ${coordinate('canonicalZ')}/'
              '${coordinate('canonicalX')}/${coordinate('canonicalY')} of the '
              'source "$source"',
            ),
          );
        case _typeLoadingFailed:
          _events.add(
            LoadingFailed(message.isEmpty ? 'map loading failed' : message),
          );
        case _typeRenderError:
          _events.add(RenderError(message.isEmpty ? 'render error' : message));
        case _typeIdle:
          _events.add(const MapIdle());
        case _typeGlyphsError:
          final payload = event.payload;
          if (payload.kind == 'glyphs') {
            _events.add(LoadingFailed(_glyphFailure(payload.value!, message)));
          }
        case _typeCameraNotch:
          final payload = event.payload;
          if (payload.kind == 'cameraNotch') {
            final notch = payload.value!;
            _events.add(
              CameraNotch(
                axis: (notch['axis']! as JSNumber).toDartInt,
                kind: (notch['kind']! as JSNumber).toDartInt,
                value: (notch['value']! as JSNumber).toDartDouble,
              ),
            );
          }
        case _typeCameraWillChange || _typeCameraDidChange:
          final payload = event.payload;
          if (payload.kind == 'cameraChange') {
            _cameraSource = (payload.value!['source']! as JSNumber).toDartInt;
          }
          _settlePending = true;
          _checkSettled();
      }
    }
  }

  // GlyphFailureMessage() of the C++ core, so that each failed attempt at a
  // glyph range has the same message, which Dart reports once.
  static String _glyphFailure(JSObject glyphs, String error) {
    final fonts = (glyphs['fontStack']! as JSArray<JSString>).toDart
        .map((font) => font.toDart)
        .join(', ');
    final message = (glyphs['fontFace']! as JSBoolean).toDart
        ? 'Failed to load the font file for font stack $fonts'
        : 'Failed to load glyph range '
              '${(glyphs['first']! as JSNumber).toDartInt}-'
              '${(glyphs['last']! as JSNumber).toDartInt} '
              'for font stack $fonts';
    return '$message: ${error.isEmpty ? 'unknown error' : error}';
  }

  // CheckSettled() of the C++ core (design D243).
  void _checkSettled() {
    if (!_ownsCamera || !_settlePending || _disposed) return;
    final snapshot = _map.getSnapshot();
    if (snapshot.transitionInProgress || snapshot.gestureInProgress) {
      _settleTimer ??= Timer(_settleCheck, () {
        _settleTimer = null;
        _checkSettled();
      });
      return;
    }
    _settlePending = false;
    _events.add(
      CameraSettled(bigIntToInt(snapshot.latestRenderUpdateGeneration)),
    );
  }

  void _report(Object error) {
    if (!_disposed) _events.add(RenderError('$error'));
  }

  // ---------------------------------------------------------------------
  // The frame loop.

  void _onLifecycle(AppLifecycleState state) {
    _setPageHidden(
      state == AppLifecycleState.hidden || state == AppLifecycleState.paused,
    );
  }

  void _setPageHidden(bool hidden) {
    if (hidden == _pageHidden) return;
    final wasAsleep = _asleep;
    _pageHidden = hidden;
    _sleepChanged(wasAsleep);
  }

  void _sleepChanged(bool wasAsleep) {
    if (_asleep == wasAsleep) return;
    if (_asleep) {
      _sleeps++;
      return;
    }
    _redraw = true;
    _scheduleFrame();
  }

  void _scheduleFrame() {
    if (_frameCallbackId != null || _disposed) return;
    _frameCallbackId = SchedulerBinding.instance.scheduleFrameCallback(
      _beginFrame,
    );
  }

  // Flutter's frame callback, before the build in which the view chooses a
  // frame: demands a frame if the map has something new, and services the
  // map, which renders it.
  void _beginFrame(Duration _) {
    _frameCallbackId = null;
    if (_disposed || !_attached) return;
    _inFlutterFrame = true;
    try {
      _sync();
      // A frame demanded before a camera's update has completed would render
      // the previous camera.
      if (_redraw && !_asleep && _camerasPending == 0) {
        _redraw = false;
        _demandFrame();
      }
      _service();
    } finally {
      _inFlutterFrame = false;
    }
    _checkSettled();
  }

  void _demandFrame() {
    try {
      _map.demandFrame(JSObject());
    } on Object catch (e) {
      if (!_replaceLostTarget()) _report('the frame demand failed: $e');
    }
  }

  // The map's driver-work wake. Work between Flutter frames, such as an
  // attach, is serviced at once; a frame that it renders waits for the next
  // Flutter frame.
  void _onDriverWork() {
    if (_inFlutterFrame) return;
    if (_disposed) {
      _serviceDisposed();
      return;
    }
    _service();
  }

  void _onRedraw() {
    _redraw = true;
    if (!_asleep) _scheduleFrame();
  }

  void _service() {
    if (!_hasTarget) return;
    if (_servicing) {
      _serviceAgain = true;
      return;
    }
    _servicing = true;
    try {
      do {
        _serviceAgain = false;
        final start = DateTime.now();
        _map.serviceDriverWork();
        final elapsed = DateTime.now().difference(start);
        _serviceCount++;
        _serviceTotal += elapsed;
        if (elapsed > _serviceMax) _serviceMax = elapsed;
        _map.drainFrameResults().toDart.forEach(_handleFrameResult);
      } while (_serviceAgain && !_disposed);
    } on Object catch (e) {
      _report('rendering failed: $e');
    } finally {
      _servicing = false;
    }
  }

  void _handleFrameResult(RenderFrameResultJs result) {
    if (result.disposition == _resultFailed) {
      if (!_replaceLostTarget()) {
        _report('frame failed: ${_map.getRenderFailure()}');
      }
      return;
    }
    if (result.disposition != _resultRendered) return;
    _renderedFrames++;
    if (result.needsRepaint) {
      _needsRepaintFrames++;
      _onRedraw();
    }
    final frame = _record(result);
    if (_newest != null) _renderAheadFrames++;
    _newest = frame;
    _queryFrame = frame;
    if (_queries.isNotEmpty) _signal();
    _readyFrame = frame;
    _readyFrames.add(frame);
  }

  // RenderedFrameInfo() and FrameGround::Record() of the C++ core.
  FrameCamera _record(RenderFrameResultJs result) {
    final view = result.view;
    final generation = bigIntToInt(result.mapUpdateGeneration);
    // The newest of Dart's cameras whose update the frame includes.
    var newest = -1;
    for (var i = 0; i < _cameraGenerations.length; ++i) {
      if (_cameraGenerations[i].generation <= generation) newest = i;
    }
    if (newest >= 0) {
      _appliedSeq = _cameraGenerations[newest].seq;
      _cameraGenerations.removeRange(0, newest);
    }
    final camera = view.camera;
    final extent = view.extent;
    final transform = result.frameTransform;
    final m = transform.matrix;
    final matrix = Float64List.fromList([
      for (final column in [m.x, m.y, m.z, m.w]) ...[
        column.x,
        column.y,
        column.z,
        column.w,
      ],
    ]);
    final focus = camera.focus;
    final frameCamera = FrameCamera(
      frameId: _nextFrameId++,
      camera: MapCamera(
        latitude: camera.center.latitude,
        longitude: camera.center.longitude,
        zoom: camera.zoom,
        bearing: camera.bearing,
      ),
      physicalSize: Size(
        (extent.width * extent.scaleFactor).roundToDouble(),
        (extent.height * extent.scaleFactor).roundToDouble(),
      ),
      scaleFactor: extent.scaleFactor,
      displayTime: null,
      seq: _appliedSeq,
      view: FrameView(
        pitch: camera.pitch,
        centerAltitude: camera.centerAltitude,
        focusX: focus.x,
        focusY: focus.y,
        roll: camera.roll,
        fieldOfView: camera.fieldOfView,
        matrix: matrix,
        clipDepthRange: transform.clipDepthRange,
        cameraSource: NativeCameraSource.values[_cameraSource.clamp(0, 2)],
        mapUpdateGeneration: generation,
        globe: transform.globe,
      ),
    );
    _lastView = view;
    final index = frameCamera.frameId % _keptFrames;
    final frame = _Frame(frameCamera, view);
    _kept[index] = frame;
    if (_markers.isNotEmpty) _recordMarkers(frame);
    return frameCamera;
  }

  void _recordMarkers(_Frame frame) {
    for (final MapEntry(key: list, :value) in _markers.entries) {
      final coordinates = value.coordinates;
      try {
        final points = _map
            .pixelsForLatLngs(
              frame.view,
              [for (final c in coordinates) _latLngJs(c)].toJS,
            )
            .toDart;
        final out = Float64List(3 * coordinates.length);
        final globe = frame.camera.view!.globe;
        for (var i = 0; i < coordinates.length; ++i) {
          final (:hidden, :elevation) = _locationOf(
            frame.view,
            coordinates[i],
            globe: globe,
          );
          out[3 * i] = hidden ? double.nan : points[i].x;
          out[3 * i + 1] = hidden ? double.nan : points[i].y;
          out[3 * i + 2] = elevation;
        }
        frame.positions[list] = (points: out, version: value.version);
      } on Object {
        frame.positions.remove(list);
      }
    }
  }

  static JSObject _latLngJs(LatLng c) =>
      {'latitude': c.latitude, 'longitude': c.longitude}.jsify()! as JSObject;

  // Whether the globe hides [coordinate] (design D434 of the globe-markers
  // change), and the elevation of the terrain there, or 0.
  ({bool hidden, double elevation}) _locationOf(
    MapViewJs view,
    LatLng coordinate, {
    required bool globe,
  }) {
    final info = _map.getLocationInfo(
      view,
      _latLngJs(coordinate),
      _locationElevation | (globe ? _locationOccluded : 0),
    );
    return (
      hidden: info.occluded ?? false,
      elevation: info.elevationMeters ?? 0,
    );
  }

  ScreenPointJs _pixelOf(MapViewJs view, JSObject latLng) =>
      _map.pixelsForLatLngs(view, [latLng].toJS).toDart.single;

  _Frame? _find(int frameId) {
    if (frameId <= 0) return null;
    final frame = _kept[frameId % _keptFrames];
    if (frame != null && frame.camera.frameId == frameId) return frame;
    final displayed = _displayed;
    return displayed != null && displayed.camera.frameId == frameId
        ? displayed
        : null;
  }

  // ---------------------------------------------------------------------
  // The render target.

  Future<void> _attach(Size size, double ratio) async {
    _attaching = true;
    var failed = false;
    try {
      final extent = _extentOf(size, ratio);
      await _map.resize(extent).toDart;
      if (_disposed) return;
      _setCanvasSize(size, ratio);
      final canvasObject = _module.binding.webObject.of(canvas);
      final Future<JSAny?> attached;
      try {
        attached = _map
            .attachTarget(
              {
                    'kind': 'webCanvas',
                    'value': {
                      'logicalSize': {
                        'width': size.width,
                        'height': size.height,
                      },
                      'canvas': canvasObject.handle,
                    },
                  }.jsify()!
                  as JSObject,
              null,
              {
                    'driver': _callerGraphicsThread,
                    'redrawWake': {'callback': _onRedraw.toJS},
                    'driverWorkWake': {'callback': _onDriverWork.toJS},
                  }.jsify()!
                  as JSObject,
            )
            .toDart;
      } finally {
        canvasObject.close();
      }
      _hasTarget = true;
      _service();
      await attached;
      if (_disposed) return;
      _sessionAttachments++;
      _attached = true;
      _targetSize = size;
      _targetRatio = ratio;
      _redraw = true;
      _scheduleFrame();
    } on Object catch (e) {
      if (_disposed) return;
      failed = true;
      _report('the map failed to attach to its canvas: $e');
      await _detach();
      _signal();
    } finally {
      _attaching = false;
    }
    // After a failure, the next size attaches again.
    if (failed && size == _logicalSize && ratio == _pixelRatio) return;
    _applySize();
  }

  // The map refuses an attach until a target that failed is detached.
  Future<void> _detach() async {
    if (!_hasTarget) return;
    final detached = _map.detachTarget().toDart;
    _service();
    try {
      await detached;
    } on Object {
      if (_disposed) return;
      try {
        _map.abandonTarget(false);
      } on Object catch (e) {
        _report('the map failed to detach from its canvas: $e');
      }
      _service();
    }
    if (!_disposed) _hasTarget = false;
  }

  // When the browser lost the canvas's WebGL2 context or the WebGPU device,
  // detaches the target, attaches the canvas again and returns true. On a
  // lost context, the attach completes once the browser restores it.
  bool _replaceLostTarget() {
    if (!_attached) return false;
    final snapshot = _map.getRenderSnapshot();
    if (snapshot.state != _renderFailed ||
        snapshot.failureStatus != _targetLost) {
      return false;
    }
    _attached = false;
    _attaching = true;
    unawaited(
      _detach().whenComplete(() {
        _attaching = false;
        _applySize();
      }),
    );
    return true;
  }

  // Applies the size that resize() set last to the target.
  void _applySize() {
    final size = _logicalSize, ratio = _pixelRatio;
    if (size == null || ratio == null || _disposed || _attaching) return;
    if (!_attached) {
      unawaited(_attach(size, ratio));
      return;
    }
    if (size == _targetSize && ratio == _targetRatio) return;
    _targetSize = size;
    _targetRatio = ratio;
    _setCanvasSize(size, ratio);
    _map
        .resize(_extentOf(size, ratio))
        .toDart
        .then(
          (_) => _onRedraw(),
          onError: (Object e) {
            if (_disposed || !_attached || _replaceLostTarget()) return;
            _report('resize failed: $e');
          },
        );
  }

  // The library sets the canvas's width and height at the render after a
  // resize, so that the browser never shows it cleared.
  void _setCanvasSize(Size size, double ratio) {
    canvas.style
      ..width = '${size.width}px'
      ..height = '${size.height}px';
    if (!_attached) {
      canvas
        ..width = (size.width * ratio).round()
        ..height = (size.height * ratio).round();
    }
  }

  static JSObject _extentOf(Size size, double ratio) =>
      {
            'width': size.width,
            'height': size.height,
            'scaleFactor': ratio,
          }.jsify()!
          as JSObject;

  // After a dispose, the map is serviced until it accepts no more service.
  void _serviceDisposed() {
    if (!_hasTarget) return;
    try {
      _map.serviceDriverWork();
    } on Object {
      _hasTarget = false;
    }
  }

  // ---------------------------------------------------------------------
  // MapTextureController.

  @override
  List<int> get textureIds => const [];

  @override
  Stream<MapEvent> get events => _events.stream;

  @override
  ValueListenable<List<String>> get attribution => _attribution;

  @override
  Stream<FrameCamera> get frames => _frames.stream;

  @override
  FrameCamera? get displayedFrame => _displayedFrame;

  @override
  Stream<FrameCamera> get readyFrames => _readyFrames.stream;

  @override
  FrameCamera? get readyFrame => _readyFrame;

  @override
  FrameCamera? get selectedFrame => _selectedFrame;

  @override
  bool get isDisposed => _disposed;

  void _checkNotDisposed() {
    if (_disposed) throw const MapTextureDisposedException();
  }

  // Counts the style loads, so that a style that an asset delivers after a
  // later load isn't applied.
  int _styleLoads = 0;

  @override
  void loadStyleUrl(String url) {
    _checkNotDisposed();
    final load = ++_styleLoads;
    if (!url.startsWith('asset://')) {
      _submitStyle(
        'mln_map_set_style',
        () => _map.discarding.setStyle(jsonDocumentAt(url)),
      );
      return;
    }
    // The library can't load the asset, so Dart loads it and the URLs in it.
    final resolved = resolveAssetUrl(url);
    web.window
        .fetch(resolved.toJS)
        .toDart
        .then((response) async {
          if (!response.ok) {
            throw MapTextureException(
              'Failed to load the asset $url: HTTP ${response.status}',
            );
          }
          return (await response.text().toDart).toDart;
        })
        .then((json) {
          if (load == _styleLoads && !_disposed) _setStyleJson(json);
        }, onError: _styleFailed);
  }

  @override
  void loadStyleJson(String json) {
    _checkNotDisposed();
    ++_styleLoads;
    _setStyleJson(json);
  }

  void _setStyleJson(String json) {
    final Object? parsed;
    try {
      parsed = jsonDecode(json);
    } on FormatException catch (e) {
      _styleFailed('the style is not valid JSON: ${e.message}');
      return;
    }
    _submitStyle(
      'mln_map_set_style',
      () => _map.discarding.setStyle(
        jsonDocumentOf(resolveStyleAssets(parsed).jsify()),
      ),
    );
  }

  // A style that fails to load raises a loading-failed event, which carries
  // the message, so only a refused call is reported here, as the C++ core
  // reports it.
  void _submitStyle(String what, void Function() submit) {
    _styleCommands++;
    try {
      submit();
    } on Object catch (e) {
      _report('$what: $e');
    }
  }

  void _styleFailed(Object error) {
    if (_disposed) return;
    _events.add(
      LoadingFailed(error is MapTextureException ? error.message : '$error'),
    );
  }

  @override
  int setCamera(MapCamera camera) {
    _checkNotDisposed();
    if (_ownsCamera) {
      throw const MapTextureException('the map owns its camera');
    }
    final seq = ++_seq;
    _camerasPending++;
    _map
        .updateCamera(
          {
                'mode': 0,
                'camera': {
                  'center': {
                    'latitude': camera.latitude,
                    'longitude': camera.longitude,
                  },
                  'zoom': camera.zoom,
                  'bearing': camera.bearing,
                },
              }.jsify()!
              as JSObject,
        )
        .toDart
        .then(
          (completion) {
            _camerasPending--;
            _cameraGenerations.add((
              generation: bigIntToInt(completion.renderUpdateGeneration),
              seq: seq,
            ));
            if (_redraw) _scheduleFrame();
          },
          onError: (Object e) {
            _camerasPending--;
            _report('mln_map_update_camera: $e');
          },
        );
    return seq;
  }

  @override
  FrameCamera? selectNewest() {
    _checkNotDisposed();
    final frame = _newest;
    if (frame == null) return null;
    _newest = null;
    _selectedFrame = frame;
    _displayedFrame = frame;
    final kept = _find(frame.frameId);
    if (kept != null) _displayed = kept;
    _presentedFrames++;
    _frames.add(frame);
    return frame;
  }

  @override
  void resize(Size logicalSize, double pixelRatio) {
    _checkNotDisposed();
    if (logicalSize == _logicalSize && pixelRatio == _pixelRatio) return;
    _logicalSize = logicalSize;
    _pixelRatio = pixelRatio;
    _applySize();
  }

  @override
  void setDisplayRefreshRate(double hz) => _checkNotDisposed();

  @override
  void setHidden(bool hidden) {
    _checkNotDisposed();
    if (hidden == _hidden) return;
    final wasAsleep = _asleep;
    _hidden = hidden;
    _sleepChanged(wasAsleep);
  }

  @override
  MapTextureStats stats() {
    _checkNotDisposed();
    return MapTextureStats(
      renderedFrames: _renderedFrames,
      presentedFrames: _presentedFrames,
      renderAheadFrames: _renderAheadFrames,
      renderUpdateCount: _serviceCount,
      renderUpdateTotal: _serviceTotal,
      renderUpdateMax: _serviceMax,
      needsRepaintFrames: _needsRepaintFrames,
      maxSlotsInUse: 1,
      sleeps: _sleeps,
      sessionAttachments: _sessionAttachments,
    );
  }

  // ApplyCameraCommand() of the C++ core.
  JSObject _animation(int requestId, double durationMs) =>
      {
            if (durationMs >= 0) 'durationMs': durationMs,
            'endHandler': {
              'callback': ((JSObject end) {
                if (_disposed) return;
                _events.add(
                  CameraTransitionEnded(
                    requestId,
                    (end['outcome']! as JSNumber).toDartInt,
                  ),
                );
              }).toJS,
            },
          }.jsify()!
          as JSObject;

  void _submitCameraCommand(
    int requestId,
    String what,
    Future<Object?> Function() submit,
  ) {
    Future<Object?> command;
    try {
      command = submit();
    } on Object catch (e) {
      command = Future.error(e);
    }
    command.then(
      (_) {},
      onError: (Object e) {
        _report('$what: $e');
        if (!_disposed) _events.add(CameraTransitionEnded(requestId, 1));
      },
    );
  }

  void _checkOwnsCamera() {
    _checkNotDisposed();
    if (!_ownsCamera) {
      throw const MapTextureException("the map doesn't own its camera");
    }
  }

  @override
  void cameraCommand(
    int requestId,
    int mode,
    NativeCamera camera, {
    double durationMs = -1,
  }) {
    _checkOwnsCamera();
    final update =
        {'mode': mode, 'camera': _cameraOptionsOf(camera)}.jsify()! as JSObject;
    update['animation'] = _animation(requestId, durationMs);
    _submitCameraCommand(
      requestId,
      'mln_map_update_camera',
      () => _map.updateCamera(update).toDart,
    );
  }

  @override
  void fitBounds(
    int requestId,
    int mode,
    NativeFit fit, {
    double durationMs = -1,
  }) {
    _checkOwnsCamera();
    final area =
        {
              'kind': 'bounds',
              'value': {
                'southwest': {'latitude': fit.south, 'longitude': fit.west},
                'northeast': {'latitude': fit.north, 'longitude': fit.east},
              },
            }.jsify()!
            as JSObject;
    final update =
        {
              'mode': mode,
              'fit': {
                ..._fitPlacementOf(fit, _map.getSnapshot().view.extent),
                if (fit.fields & 2 != 0) 'bearing': fit.bearing,
                if (fit.fields & 4 != 0) 'pitch': fit.pitch,
              },
            }.jsify()!
            as JSObject;
    update['animation'] = _animation(requestId, durationMs);
    _submitCameraCommand(
      requestId,
      'mln_map_fit_camera',
      () => _map.fitCamera(area, update).toDart,
    );
  }

  // The margin and focus of a fit, as FitPlacementOf() of the C++ core makes
  // them (design D560).
  static Map<String, Object> _fitPlacementOf(
    NativeFit fit,
    LogicalExtentJs extent,
  ) {
    final padded = fit.fields & 1 != 0;
    final top = padded ? fit.paddingTop : 0.0;
    final left = padded ? fit.paddingLeft : 0.0;
    final bottom = padded ? fit.paddingBottom : 0.0;
    final right = padded ? fit.paddingRight : 0.0;
    final width = extent.width;
    final height = extent.height;
    return {
      'margin': {'top': top, 'left': left, 'bottom': bottom, 'right': right},
      if (width > 0 && height > 0)
        'focus': {
          'x': (left + (width - left - right) / 2) / width,
          'y': (top + (height - top - bottom) / 2) / height,
        },
    };
  }

  @override
  void cancelTransitions() {
    _checkOwnsCamera();
    _map.cancelCameraTransitions().toDart.then(
      (_) {},
      onError: (Object e) => _report('mln_map_cancel_camera_transitions: $e'),
    );
  }

  @override
  void setLimits(NativeLimits limits) {
    _checkOwnsCamera();
    _map
        .setOptions(_limitsOf(limits))
        .toDart
        .then(
          (_) {},
          onError: (Object e) => _report('mln_map_set_options: $e'),
        );
  }

  @override
  void createGestureRecognizer(NativeGestureOptions options) {
    _checkNotDisposed();
    if (!_ownsCamera || _recognizer != null) {
      throw const MapTextureException(
        "the map has a recognizer or doesn't own its camera",
      );
    }
    try {
      _recognizer = _map.gestureRecognizerCreate(_gestureOptionsOf(options));
    } on Object catch (e) {
      throw MapTextureException('$e');
    }
    _applyMotion(options);
  }

  GestureRecognizerJs _recognizerOrThrow() {
    _checkNotDisposed();
    final recognizer = _recognizer;
    if (recognizer == null) {
      throw const MapTextureException('the map has no gesture recognizer');
    }
    return recognizer;
  }

  @override
  void setGestureOptions(NativeGestureOptions options) {
    final recognizer = _recognizerOrThrow();
    try {
      recognizer.setOptions(_gestureOptionsOf(options));
    } on Object catch (e) {
      throw MapTextureException('$e');
    }
    _applyMotion(options);
  }

  @override
  GestureResult handleGesture(GestureInput input, double timeMs) {
    final recognizer = _recognizerOrThrow();
    try {
      return _gestureResultOf(
        recognizer.handle(_gestureInputOf(input), timeMs),
      );
    } on Object catch (e) {
      throw MapTextureException('$e');
    }
  }

  @override
  GestureResult tickGesture(double timeMs) {
    final recognizer = _recognizerOrThrow();
    try {
      return _gestureResultOf(
        recognizer.handle({'kind': 'tick'}.jsify()! as JSObject, timeMs),
      );
    } on Object catch (e) {
      throw MapTextureException('$e');
    }
  }

  // GestureInputOf() of the C++ core.
  static JSObject _gestureInputOf(GestureInput input) {
    final position = {'x': input.position.dx, 'y': input.position.dy};
    final pointer = {'id': input.pointerId, 'position': position};
    final Map<String, Object> tagged = switch (input.type) {
      GestureInputType.pointerDown => {
        'kind': 'pointerDown',
        'value': {
          ...pointer,
          'kind': input.pointerKind,
          'dragAction': input.dragAction,
          'flags': input.flags,
        },
      },
      GestureInputType.pointerMove => {'kind': 'pointerMove', 'value': pointer},
      GestureInputType.pointerUp => {'kind': 'pointerUp', 'value': pointer},
      GestureInputType.pointerCancel => {
        'kind': 'pointerCancel',
        'value': pointer,
      },
      GestureInputType.modes => {'kind': 'modes', 'value': input.modes},
      GestureInputType.delta => {
        'kind': 'delta',
        'value': {
          'hasAnchor': input.hasAnchor,
          'anchor': position,
          'discrete': input.discrete,
          'pan': {'x': input.pan.dx, 'y': input.pan.dy},
          'zoom': input.zoom,
          'bearing': input.bearing,
          'pitch': input.pitch,
        },
      },
      GestureInputType.deltaEnd => {
        'kind': 'deltaEnd',
        'value': <String, Object>{},
      },
      GestureInputType.deltaCancel => {'kind': 'deltaCancel'},
      _ => throw MapTextureException('unknown gesture input ${input.type}'),
    };
    return tagged.jsify()! as JSObject;
  }

  // GestureResultOf() of the C++ core.
  static GestureResult _gestureResultOf(GestureResultJs result) {
    final events = <GestureEvent>[];
    for (final event in result.events.toDart) {
      final type = _gestureEventTypes[event.kind];
      final value = event.value;
      if (type == null || value == null) continue;
      final position = value['position']! as ScreenPointJs;
      events.add(
        GestureEvent(
          type: type,
          pointerId: (value['id']! as JSNumber).toDartInt,
          position: Offset(position.x, position.y),
        ),
      );
    }

    final box = result.boxZoom;
    return GestureResult(
      handled: result.handled,
      nextTick: GestureNextTick.values[result.nextTick.clamp(0, 2)],
      nextTickMs: result.nextTickMs,
      boxZoom: result.boxZoomActive
          ? Rect.fromPoints(
              Offset(box.min.x, box.min.y),
              Offset(box.max.x, box.max.y),
            )
          : null,
      events: events,
    );
  }

  @override
  int setMarkers(int list, List<LatLng> coordinates) {
    _checkNotDisposed();
    final version = ++_nextMarkerVersion;
    if (coordinates.isEmpty) {
      _markers.remove(list);
    } else {
      _markers[list] = (
        coordinates: List.unmodifiable(coordinates),
        version: version,
      );
    }
    return version;
  }

  @override
  ({Float64List points, int version})? markerPositions(
    int frameId,
    int list,
    int capacity,
  ) {
    if (_disposed || capacity <= 0) return null;
    final positions = _find(frameId)?.positions[list];
    if (positions == null || positions.points.length > 3 * capacity) {
      return null;
    }
    return positions;
  }

  @override
  ({double x, double y, double elevation})? frameProject(
    int frameId,
    LatLng coordinate,
  ) {
    if (_disposed) return null;
    final frame = _find(frameId);
    if (frame == null) return null;
    try {
      final point = _pixelOf(frame.view, _latLngJs(coordinate));
      final (:hidden, :elevation) = _locationOf(
        frame.view,
        coordinate,
        globe: frame.camera.view!.globe,
      );
      return (
        x: hidden ? double.nan : point.x,
        y: hidden ? double.nan : point.y,
        elevation: elevation,
      );
    } on Object {
      return null;
    }
  }

  @override
  LatLng? frameUnproject(int frameId, Offset position) {
    if (_disposed) return null;
    final frame = _find(frameId);
    if (frame == null) return null;
    try {
      final point = {'x': position.dx, 'y': position.dy}.jsify()! as JSObject;
      final coordinate = _map
          .latLngsForPixels(frame.view, [point].toJS, true)
          .toDart
          .single;
      // Outside a globe, the conversion gives a coordinate on its edge
      // (design D436 of the globe-markers change).
      if (frame.camera.view!.globe) {
        final back = _pixelOf(frame.view, coordinate);
        if ((Offset(back.x, back.y) - position).distance > 1) return null;
      }
      return LatLng(coordinate.latitude, coordinate.longitude);
    } on Object {
      return null;
    }
  }

  @override
  Offset? projectForTesting(double latitude, double longitude) {
    _checkNotDisposed();
    final view = _lastView;
    if (view == null) return null;
    final point = _pixelOf(view, _latLngJs(LatLng(latitude, longitude)));
    return Offset(point.x, point.y);
  }

  // ---------------------------------------------------------------------
  // Overlays, feature state, style calls, queries and attribution (designs
  // D458 to D460 of the add-web-map-features change): ApplyCommands(),
  // SyncOverlays(), SyncAttribution() and RunQueries() of the C++ core.

  final _overlays = OverlayState();
  final _featureStates = FeatureStateStore();
  final _styleCalls = PendingStyleCalls();

  // The overlay, feature-state and style calls, applied in call order (D460).
  final _commands = <void Function()>[];
  bool _syncScheduled = false;

  // The style loads that the map reported, and the count that the overlays
  // have seen; the style commands submitted.
  int _styleLoadEvents = 0;
  int _styleLoadsSeen = 0;
  int _styleCommands = 0;
  final _spritesPending = <String>{};
  Map<String, SourceKind> _overlaySourceKinds = const {};

  // The style's lists that the overlays' plan reads.
  int _styleListsRequest = 0;
  bool _styleListsPending = false;
  int _styleListsStyleCommands = 0;
  int _styleListsStyleLoads = 0;
  List<StyleLayer>? _listedLayers;
  Set<String>? _listedSources;
  String? _styleListsError;

  final _rejections = <_Rejection>[];
  final _imageChecks = <({String id, bool inStyle, int styleLoads})>[];

  bool _attributionDirty = false;
  bool _attributionPending = false;
  List<String>? _listedAttribution;
  List<String> _emittedAttribution = const [];

  // FeatureStateFence of the C++ core: a query waits until a rendered frame
  // includes every feature-state call made before it.
  int _stateQueued = 0;
  int _stateQueuedBeforeQueries = 0;
  int _stateApplied = 0;
  int _stateSubmitted = 0;
  int _stateCompleted = 0;
  int _stateGeneration = 0;

  final _queries = <_Query>[];
  Future<void> _queryChain = Future.value();

  /// The overlay sources that the map added to the style.
  @visibleForTesting
  int overlaySourceAddsForTesting = 0;

  /// The `terrainDrapeMemoryLimit` of the options that the map was created
  /// with, or `null` without one.
  @visibleForTesting
  int? get terrainDrapeMemoryLimitForTesting {
    final limit = _createOptions['terrainDrapeMemoryLimit'];
    return limit == null
        ? null
        : int.parse(
            globalContext.callMethod<JSString>('String'.toJS, limit).toDart,
          );
  }

  /// The tile detail tolerance that the map uses.
  @visibleForTesting
  double get lodZoomToleranceForTesting =>
      _map.getSnapshot().tile.lodZoomTolerance;

  /// The IDs of the style's layers, from bottom to top.
  @visibleForTesting
  Future<List<String>> styleLayerIdsForTesting() async => [
    for (final layer in (await _map.listStyleLayers().toDart).toDart) layer.id,
  ];

  void _enqueue(void Function() command) {
    _commands.add(command);
    _signal();
  }

  void _signal() {
    if (_syncScheduled || _disposed) return;
    _syncScheduled = true;
    scheduleMicrotask(_sync);
  }

  void _sync() {
    _syncScheduled = false;
    if (_disposed) return;
    while (_commands.isNotEmpty) {
      final commands = [..._commands];
      _commands.clear();
      for (final command in commands) {
        command();
      }
    }
    _syncOverlays();
    _syncAttribution();
    _runQueries();
  }

  static String _statusMessage(String what, int status, String detail) =>
      '$what failed with status $status${detail.isEmpty ? '' : ': $detail'}';

  void _overlayCommand(List<OverlayOp> Function() apply) => _enqueue(() {
    for (final op in apply()) {
      _perform(op);
    }
    _overlaySourceKinds = _overlays.sourceKinds();
  });

  void _syncOverlays() {
    if (_styleLoadEvents != _styleLoadsSeen) {
      _styleLoadsSeen = _styleLoadEvents;
      _overlays.styleLoaded();
      // The style load removed every feature's state.
      _restoreFeatureStates();
    }
    _overlays.setSpritesSettled(_spritesPending.isEmpty);
    // Before the style's lists, which the map completed after the rejected
    // operations.
    final rejections = [..._rejections];
    _rejections.clear();
    for (final rejection in rejections) {
      if (rejection.styleLoads != _styleLoadsSeen) continue;
      if (!rejection.blocks ||
          _overlays.rejected(
            rejection.overlayId,
            rejection.itemId,
            rejection.version,
          )) {
        _overlayFailed(
          OverlayFailure.rejected,
          rejection.itemId,
          rejection.message,
        );
      }
    }
    final checks = [..._imageChecks];
    _imageChecks.clear();
    for (final check in checks) {
      if (check.styleLoads != _styleLoadsSeen) continue;
      _overlays.imageChecked(check.id, check.inStyle);
    }
    final layers = _listedLayers;
    final sources = _listedSources;
    final error = _styleListsError;
    if (_styleListsPending &&
        (error != null || (layers != null && sources != null))) {
      _styleListsPending = false;
      if (_styleListsStyleCommands != _styleCommands ||
          _styleListsStyleLoads != _styleLoadsSeen) {
        _overlays.markDirty();
      } else if (error != null) {
        _report(error);
      } else {
        for (final op in _overlays.plan(StyleSnapshot(layers!, sources!)).ops) {
          _perform(op);
        }
      }
    }
    for (final id in _overlays.takeImagesToCheck()) {
      _requestImageCheck(id);
    }
    if (!_styleListsPending && _overlays.needsStyleLists) {
      _overlays.styleListsRequested();
      _requestStyleLists();
    }
  }

  void _requestStyleLists() {
    final request = ++_styleListsRequest;
    _listedLayers = null;
    _listedSources = null;
    _styleListsError = null;
    void failed(String what, int status, String message) {
      if (request != _styleListsRequest) return;
      _styleListsError = _statusMessage(what, status, message);
      _signal();
    }

    final JSPromise<JSArray<StyleLayerInfoJs>> layers;
    final JSPromise<JSAny?> sources;
    try {
      layers = _map.listStyleLayers();
      sources = _map.listStyleSources();
    } on Object catch (e) {
      _report('mln_map_list_style_layers: $e');
      return;
    }
    settle(
      layers,
      (list) {
        if (request != _styleListsRequest) return;
        _listedLayers = [
          for (final layer in list.toDart) StyleLayer(layer.id, layer.type),
        ];
        _signal();
      },
      (status, message) => failed('mln_map_list_style_layers', status, message),
    );
    settle(
      sources,
      (list) {
        if (request != _styleListsRequest) return;
        _listedSources = _sourcesOf(list).keys.toSet();
        _signal();
      },
      (status, message) =>
          failed('mln_map_list_style_sources', status, message),
    );
    _styleListsPending = true;
    _styleListsStyleCommands = _styleCommands;
    _styleListsStyleLoads = _styleLoadsSeen;
  }

  // The sources in the result of `listStyleSources()`, by ID.
  static Map<String, Object?> _sourcesOf(JSAny? list) =>
      jsonDecode(stringifyJson(list) ?? '{}') as Map<String, Object?>;

  void _requestImageCheck(String id) {
    final loads = _styleLoadsSeen;
    void checked(bool inStyle) {
      _imageChecks.add((id: id, inStyle: inStyle, styleLoads: loads));
      _signal();
    }

    try {
      // A lookup that fails, as while a style loads, finds no image: the
      // style load that follows looks it up again.
      settle(
        _map.getStyleImage(id),
        (image) => checked(image != null && !image.isUndefinedOrNull),
        (_, _) => checked(false),
      );
    } on Object {
      checked(false);
    }
  }

  static String _failureMessage(OverlayFailure failure, String id) =>
      switch (failure) {
        OverlayFailure.idConflict =>
          'the style has a source, layer or image "$id", which an overlay '
              'also has',
        OverlayFailure.sourceMissing =>
          'a layer of an overlay names the source "$id", which neither the '
              'style nor an overlay has',
        OverlayFailure.anchorMissing =>
          'the style has no layer "$id" to place an overlay below',
        OverlayFailure.rejected => '',
      };

  void _overlayFailed(OverlayFailure failure, String id, String message) {
    if (!_disposed) _events.add(OverlayFailed(failure.index, id, message));
  }

  // PerformOverlayOp() of the C++ core.
  void _perform(OverlayOp op) {
    final loads = _styleLoadsSeen;
    // A call whose failure rejects the overlay.
    void submit(
      String what,
      bool blocks,
      JSPromise<CommandCompletionJs> Function() call,
    ) {
      // Data and properties of a source or layer that a style load removed
      // complete with notFound.
      final ignoreNotFound =
          op.kind == OverlayOpKind.setSourceData ||
          op.kind == OverlayOpKind.setLayerProperty;
      void reject(String message) {
        _rejections.add(
          _Rejection(op.overlayId, op.id, op.version, loads, message, blocks),
        );
        _signal();
      }

      final JSPromise<CommandCompletionJs> promise;
      try {
        promise = call();
      } on Object catch (e) {
        reject(_statusMessage('$what (${op.id})', _invalidArgument, '$e'));
        return;
      }
      settle(promise, (_) {}, (status, message) {
        // A command that a later one replaced completes with cancelled, and
        // one that runs while a style loads with invalidState; the overlays
        // are installed in the style that loads.
        if (status == _cancelled ||
            status == _invalidState ||
            (ignoreNotFound && status == _notFound)) {
          return;
        }
        reject(_statusMessage('$what (${op.id})', status, message));
      });
    }

    // A call whose failure is a render error.
    void call(
      String what,
      bool ignoreNotFound,
      JSPromise<CommandCompletionJs> Function() call,
    ) {
      final JSPromise<CommandCompletionJs> promise;
      try {
        promise = call();
      } on Object catch (e) {
        _report('$what (${op.id}): $e');
        return;
      }
      settle(promise, (_) {}, (status, message) {
        if (status == _cancelled || (ignoreNotFound && status == _notFound)) {
          return;
        }
        _report(_statusMessage('$what (${op.id})', status, message));
      });
    }

    switch (op.kind) {
      case OverlayOpKind.removeLayer:
        call(
          'mln_map_remove_style_layer',
          true,
          () => _map.removeStyleLayer(op.id),
        );
      case OverlayOpKind.removeSource:
        call(
          'mln_map_remove_style_source',
          true,
          () => _map.removeStyleSource(op.id),
        );
        _attributionDirty = true;
      case OverlayOpKind.removeImage:
        call(
          'mln_map_remove_style_image',
          true,
          () => _map.removeStyleImage(op.id),
        );
      case OverlayOpKind.report:
        _overlayFailed(op.failure, op.id, _failureMessage(op.failure, op.id));
      case OverlayOpKind.setImage:
        final image = op.image!;
        submit('mln_map_set_style_image', true, () {
          final pixels = JSObject()
            ..['width'] = image.width.toJS
            ..['height'] = image.height.toJS
            ..['stride'] = (image.width * 4).toJS
            ..['pixels'] = image.pixels.toJS;
          final options = JSObject()
            ..['pixelRatio'] = image.pixelRatio.toJS
            ..['sdf'] = image.sdf.toJS;
          return _map.setStyleImage(op.id, pixels, options);
        });
      case OverlayOpKind.addSource:
        overlaySourceAddsForTesting++;
        submit(
          'mln_map_add_style_source_json',
          true,
          () => _map.addStyleSourceJson(
            op.id,
            resolveStyleAssets(jsonDecode(op.json)).jsify(),
          ),
        );
        _attributionDirty = true;
      // The library prepares the data in the background, after the commands
      // that follow.
      case OverlayOpKind.setSourceData:
        submit(
          'mln_map_set_geo_json_source_data',
          false,
          () => _map.setGeoJsonSourceData(
            op.id,
            jsonDocumentOf(parseJson(utf8.decode(op.data!))),
          ),
        );
      case OverlayOpKind.restoreFeatureState:
        _restoreFeatureStates(op.id);
      case OverlayOpKind.addLayer:
        submit(
          'mln_map_add_style_layer_json',
          true,
          () => _map.addStyleLayerJson(parseJson(op.json), op.before),
        );
      case OverlayOpKind.moveLayer:
        call(
          'mln_map_move_style_layer',
          false,
          () => _map.moveStyleLayer(op.id, op.before),
        );
      case OverlayOpKind.setLayerProperty:
        submit(
          'mln_map_set_style_layer_property',
          true,
          () => _map.setStyleLayerProperty(op.id, op.name, parseJson(op.json)),
        );
    }
  }

  void _syncAttribution() {
    final listed = _listedAttribution;
    if (listed != null) {
      _listedAttribution = null;
      if (!_sameStrings(listed, _emittedAttribution)) {
        _emittedAttribution = listed;
        _attribution.value = List.unmodifiable(listed);
      }
    }
    if (_attributionPending || !_attributionDirty) return;
    _attributionDirty = false;
    final JSPromise<JSAny?> sources;
    try {
      sources = _map.listStyleSources();
    } on Object {
      return;
    }
    _attributionPending = true;
    settle(
      sources,
      (list) {
        _attributionPending = false;
        _listedAttribution = [
          for (final source in _sourcesOf(list).values)
            if (source case {'attribution': final String attribution}
                when attribution.isNotEmpty)
              attribution,
        ];
        _signal();
      },
      // A failed list, as while a style loads, changes nothing: the style
      // load that follows lists again.
      (_, _) {
        _attributionPending = false;
        _signal();
      },
    );
  }

  static bool _sameStrings(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; ++i) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static JSObject _selector(
    String sourceId,
    String? sourceLayerId,
    String? featureId,
    String? key,
  ) {
    final selector = JSObject()..['sourceId'] = sourceId.toJS;
    if (sourceLayerId != null) selector['sourceLayerId'] = sourceLayerId.toJS;
    // The map compares feature IDs as text, so a string names a numeric ID
    // too.
    if (featureId != null) {
      selector['featureId'] = JSObject()
        ..['kind'] = 'stringValue'.toJS
        ..['value'] = featureId.toJS;
    }
    if (key != null) selector['stateKey'] = key.toJS;
    return selector;
  }

  // SubmitFeatureState() of the C++ core: sets [state], or removes the state
  // that the selector selects when it is null. A restore ignores notFound.
  bool _submitFeatureState(
    FeatureKey feature, {
    String? key,
    String? state,
    bool restore = false,
    bool wholeSource = false,
  }) {
    final what = state != null
        ? 'mln_map_set_feature_state'
        : 'mln_map_remove_feature_state';
    final selector = _selector(
      feature.sourceId,
      feature.sourceLayerId.isEmpty ? null : feature.sourceLayerId,
      wholeSource ? null : feature.featureId,
      key,
    );
    final JSPromise<CommandCompletionJs> promise;
    try {
      promise = state != null
          ? _map.setFeatureState(selector, parseJson(state))
          : _map.removeFeatureState(selector);
    } on Object catch (e) {
      _report('$what: $e');
      return false;
    }
    _stateSubmitted++;
    settle(
      promise,
      (completion) {
        final generation = bigIntToInt(completion.renderUpdateGeneration);
        if (generation > _stateGeneration) _stateGeneration = generation;
        _stateCompleted++;
        _signal();
      },
      (status, message) {
        if (!restore || status != _notFound) {
          _report(_statusMessage(what, status, message));
        }
        _stateCompleted++;
        _signal();
      },
    );
    return true;
  }

  void _restoreFeatureStates([String? sourceId]) {
    for (final (feature, state) in _featureStates.entries()) {
      if (sourceId != null && feature.sourceId != sourceId) continue;
      _submitFeatureState(feature, state: state, restore: true);
    }
  }

  // RunQueries() of the C++ core, with the matrix of the last rendered frame.
  void _runQueries() {
    if (_queries.isEmpty) return;
    // While the map sleeps, queries wait like renders.
    if (_hasTarget && _asleep) return;
    final frame = _queryFrame;
    // While a lost target is replaced, too.
    if (frame != null && _attaching) return;
    if (_hasTarget && frame != null) {
      final mayRun =
          _stateApplied >= _stateQueuedBeforeQueries &&
          _stateCompleted >= _stateSubmitted &&
          frame.view!.mapUpdateGeneration >= _stateGeneration;
      if (!mayRun) return;
    }
    final queries = [..._queries];
    _queries.clear();
    if (!_hasTarget || frame == null) {
      for (final query in queries) {
        query.result.complete(const []);
      }
      return;
    }
    for (final query in queries) {
      final layerIds = query.layerIds;
      if (layerIds != null && layerIds.isEmpty) {
        query.result.complete(const []);
        continue;
      }
      final box = _screenBounds(frame, query.corners);
      if (box == null) {
        query.result.complete(const []);
        continue;
      }
      final geometry = JSObject()
        ..['kind'] = 'box'.toJS
        ..['value'] = {
          'min': {'x': box.left, 'y': box.top},
          'max': {'x': box.right, 'y': box.bottom},
        }.jsify();
      final options = JSObject();
      final JSPromise<JSArray<JSObject>> promise;
      try {
        if (layerIds != null) {
          options['layerIds'] = [for (final id in layerIds) id.toJS].toJS;
        }
        if (query.filterJson case final filter?) {
          options['filter'] = parseJson(filter);
        }
        promise = _map.queryRenderedFeatures(geometry, options);
      } on Object catch (e) {
        query.result.completeError(MapTextureException('$e'));
        continue;
      }
      settle(
        promise,
        (features) => query.result.complete(_queryResult(features)),
        (status, message) {
          if (status == _targetLost || status == _invalidState) {
            query.result.complete(const []);
          } else {
            query.result.completeError(
              MapTextureException(
                message.isEmpty
                    ? _statusMessage('the query', status, '')
                    : message,
              ),
            );
          }
        },
      );
    }
  }

  // QueryResultJson() of the C++ core.
  static List<Map<String, Object?>> _queryResult(JSArray<JSObject> features) {
    final decoded = jsonDecode(stringifyJson(features) ?? '[]') as List;
    return [
      for (final feature in decoded.cast<Map<String, Object?>>())
        {
          'feature': feature['feature'],
          'source': _nonEmpty(feature['sourceId']),
          'sourceLayer': _nonEmpty(feature['sourceLayerId']),
          'state': feature['state'] ?? const <String, Object?>{},
        },
    ];
  }

  static Object? _nonEmpty(Object? value) =>
      value is String && value.isEmpty ? null : value;

  // MatrixScreenBounds() of the C++ core: the logical box that contains the
  // corners in the frame, or null when a corner is behind the camera.
  static Rect? _screenBounds(FrameCamera frame, List<Offset> corners) {
    final m = frame.view!.matrix;
    final width = frame.physicalSize.width / frame.scaleFactor;
    final height = frame.physicalSize.height / frame.scaleFactor;
    final centerX = (frame.camera.longitude + 180) / 360;
    Rect? box;
    for (final corner in corners) {
      var dx = corner.dx - centerX;
      dx -= dx.roundToDouble();
      final x = centerX + dx;
      final clipX = m[0] * x + m[4] * corner.dy + m[12];
      final clipY = m[1] * x + m[5] * corner.dy + m[13];
      final clipW = m[3] * x + m[7] * corner.dy + m[15];
      if (!(clipW > 0)) return null;
      final p = Offset(
        (clipX / clipW + 1) / 2 * width,
        (1 - clipY / clipW) / 2 * height,
      );
      box = box == null
          ? Rect.fromPoints(p, p)
          : box.expandToInclude(Rect.fromPoints(p, p));
    }
    return box;
  }

  @override
  Future<List<Map<String, Object?>>> queryRenderedFeatures(
    List<Offset> worldCorners, {
    List<String>? layerIds,
    String? filterJson,
  }) {
    if (_disposed) return Future.error(const MapTextureDisposedException());
    if (worldCorners.length != 4) {
      throw ArgumentError.value(worldCorners, 'worldCorners', 'needs 4 points');
    }
    if (worldCorners.any((c) => !c.dx.isFinite || !c.dy.isFinite)) {
      return Future.error(
        const MapTextureException('native call failed with status -2'),
      );
    }
    final query = _Query(List.of(worldCorners), layerIds, filterJson);
    _queries.add(query);
    _stateQueuedBeforeQueries = _stateQueued;
    _signal();
    // Queries complete in the order of the calls.
    final result = Completer<List<Map<String, Object?>>>();
    _queryChain = _queryChain.then(
      (_) => query.result.future.then(
        result.complete,
        onError: result.completeError,
      ),
    );
    return result.future;
  }

  static const _invalidArgumentStatus = MapTextureException(
    'native call failed with status -2',
  );

  @override
  void setFeatureState({
    required String sourceId,
    String? sourceLayerId,
    required String featureId,
    required String stateJson,
  }) {
    _checkNotDisposed();
    if (sourceId.isEmpty) throw _invalidArgumentStatus;
    _stateQueued++;
    _enqueue(() {
      _stateApplied++;
      final feature = FeatureKey(sourceId, sourceLayerId ?? '', featureId);
      if (!_submitFeatureState(feature, state: stateJson)) return;
      _featureStates.set(feature, stateJson);
    });
  }

  @override
  void removeFeatureState({
    required String sourceId,
    String? sourceLayerId,
    String? featureId,
    String? key,
  }) {
    _checkNotDisposed();
    if (sourceId.isEmpty || (key != null && featureId == null)) {
      throw _invalidArgumentStatus;
    }
    _stateQueued++;
    _enqueue(() {
      _stateApplied++;
      final feature = FeatureKey(
        sourceId,
        sourceLayerId ?? '',
        featureId ?? '',
      );
      if (!_submitFeatureState(
        feature,
        key: key,
        wholeSource: featureId == null,
      )) {
        return;
      }
      _featureStates.remove(sourceId, sourceLayerId, featureId, key);
    });
  }

  @override
  Future<void> setStyleProperty(
    StyleTarget target, {
    String? layerId,
    required String name,
    required String valueJson,
  }) => _styleCall(target, layerId, name, valueJson);

  @override
  Future<Object?> styleProperty(
    StyleTarget target, {
    String? layerId,
    String? name,
  }) => _styleCall(target, layerId, name, null);

  // ApplyStyleCommand() of the C++ core: a set when [valueJson] isn't null.
  Future<Object?> _styleCall(
    StyleTarget target,
    String? layerId,
    String? name,
    String? valueJson,
  ) {
    if (_disposed) return Future.error(const MapTextureDisposedException());
    final valid = switch (target) {
      StyleTarget.root => name != null,
      StyleTarget.layer => layerId != null && name != null,
      StyleTarget.globalState => valueJson == null || name != null,
    };
    if (!valid) return Future.error(_invalidArgumentStatus);
    final (id, result) = _styleCalls.add();
    final set = valueJson != null;
    _enqueue(() {
      final JSPromise<JSAny?> promise;
      try {
        final value = set ? parseJson(valueJson) : null;
        promise = switch (target) {
          StyleTarget.root =>
            set
                ? _map.setStyleRootProperty(name!, value)
                : _map.getStyleRootProperty(name!),
          StyleTarget.layer =>
            set
                ? _map.setStyleLayerProperty(layerId!, name!, value)
                : _map.getStyleLayerProperty(layerId!, name!),
          StyleTarget.globalState =>
            set
                ? _map.setGlobalStateProperty(name!, value)
                : _map.getGlobalState(),
        };
      } on Object catch (e) {
        _styleCalls.complete(id, _invalidArgument, '$e');
        return;
      }
      settle(
        promise,
        (value) {
          _styleCalls.complete(
            id,
            0,
            set || value == null || value.isUndefinedOrNull
                ? null
                : stringifyJson(value),
          );
          if (set) _signal();
        },
        (status, message) => _styleCalls.complete(
          id,
          status,
          message.isEmpty
              ? _statusMessage('the style call', status, '')
              : message,
        ),
      );
    });
    return result;
  }

  @override
  void setOverlaySource(
    int overlayId,
    String sourceId, {
    required String sourceJson,
    required bool geoJson,
    Uint8List? data,
  }) {
    _checkNotDisposed();
    final invalid = invalidOverlaySource(sourceId, geoJson, sourceJson, data);
    if (invalid != null) throw MapTextureException(invalid);
    final copy = data == null ? null : Uint8List.fromList(data);
    _overlayCommand(
      () => _overlays.setSource(
        overlayId,
        sourceId,
        geoJson ? SourceKind.geoJson : SourceKind.json,
        sourceJson,
        copy,
      ),
    );
  }

  @override
  void removeOverlaySource(int overlayId, String sourceId) {
    _checkNotDisposed();
    _overlayCommand(() => _overlays.removeSource(overlayId, sourceId));
  }

  @override
  void setOverlayLayers(
    int overlayId, {
    required String layersJson,
    required int placementKind,
    String? belowLayerId,
    required int orderChild,
    required int orderSeq,
  }) {
    _checkNotDisposed();
    final parsed = overlayLayersOf(layersJson, placementKind, belowLayerId);
    if (parsed == null) throw _invalidArgumentStatus;
    _overlayCommand(
      () => _overlays.setLayers(
        overlayId,
        parsed.layers,
        parsed.placement,
        OrderKey(orderChild, orderSeq),
      ),
    );
  }

  @override
  void setOverlayLayerProperties(
    int overlayId,
    String layerId, {
    required String layerJson,
    required String propertiesJson,
  }) {
    _checkNotDisposed();
    final properties = overlayLayerPropertiesOf(propertiesJson);
    if (properties == null) throw _invalidArgumentStatus;
    _overlayCommand(
      () => _overlays.setLayerProperties(
        overlayId,
        layerId,
        layerJson,
        properties,
      ),
    );
  }

  @override
  void setOverlayImage(
    int overlayId,
    String imageId, {
    required Uint8List pixels,
    required int width,
    required int height,
    required double pixelRatio,
    required bool sdf,
  }) {
    _checkNotDisposed();
    if (imageId.isEmpty ||
        !validOverlayImage(pixels, width, height, pixelRatio)) {
      throw _invalidArgumentStatus;
    }
    final image = OverlayImage(
      pixels: Uint8List.fromList(pixels),
      width: width,
      height: height,
      pixelRatio: pixelRatio,
      sdf: sdf,
    );
    _overlayCommand(() => _overlays.setImage(overlayId, imageId, image));
  }

  @override
  void removeOverlayImage(int overlayId, String imageId) {
    _checkNotDisposed();
    _overlayCommand(() => _overlays.removeImage(overlayId, imageId));
  }

  @override
  void removeOverlay(int overlayId) {
    _checkNotDisposed();
    _overlayCommand(() => _overlays.remove(overlayId));
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _settleTimer?.cancel();
    if (_frameCallbackId case final id?) {
      SchedulerBinding.instance.cancelFrameCallbackWithId(id);
      _frameCallbackId = null;
    }
    for (final query in _queries) {
      query.result.completeError(StateError('the map was disposed'));
    }
    _queries.clear();
    _styleCalls.failAll(StateError('the map was disposed'));
    _lifecycle?.dispose();
    try {
      _recognizer?.dispose();
    } on Object {
      // Released with the map.
    }
    _recognizer = null;
    try {
      _map.dispose();
    } on Object {
      // The map wasn't created.
    }
    _serviceDisposed();
    try {
      _runtime.dispose();
    } on Object {
      // The runtime wasn't created.
    }
    canvas.remove();
    _events.close();
    _frames.close();
    _readyFrames.close();
    _attribution.dispose();
  }
}

// A rejection of an overlay operation (OverlayRejection of the C++ core).
final class _Rejection {
  _Rejection(
    this.overlayId,
    this.itemId,
    this.version,
    this.styleLoads,
    this.message,
    this.blocks,
  );

  final int overlayId;
  final String itemId;
  final int version;
  final int styleLoads;
  final String message;
  // Whether the rejection keeps the overlay out of the style until it
  // changes; a rejected GeoJSON update doesn't.
  final bool blocks;
}

final class _Query {
  _Query(this.corners, this.layerIds, this.filterJson);

  final List<Offset> corners;
  final List<String>? layerIds;
  final String? filterJson;
  final result = Completer<List<Map<String, Object?>>>();
}
