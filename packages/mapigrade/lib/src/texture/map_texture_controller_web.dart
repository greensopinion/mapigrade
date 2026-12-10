// The map controller on web (design D451 of the add-web-map change): the map
// renders on the page thread through the FFI's browser module into a canvas
// element of its own (D454). It does in Dart what the C++ core does on the
// other platforms: it records each rendered frame with its camera and
// sequence number, keeps the marker positions of the last frames, owns the
// camera with its commands and events, and passes input to the gesture
// recognizer. Polylines, style overlays, feature queries, feature state,
// style properties and attribution aren't on web yet.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, WidgetsBinding;
import 'package:latlong2/latlong.dart';
import 'package:web/web.dart' as web;

import 'map_texture_controller.dart';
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
    await controller._start(httpHeaders, initialCamera, limits);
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

// The `RuntimeEventFlag` bits of the events that a map reports.
const _eventStyleLoaded = 16;
const _eventLoadingFailed = 128;
const _eventIdle = 256;
const _eventRenderError = 512;
const _eventGlyphsError = 2097152;
const _eventCameraWillChange = 2;
const _eventCameraDidChange = 8;
const _mapEventMask =
    _eventStyleLoaded |
    _eventLoadingFailed |
    _eventIdle |
    _eventRenderError |
    _eventGlyphsError;

// `RuntimeEventType` values.
const _typeCameraWillChange = 1;
const _typeCameraDidChange = 3;
const _typeStyleLoaded = 4;
const _typeLoadingFailed = 7;
const _typeIdle = 8;
const _typeRenderError = 9;
const _typeGlyphsError = 21;

// `RenderResult` values.
const _resultRendered = 0;
const _resultFailed = 4;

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

// `GestureEvent` kinds of the binding, by their `mln_gesture_event_type`.
const _gestureEventTypes = {
  'tap': GestureEventType.tap,
  'doubleTap': GestureEventType.doubleTap,
  'twoFingerTap': GestureEventType.twoFingerTap,
  'notch': GestureEventType.notch,
  'longPress': GestureEventType.longPress,
};

/// A rendered frame, with the view that its projection needs and the
/// positions of the marker lists on its ground.
class _Frame {
  _Frame(this.camera, this.view);

  final FrameCamera camera;
  final MapViewJs view;
  MapProjectionJs? projection;
  final positions = <int, ({Float64List points, int version})>{};

  void release() {
    projection?.release();
    projection = null;
  }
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
  RenderSessionJs? _session;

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

  // The size that resize() set last, and the size of the session's target.
  Size? _logicalSize;
  double? _pixelRatio;
  Size? _targetSize;
  double? _targetRatio;
  bool _attaching = false;
  bool _attached = false;

  // Sleep (requirement "Maps sleep on web").
  bool _hidden = false;
  bool _pageHidden = false;
  bool get _asleep => _hidden || _pageHidden;

  // The frame loop: whether the map asked for a frame, whether a Flutter frame
  // callback is scheduled, and whether a service call is running.
  bool _redraw = false;
  bool _frameScheduled = false;
  bool _inFlutterFrame = false;
  bool _servicing = false;
  bool _serviceAgain = false;

  // The frame record (design D454).
  int _nextFrameId = 1;
  final _kept = List<_Frame?>.filled(_keptFrames, null);
  _Frame? _displayed;
  FrameCamera? _newest;
  FrameCamera? _selectedFrame;
  FrameCamera? _displayedFrame;
  FrameCamera? _readyFrame;
  MapViewJs? _lastView;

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
  int _serviceCount = 0;
  Duration _serviceTotal = Duration.zero;
  Duration _serviceMax = Duration.zero;
  int _needsRepaintFrames = 0;
  int _sleeps = 0;
  int _sessionAttachments = 0;

