import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../camera_projection.dart';
import '../default_user_agent.dart';
import '../experimental_map_options.dart';
import '../http_header_rule.dart';
import '../mapigrade_controller.dart';
import '../mapigrade_exception.dart';
import '../mapigrade_metrics.dart';
import '../overlay_host.dart';
import '../style_source.dart';
import '../texture/map_texture_controller.dart';
import '../texture/map_texture_view.dart';
import 'camera.dart';
import 'gestures/map_gesture_adapter.dart';
import 'gestures/mapigrade_gestures.dart';
import 'mapigrade_camera_controller.dart';
import 'mapigrade_frame.dart';

/// Creates the map of a [MapigradeMap]: [MapTextureController.create] with a
/// map that owns its camera.
typedef MapigradeMapCreate = Future<MapTextureController> Function({
  required double pixelRatio,
  required List<HttpHeaderRule> httpHeaders,
  required String? defaultUserAgent,
  required NativeCamera initialCamera,
  required NativeLimits limits,
  required int? terrainDrapeMemoryLimitBytes,
});

/// For tests: when not null, a [MapigradeMap] creates its map with this.
@visibleForTesting
MapigradeMapCreate? debugCreateMapigradeMap;

Future<MapTextureController> _create({
  required double pixelRatio,
  required List<HttpHeaderRule> httpHeaders,
  required String? defaultUserAgent,
  required NativeCamera initialCamera,
  required NativeLimits limits,
  required int? terrainDrapeMemoryLimitBytes,
}) => MapTextureController.create(
  pixelRatio: pixelRatio,
  httpHeaders: [
    for (final rule in httpHeaders) (url: rule.url, headers: rule.headers),
  ],
  defaultUserAgent: defaultUserAgent,
  initialCamera: initialCamera,
  limits: limits,
  terrainDrapeMemoryLimitBytes: terrainDrapeMemoryLimitBytes,
);

/// The native limits of [limits].
NativeLimits nativeLimits(CameraLimits limits) => NativeLimits(
  minZoom: limits.minZoom,
  maxZoom: limits.maxZoom,
  minPitch: limits.minPitch,
  maxPitch: limits.maxPitch,
  hasBounds: limits.bounds != null,
  south: limits.bounds?.southWest.latitude ?? 0,
  west: limits.bounds?.southWest.longitude ?? 0,
  north: limits.bounds?.northEast.latitude ?? 0,
  east: limits.bounds?.northEast.longitude ?? 0,
);

/// Displays a MapLibre map in its full size. MapLibre owns the camera: the
/// map starts at [initialCamera], within [limits], and gestures and the
/// commands of [cameraController] move it.
///
/// [children] are drawn above the map. They read, with [MapigradeFrame.of],
/// the frame that the map displays, and a `MapigradeMarkers` among them
/// places widgets at coordinates. A `MapigradePolylineLayer` among them gives
/// the map polylines to draw.
final class MapigradeMap extends StatefulWidget {
  /// A map that displays [style].
  const MapigradeMap({
    super.key,
    required this.style,
    required this.initialCamera,
    this.limits,
    this.gestures = const MapigradeGestures(),
    this.controller,
    this.cameraController,
    this.httpHeaders = const [],
    this.defaultUserAgent,
    this.metrics,
    this.onStyleLoaded,
    this.onError,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTap,
    this.hapticFeedback = true,
    this.experimental = const ExperimentalMapOptions(),
    this.children = const [],
  });

  /// Rebuilding the widget with a different style loads that style into the
  /// same map and keeps the camera.
  final StyleSource style;

  /// The camera that the map starts at. Fields that it leaves null get
  /// MapLibre's defaults. Read when the map is created.
  ///
  /// The widget throws an [ArgumentError] when it is inserted into the tree
  /// or rebuilt with a camera whose `focus` has a fraction outside 0 to 1.
  final MapigradeCamera initialCamera;

  /// The limits of the camera, or the defaults of [CameraLimits]. Rebuilding
  /// the map with other limits moves a camera outside them to the nearest
  /// camera within them.
  final CameraLimits? limits;

  /// Which gestures move the camera.
  final MapigradeGestures gestures;

  /// Queries the map's features and sets their feature state while the map
  /// is in the tree.
  final MapigradeController? controller;

  /// Moves the camera, and reports it, while the map is in the tree.
  final MapigradeCameraController? cameraController;

  /// Headers for the map's requests; read when the map is created.
  final List<HttpHeaderRule> httpHeaders;