  Future<void> _start(
    List<HeaderRule> httpHeaders,
    NativeCamera? initialCamera,
    NativeLimits? limits,
  ) async {
    _runtime = _module.binding.runtimeHandle.create(JSObject());
    await _runtime
        .setEventHandler({'callback': _onEvents.toJS}.jsify()! as JSObject)
        .toDart;
    if (httpHeaders.isNotEmpty) {
      await _runtime
          .setHttpHeaderTransform(_headerTransform(httpHeaders))
          .toDart;
    }
    final mask =
        _mapEventMask |
        (_ownsCamera ? _eventCameraWillChange | _eventCameraDidChange : 0);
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
    _map = _runtime.createMap(options);
    await _map.ready.toDart;
    if (_ownsCamera) {
      if (limits != null) await _map.setBounds(_boundsOf(limits)).toDart;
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
    _lifecycle = AppLifecycleListener(onStateChange: _onLifecycle);
    _onLifecycle(
      WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed,
    );
  }

  static JSObject _headerTransform(List<HeaderRule> rules) =>
      {
            'rules': [
              for (final rule in rules)
                {
                  // `UrlMatchFlag.glob`; no kinds covers every kind.
                  'flags': 1,
                  'url': rule.url,
                  'headers': [
                    for (final MapEntry(:key, :value) in rule.headers.entries)
                      {'name': key, 'value': value},
                  ],
                },
            ],
          }.jsify()!
          as JSObject;

  static JSObject _boundsOf(NativeLimits limits) =>
      {
            'minZoom': limits.minZoom,
            'maxZoom': limits.maxZoom,
            'minPitch': limits.minPitch,
            'maxPitch': limits.maxPitch,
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
      if (has(32))
        'padding': {
          'top': camera.paddingTop,
          'left': camera.paddingLeft,
          'bottom': camera.paddingBottom,
          'right': camera.paddingRight,
        },
      if (has(128)) 'roll': camera.roll,
      if (has(256)) 'fieldOfView': camera.fieldOfView,
    };
  }

  // The FFI's options for [options], as GestureOptionsOf() of the C++ core
  // makes them (designs D240 and D285).
  static JSObject _gestureOptionsOf(NativeGestureOptions options) {
    final momentum = {
      'model': options.momentumModel,
      if (options.momentumModel == 0) 'halfLifeMs': options.halfLifeMs,
    };
    Map<String, Object> axis(bool enabled) => {
      'enabled': enabled,
      'glides': options.glides,
      'momentum': momentum,
    };
    Map<String, Object> tapZoom(double zoomLevels) => {
      'enabled': zoomLevels != 0,
      'zoomLevels': zoomLevels,
    };
    return {
          'axes': {
            'pan': axis(options.pan),
            'zoom': axis(options.zoom),
            'bearing': {...axis(options.rotate), 'snaps': options.snapToNorth},
            'pitch': axis(options.pitch),
          },
          'gestures': {
            'doubleTap': tapZoom(options.doubleTapZoom),
            'twoFingerTap': tapZoom(options.twoFingerTapZoom),
          },
        }.jsify()!
        as JSObject;
  }

  // ---------------------------------------------------------------------
  // Events.