  /// The `User-Agent` header of each HTTP request of the map for which no
  /// rule of [httpHeaders] sets one. The map sends the value as given, for
  /// example `ExampleApp/1.2 (+https://example.com)`. Without a value, the map
  /// sends MapLibre's default, which starts with `mln-rs/`.
  ///
  /// Read when the map is created. To change it, give the widget a new [key].
  ///
  /// The widget throws an [ArgumentError] when it is inserted into the tree
  /// or rebuilt with a value that is empty, contains only spaces and
  /// horizontal tabs, or contains a character other than printable ASCII and
  /// horizontal tab.
  final String? defaultUserAgent;

  /// Reports the frame counts of the map.
  final MapigradeMetrics? metrics;

  /// Called each time the map has loaded a style.
  final VoidCallback? onStyleLoaded;

  /// Called with each failure of the map: a [MapigradeLoadException], a
  /// [MapigradeRenderException], a [MapigradeOverlayException] for an overlay
  /// in [children] that the map can't add to the style as given, or a
  /// [MapigradeCreateException] when the map can't be created, as where
  /// `Mapigrade.isSupported` is false. When null, failures are reported
  /// through [FlutterError.reportError].
  final void Function(MapigradeException exception)? onError;

  /// Called for a tap that the map's gesture recognizer recognized. While
  /// [MapigradeGestures.doubleTapZoom] is on, it is called once no second
  /// tap can make a double tap with the tap, at most `kDoubleTapTimeout`
  /// after it, and a double tap doesn't call it.
  final void Function(MapigradeTap tap)? onTap;

  /// Called for a press held still for 500 ms.
  final void Function(MapigradeTap tap)? onLongPress;

  /// Called for a click of the right mouse button without a drag.
  final void Function(MapigradeTap tap)? onSecondaryTap;

  /// Whether gestures that move the bearing to or across north play the
  /// platform's selection feedback on iOS and Android.
  final bool hapticFeedback;

  /// Options that can change or be removed in any release; import
  /// `package:mapigrade/experimental.dart` to set them.
  ///
  /// Read when the map is created. To change them, give the widget a new
  /// [key]. The widget throws an [ArgumentError] when it is inserted into the
  /// tree or rebuilt with a negative
  /// [ExperimentalMapOptions.terrainDrapeMemoryLimitBytes].
  final ExperimentalMapOptions experimental;

  /// Drawn above the map.
  final List<Widget> children;

  @override
  State<MapigradeMap> createState() => MapigradeMapState();
}

class _ControllerSink implements GestureSink {
  _ControllerSink(this.map);

  final MapTextureController map;

  @override
  GestureResult handle(GestureInput input, double timeMs) =>
      map.isDisposed ? const GestureResult() : map.handleGesture(input, timeMs);

  @override
  GestureResult tick(double timeMs) =>
      map.isDisposed ? const GestureResult() : map.tickGesture(timeMs);

  @override
  Stream<CameraNotch> get notches =>
      map.events.where((event) => event is CameraNotch).cast<CameraNotch>();
}

/// The state of a [MapigradeMap].
class MapigradeMapState extends State<MapigradeMap> {
  // The error of a controller that another widget still had at the end of the
  // frame in which this widget claimed it (design D350 of api-conventions).
  StateError? _claimError;

  void _onClaimConflict(StateError error) {
    if (mounted) setState(() => _claimError = error);
  }

  MapTextureController? _map;
  bool _creating = false;
  bool _createFailed = false;
  final Set<String> _loadFailures = {};
  late final OverlayHost _host = OverlayHost(report: _report);
  StreamSubscription<FrameCamera>? _readyFrames;
  StreamSubscription<MapEvent>? _events;
  final _frameNotifier = ValueNotifier<MapigradeFrame?>(null);
  MapigradeFrame? _frame;
  int? _frameId;
  Size _size = Size.zero;
  GestureSink? _sink;
  final _boxZoom = ValueNotifier<Rect?>(null);

  /// The map, once it is created.
  MapTextureController? get map => _map;

  /// The frame displayed in the last build, or null.
  MapigradeFrame? get displayedFrame => _frame;

  CameraLimits get _limits => widget.limits ?? CameraLimits();

  @override
  void initState() {
    super.initState();
    // Before the map is created, so that an invalid value creates none.
    checkDefaultUserAgent(widget.defaultUserAgent);
    checkExperimentalMapOptions(widget.experimental);
    checkCameraFocus(widget.initialCamera);
    if (widget.controller case final controller?) {
      bindControllerWithWorld(
        controller,
        this,
        _worldOf,
        overlays: _host,
        onConflict: _onClaimConflict,
      );
    }
    if (widget.cameraController case final controller?) {
      bindCameraController(
        controller,
        this,
        widget.initialCamera,
        onConflict: _onClaimConflict,
      );
    }
  }

  // The normalized Web Mercator point at [position] on the displayed frame,
  // which queries convert positions with. Before the first frame, the initial
  // camera without its pitch.
  Offset? _worldOf(Offset position) {
    if (_frame case final frame?) return frame.worldOf(position);
    final camera = widget.initialCamera;
    final center = camera.center;
    if (center == null) return null;
    return worldPosition(
      ViewCamera(
        MapCamera(
          latitude: center.latitude,
          longitude: center.longitude,
          zoom: camera.zoom ?? 0,
          bearing: camera.bearing ?? 0,
        ),
        _size,
      ),
      position,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_map != null || _creating || _createFailed) return;
    // On Android the first frames can come before the window's metrics, with
    // an empty size and a device pixel ratio of 1. The map's pixel ratio is
    // fixed at creation, so the map is created when the metrics arrive.
    if (MediaQuery.sizeOf(context).isEmpty) return;
    _creating = true;
    _createMap(MediaQuery.devicePixelRatioOf(context));
  }

  Future<void> _createMap(double pixelRatio) async {
    final create = debugCreateMapigradeMap ?? _create;
    final MapTextureController map;
    try {
      map = await create(
        pixelRatio: pixelRatio,
        httpHeaders: widget.httpHeaders,
        defaultUserAgent: widget.defaultUserAgent,
        initialCamera: nativeCamera(widget.initialCamera),
        limits: nativeLimits(_limits),
        terrainDrapeMemoryLimitBytes:
            widget.experimental.terrainDrapeMemoryLimitBytes,
      );
    } on MapTextureException catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _createFailed = true;
      });
      _report(MapigradeCreateException(e.message));
      return;
    }
    if (!mounted) {
      map.dispose();
      return;
    }
    setState(() {
      _creating = false;
      _map = map;
    });
    if (widget.controller case final controller?) {
      setControllerMap(controller, this, map);
    }
    if (widget.cameraController case final controller?) {
      setCameraControllerMap(controller, this, map);
    }
    if (widget.metrics case final metrics?) bindMetrics(metrics, map);
    _events = map.events.listen(_onEvent);
    _readyFrames = map.readyFrames.listen((_) => setState(() {}));
    _loadStyle();
    _host.attach(map);
    try {
      map.createGestureRecognizer(
        nativeGestureOptions(widget.gestures, defaultTargetPlatform),
      );
      _sink = _ControllerSink(map);
    } on MapTextureException catch (e) {
      _report(MapigradeCreateException('gesture recognizer: ${e.message}'));
    }
  }

  @override
  void didUpdateWidget(MapigradeMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final map = _map;
    if (map != null && widget.style != oldWidget.style) _loadStyle();
    if (_sink != null && widget.gestures != oldWidget.gestures) {
      map!.setGestureOptions(
        nativeGestureOptions(widget.gestures, defaultTargetPlatform),
      );
    }
    if (map != null && widget.limits != oldWidget.limits) {
      map.setLimits(nativeLimits(_limits));
    }
    if (!identical(widget.controller, oldWidget.controller) ||
        !identical(widget.cameraController, oldWidget.cameraController)) {
      _claimError = null;
    }
    if (!identical(widget.controller, oldWidget.controller)) {
      if (oldWidget.controller case final old?) releaseController(old, this);
      if (widget.controller case final controller?) {
        bindControllerWithWorld(
          controller,
          this,
          _worldOf,
          overlays: _host,
          onConflict: _onClaimConflict,
        );
        if (map != null) setControllerMap(controller, this, map);
      }
    }
    if (!identical(widget.cameraController, oldWidget.cameraController)) {
      if (oldWidget.cameraController case final old?) {
        releaseCameraController(old, this);
      }
      if (widget.cameraController case final controller?) {
        bindCameraController(
          controller,
          this,
          widget.initialCamera,
          onConflict: _onClaimConflict,
        );
        if (map != null) setCameraControllerMap(controller, this, map);
      }
    }
    if (map != null && !identical(widget.metrics, oldWidget.metrics)) {
      if (oldWidget.metrics case final old?) releaseMetrics(old, map);
      if (widget.metrics case final metrics?) bindMetrics(metrics, map);
    }
  }

  void _loadStyle() {
    _loadFailures.clear();
    loadStyleSource(_map!, widget.style);
  }

  void _onEvent(MapEvent event) {
    switch (event) {
      case StyleLoaded():
        widget.onStyleLoaded?.call();
      // MapLibre retries a request that failed to connect, and reports each
      // failed attempt with the same message.
      case LoadingFailed(:final message):
        if (_loadFailures.add(message)) {
          _report(MapigradeLoadException(message));
        }
      case RenderError(:final message):
        _report(MapigradeRenderException(message));
      case OverlayFailed():
        if (_host.exceptionOf(event) case final exception?) _report(exception);
      case MapIdle() ||
          CameraTransitionEnded() ||
          CameraSettled() ||
          CameraNotch():
        break;
    }
  }

  void _report(MapigradeException exception) {
    if (widget.onError case final onError?) {
      onError(exception);
      return;
    }
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: exception,
        library: 'mapigrade',
        context: ErrorDescription('while displaying the MapigradeMap map'),
      ),
    );
  }

  @override
  void deactivate() {
    if (widget.controller case final controller?) {
      deactivateController(controller, this);
    }
    if (widget.cameraController case final controller?) {
      deactivateCameraController(controller, this);
    }
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (widget.controller case final controller?) {
      bindControllerWithWorld(
        controller,
        this,
        _worldOf,
        overlays: _host,
        onConflict: _onClaimConflict,
      );
      if (_map case final map?) setControllerMap(controller, this, map);
    }
    if (widget.cameraController case final controller?) {
      bindCameraController(
        controller,
        this,
        widget.initialCamera,
        onConflict: _onClaimConflict,
      );
      if (_map case final map?) setCameraControllerMap(controller, this, map);
    }
  }

  @override
  void dispose() {
    if (widget.controller case final controller?) {
      releaseController(controller, this);
    }
    if (widget.cameraController case final controller?) {
      releaseCameraController(controller, this);
    }
    _host.detach();
    _events?.cancel();
    _readyFrames?.cancel();
    if (_map case final map?) {
      if (widget.metrics case final metrics?) releaseMetrics(metrics, map);
      map.dispose();
    }
    _frameNotifier.dispose();
    _boxZoom.dispose();
    super.dispose();
  }

  // Chooses the newest finished frame for this build, and tells the camera
  // controller and the frame's listeners about a new one.
  FrameCamera? _chooseFrame(MapTextureController map) {
    if (!map.isDisposed) map.selectNewest();
    final chosen = map.selectedFrame;
    if (chosen != null && chosen.frameId != _frameId) {
      _frameId = chosen.frameId;
      _frame = MapigradeFrameInternals.fromFrame(chosen, map) ?? _frame;
      _frameNotifier.value = _frame;
      if (widget.cameraController case final controller?) {
        cameraControllerFrameDisplayed(controller, this, chosen);
      }
    }
    return chosen;
  }

  @override
  Widget build(BuildContext context) {
    if (_claimError case final error?) throw error;
    // Here and not in didUpdateWidget: Flutter shows an error widget for a
    // throw from build, and leaves the element inconsistent for a throw from
    // didUpdateWidget.
    checkDefaultUserAgent(widget.defaultUserAgent);
    checkExperimentalMapOptions(widget.experimental);
    checkCameraFocus(widget.initialCamera);
    final map = _map;
    final chosen = map == null ? null : _chooseFrame(map);
    final children = Positioned.fill(
      child: MapigradeFrameScope(
        frame: _frame,
        listenable: _frameNotifier,
        child: OverlayHostScope(
          host: _host,
          child: Stack(
            children: [
              for (var i = 0; i < widget.children.length; i++)
                OverlayChildIndex(
                  key: switch (widget.children[i].key) {
                    final LocalKey key => ValueKey(key),
                    _ => null,
                  },
                  index: i,
                  child: widget.children[i],
                ),
            ],
          ),
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return MapGestureAdapter(
          sink: _sink,
          gestures: widget.gestures,
          frame: () => _frame,
          boxZoom: _boxZoom,
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          onSecondaryTap: widget.onSecondaryTap,
          hapticFeedback: widget.hapticFeedback,
          onActiveChanged: (active) {
            if (widget.cameraController case final controller?) {
              cameraControllerInputActive(controller, this, active);
            }
          },
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Always present, so that the children's elements keep their
              // place in the Stack when the map is created.
              Positioned.fill(
                child: map == null
                    ? const SizedBox()
                    : ClipRect(
                        child: MapTextureView(
                          controller: map,
                          slot: chosen?.slot ?? 0,
                        ),
                      ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: ValueListenableBuilder<Rect?>(
                    valueListenable: _boxZoom,
                    builder: (context, box, _) =>
                        CustomPaint(painter: _BoxZoomPainter(box)),
                  ),
                ),
              ),
              children,
            ],
          ),
        );
      },
    );
  }
}

// The rectangle of a box zoom (design D245).
class _BoxZoomPainter extends CustomPainter {
  _BoxZoomPainter(this.box);

  final Rect? box;

  @override
  void paint(Canvas canvas, Size size) {
    final box = this.box;
    if (box == null) return;
    canvas.drawRect(box, Paint()..color = const Color(0x33000000));
    canvas.drawRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xCC000000),
    );
  }

  @override
  bool shouldRepaint(_BoxZoomPainter oldDelegate) => box != oldDelegate.box;
}