  void _onEvents(JSArray<RuntimeEventJs> events) {
    if (_disposed) return;
    for (final event in events.toDart) {
      final message = event.message;
      switch (event.type) {
        case _typeStyleLoaded:
          _events.add(const StyleLoaded());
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
    if (_frameScheduled || _disposed) return;
    _frameScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback(_beginFrame);
  }

  // Flutter's frame callback, before the build in which the view chooses a
  // frame: demands a frame if the map has something new, and services the
  // session, which renders it.
  void _beginFrame(Duration _) {
    _frameScheduled = false;
    final session = _session;
    if (_disposed || session == null || !_attached) return;
    _inFlutterFrame = true;
    try {
      // A frame demanded before a camera's update has completed would render
      // the previous camera.
      if (_redraw && !_asleep && _camerasPending == 0) {
        _redraw = false;
        session.demandFrame(JSObject());
      }
      _service();
    } finally {
      _inFlutterFrame = false;
    }
    _checkSettled();
  }

  // The session's driver-work wake. Work between Flutter frames, such as an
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
    final session = _session;
    if (session == null) return;
    if (_servicing) {
      _serviceAgain = true;
      return;
    }
    _servicing = true;
    try {
      do {
        _serviceAgain = false;
        final start = DateTime.now();
        session.serviceDriverWork();
        final elapsed = DateTime.now().difference(start);
        _serviceCount++;
        _serviceTotal += elapsed;
        if (elapsed > _serviceMax) _serviceMax = elapsed;
        for (final result in session.drainFrameResults().toDart) {
          _handleFrameResult(session, result);
        }
      } while (_serviceAgain && !_disposed);
    } on Object catch (e) {
      _report('the render session failed: $e');
    } finally {
      _servicing = false;
    }
  }

  void _handleFrameResult(RenderSessionJs session, RenderFrameResultJs result) {
    if (result.disposition == _resultFailed) {
      _report('frame failed: ${session.getFailure()}');
      return;
    }
    if (result.disposition != _resultRendered) return;
    _renderedFrames++;
    if (result.needsRepaint) {
      _needsRepaintFrames++;
      _onRedraw();
    }
    final frame = _record(result);
    _newest = frame;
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
    final projection = result.frameProjection;
    final m = projection.matrix;
    final matrix = Float64List.fromList([
      for (final column in [m.x, m.y, m.z, m.w]) ...[
        column.x,
        column.y,
        column.z,
        column.w,
      ],
    ]);
    final padding = camera.padding;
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
        paddingTop: padding.top,
        paddingLeft: padding.left,
        paddingBottom: padding.bottom,
        paddingRight: padding.right,
        roll: camera.roll,
        fieldOfView: camera.fieldOfView,
        matrix: matrix,
        clipDepthRange: projection.clipDepthRange,
        cameraSource: NativeCameraSource.values[_cameraSource.clamp(0, 2)],
        mapUpdateGeneration: generation,
      ),
    );
    _lastView = view;
    final index = frameCamera.frameId % _keptFrames;
    final evicted = _kept[index];
    if (evicted != null && !identical(evicted, _displayed)) evicted.release();
    final frame = _Frame(frameCamera, view);
    _kept[index] = frame;
    if (_markers.isNotEmpty) _recordMarkers(frame);
    return frameCamera;
  }

  void _recordMarkers(_Frame frame) {
    final projection = _projectionOf(frame);
    if (projection == null) return;
    for (final MapEntry(key: list, :value) in _markers.entries) {
      final coordinates = value.coordinates;
      try {
        final points = projection
            .pixelsForLatLngs([for (final c in coordinates) _latLngJs(c)].toJS)
            .toDart;
        final out = Float64List(3 * coordinates.length);
        for (var i = 0; i < coordinates.length; ++i) {
          out[3 * i] = points[i].x;
          out[3 * i + 1] = points[i].y;
          out[3 * i + 2] = _elevation(projection, coordinates[i]);
        }
        frame.positions[list] = (points: out, version: value.version);
      } on Object {
        frame.positions.remove(list);
      }
    }
  }

  static JSObject _latLngJs(LatLng c) =>
      {'latitude': c.latitude, 'longitude': c.longitude}.jsify()! as JSObject;

  static double _elevation(MapProjectionJs projection, LatLng coordinate) {
    try {
      final result = projection.getTerrainElevation(_latLngJs(coordinate));
      return result.hasElevation ? result.elevationMeters : 0;
    } on Object {
      return 0;
    }
  }

  MapProjectionJs? _projectionOf(_Frame frame) {
    if (frame.projection == null) {
      try {
        frame.projection = _map.projectionCreate(frame.view);
      } on Object {
        return null;
      }
    }
    return frame.projection;
  }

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
  // The session.

  Future<void> _attach(Size size, double ratio) async {
    _attaching = true;
    try {
      final extent = _extentOf(size, ratio);
      await _map.resize(extent).toDart;
      if (_disposed) return;
      _setCanvasSize(size, ratio);
      final canvasObject = _module.binding.webObject.of(canvas);
      final RenderSessionJs session;
      try {
        session = _map.attach(
          {
                'kind': 'webCanvas',
                'value': {
                  'logicalSize': {'width': size.width, 'height': size.height},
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
        );
      } finally {
        canvasObject.close();
      }
      _session = session;
      _sessionAttachments++;
      _service();
      await session.ready.toDart;
      if (_disposed) return;
      _attached = true;
      _targetSize = size;
      _targetRatio = ratio;
      _redraw = true;
      _scheduleFrame();
    } on Object catch (e) {
      _report('the render session failed to attach: $e');
    } finally {
      _attaching = false;
    }
    _applySize();
  }

  // Applies the size that resize() set last to the session.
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
    _session!
        .resize(_extentOf(size, ratio))
        .toDart
        .then(
          (_) => _onRedraw(),
          onError: (Object e) => _report('resize failed: $e'),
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

  // After a dispose, a session of the caller's driver is serviced until it
  // accepts no more service.
  void _serviceDisposed() {
    final session = _session;
    if (session == null) return;
    try {
      session.serviceDriverWork();
      session.drainFrameResults();
    } on Object {
      _session = null;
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
        'mln_map_set_style_url',
        () => _map.discarding.setStyleUrl(url),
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
      'mln_map_set_style_json',
      () => _map.discarding.setStyleJson(resolveStyleAssets(parsed).jsify()),
    );
  }

  // A style that fails to load raises a loading-failed event, which carries
  // the message, so only a refused call is reported here, as the C++ core
  // reports it.
  void _submitStyle(String what, void Function() submit) {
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
    if (kept != null && !identical(kept, _displayed)) {
      final previous = _displayed;
      _displayed = kept;
      if (previous != null &&
          !identical(_kept[previous.camera.frameId % _keptFrames], previous)) {
        previous.release();
      }
    }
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
  MapTextureStats stats() => MapTextureStats(
    renderedFrames: _renderedFrames,
    presentedFrames: _presentedFrames,
    renderUpdateCount: _serviceCount,
    renderUpdateTotal: _serviceTotal,
    renderUpdateMax: _serviceMax,
    needsRepaintFrames: _needsRepaintFrames,
    maxSlotsInUse: 1,
    sleeps: _sleeps,
    sessionAttachments: _sessionAttachments,
  );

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
    final bounds =
        {
              'southwest': {'latitude': fit.south, 'longitude': fit.west},
              'northeast': {'latitude': fit.north, 'longitude': fit.east},
            }.jsify()!
            as JSObject;
    final update =
        {
              'mode': mode,
              'fit': {
                if (fit.fields & 1 != 0)
                  'padding': {
                    'top': fit.paddingTop,
                    'left': fit.paddingLeft,
                    'bottom': fit.paddingBottom,
                    'right': fit.paddingRight,
                  },
                if (fit.fields & 2 != 0) 'bearing': fit.bearing,
                if (fit.fields & 4 != 0) 'pitch': fit.pitch,
              },
            }.jsify()!
            as JSObject;
    update['animation'] = _animation(requestId, durationMs);
    _submitCameraCommand(
      requestId,
      'mln_map_fit_camera_to_lat_lng_bounds',
      () => _map.fitCameraToLatLngBounds(bounds, update).toDart,
    );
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
        .setBounds(_boundsOf(limits))
        .toDart
        .then((_) {}, onError: (Object e) => _report('mln_map_set_bounds: $e'));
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
      return _gestureResultOf(recognizer.tick(timeMs));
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
      if (type == GestureEventType.notch) {
        events.add(
          GestureEvent(
            type: type,
            axis: (value['axis']! as JSNumber).toDartInt,
            kind: (value['kind']! as JSNumber).toDartInt,
            value: (value['value']! as JSNumber).toDartDouble,
          ),
        );
      } else {
        final position = value['position']! as ScreenPointJs;
        events.add(
          GestureEvent(
            type: type,
            pointerId: (value['id']! as JSNumber).toDartInt,
            position: Offset(position.x, position.y),
          ),
        );
      }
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
    final projection = frame == null ? null : _projectionOf(frame);
    if (projection == null) return null;
    try {
      final point = projection.pixelForLatLng(_latLngJs(coordinate));
      return (
        x: point.x,
        y: point.y,
        elevation: _elevation(projection, coordinate),
      );
    } on Object {
      return null;
    }
  }

  @override
  LatLng? frameUnproject(int frameId, Offset position) {
    if (_disposed) return null;
    final frame = _find(frameId);
    final projection = frame == null ? null : _projectionOf(frame);
    if (projection == null) return null;
    try {
      final coordinate = projection.latLngForPixel(
        {'x': position.dx, 'y': position.dy}.jsify()! as JSObject,
      );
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
    final projection = _map.projectionCreate(view);
    try {
      final point = projection.pixelForLatLng(
        _latLngJs(LatLng(latitude, longitude)),
      );
      return Offset(point.x, point.y);
    } finally {
      projection.release();
    }
  }

  // ---------------------------------------------------------------------
  // Not on web until the add-web-map-features change.

  Never _unsupported(String what) =>
      throw UnsupportedError('$what is not supported on web yet');

  @override
  Future<List<Map<String, Object?>>> queryRenderedFeatures(
    List<Offset> worldCorners, {
    List<String>? layerIds,
    String? filterJson,
  }) => _unsupported('queryRenderedFeatures');

  @override
  void setFeatureState({
    required String sourceId,
    String? sourceLayerId,
    required String featureId,
    required String stateJson,
  }) => _unsupported('setFeatureState');

  @override
  void removeFeatureState({
    required String sourceId,
    String? sourceLayerId,
    String? featureId,
    String? key,
  }) => _unsupported('removeFeatureState');

  @override
  Future<void> setStyleProperty(
    StyleTarget target, {
    String? layerId,
    required String name,
    required String valueJson,
  }) => _unsupported('setStyleProperty');

  @override
  Future<Object?> styleProperty(
    StyleTarget target, {
    String? layerId,
    String? name,
  }) => _unsupported('styleProperty');

  @override
  void setOverlaySource(
    int overlayId,
    String sourceId, {
    required String sourceJson,
    required bool geoJson,
    Uint8List? data,
  }) => _unsupported('setOverlaySource');

  @override
  void removeOverlaySource(int overlayId, String sourceId) =>
      _unsupported('removeOverlaySource');

  @override
  void setOverlayLayers(
    int overlayId, {
    required String layersJson,
    required int placementKind,
    String? belowLayerId,
    required int orderChild,
    required int orderSeq,
  }) => _unsupported('setOverlayLayers');

  @override
  void setOverlayLayerProperties(
    int overlayId,
    String layerId, {
    required String layerJson,
    required String propertiesJson,
  }) => _unsupported('setOverlayLayerProperties');

  @override
  void setOverlayImage(
    int overlayId,
    String imageId, {
    required Uint8List pixels,
    required int width,
    required int height,
    required double pixelRatio,
    required bool sdf,
  }) => _unsupported('setOverlayImage');

  @override
  void removeOverlayImage(int overlayId, String imageId) =>
      _unsupported('removeOverlayImage');

  @override
  void removeOverlay(int overlayId) => _unsupported('removeOverlay');

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _settleTimer?.cancel();
    _lifecycle?.dispose();
    try {
      _recognizer?.release();
    } on Object {
      // Released with the map.
    }
    _recognizer = null;
    for (final frame in {..._kept.nonNulls, ?_displayed}) {
      frame.release();
    }
    _session?.dispose();
    _serviceDisposed();
    try {
      _map.dispose();
    } on Object {
      // The map wasn't created.
    }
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
