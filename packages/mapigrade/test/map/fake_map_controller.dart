import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:latlong2/latlong.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';

/// A map controller without a native map, which records the camera commands
/// and gesture calls and lets a test send events.
class FakeMapController implements MapTextureController {
  final _events = StreamController<MapEvent>.broadcast(sync: true);
  final _readyFrames = StreamController<FrameCamera>.broadcast(sync: true);
  final styles = <String>[];
  final sizes = <Size>[];
  final queries = <List<Offset>>[];
  List<Map<String, Object?>> queryResult = const [];
  FrameCamera? _ready;
  FrameCamera? _selected;

  /// Finishes [frame], which the next selectNewest chooses.
  void finish(FrameCamera frame) {
    _ready = frame;
    _readyFrames.add(frame);
  }

  final commands = <(int, int, NativeCamera, double)>[];
  final fits = <(int, int, NativeFit, double)>[];
  final limits = <NativeLimits>[];
  final gestureOptions = <NativeGestureOptions>[];
  final inputs = <GestureInput>[];
  int cancels = 0;
  bool _disposed = false;

  /// The result of each [handleGesture], or the default result.
  GestureResult Function(GestureInput input, double timeMs) onGesture = (
    _,
    _,
  ) => const GestureResult(handled: true);
  GestureResult Function(double timeMs) onTick = (_) => const GestureResult();

  void send(MapEvent event) => _events.add(event);

  @override
  Stream<MapEvent> get events => _events.stream;

  /// The attribution texts that the map reports; a test sets its value.
  final attributionTexts = ValueNotifier<List<String>>(const []);

  @override
  ValueListenable<List<String>> get attribution => attributionTexts;

  @override
  bool get isDisposed => _disposed;

  @override
  List<int> get textureIds => const [1, 2, 3, 4];

  @override
  Stream<FrameCamera> get readyFrames => _readyFrames.stream;

  @override
  Stream<FrameCamera> get frames => const Stream.empty();

  @override
  FrameCamera? get selectedFrame => _selected;

  @override
  FrameCamera? selectNewest() {
    final ready = _ready;
    if (ready == null || identical(ready, _selected)) return null;
    return _selected = ready;
  }

  @override
  void loadStyleUrl(String url) => styles.add(url);

  @override
  void loadStyleJson(String json) => styles.add(json);

  @override
  void resize(Size logicalSize, double pixelRatio) => sizes.add(logicalSize);

  @override
  void setDisplayRefreshRate(double hz) {}

  /// The values of each setHidden call, in order.
  final hiddenCalls = <bool>[];

  @override
  void setHidden(bool hidden) => hiddenCalls.add(hidden);

  /// The overlay calls in order, as `<name> <overlay ID>[ <item ID>]`.
  final overlayLog = <String>[];

  /// The overlay calls in order.
  final overlayCalls = <OverlayCall>[];

  /// The failure that each overlay call throws, or null.
  Exception? overlayFailure;

  void _overlay(
    String name,
    int overlayId, {
    String? id,
    String? json,
    String? properties,
    bool? geoJson,
    Uint8List? data,
    OverlayCall? from,
  }) {
    if (overlayFailure case final failure?) throw failure;
    overlayLog.add(id == null ? '$name $overlayId' : '$name $overlayId $id');
    overlayCalls.add(
      from ??
          OverlayCall(
            name,
            overlayId,
            id: id,
            json: json,
            properties: properties,
            geoJson: geoJson,
            data: data,
          ),
    );
  }

  /// The calls with [name], in order.
  List<OverlayCall> overlayCallsOf(String name) => [
    for (final call in overlayCalls)
      if (call.name == name) call,
  ];

  @override
  void setOverlayLayers(
    int overlayId, {
    required String layersJson,
    required int placementKind,
    String? belowLayerId,
    required int orderChild,
    required int orderSeq,
  }) => _overlay(
    'set_layers',
    overlayId,
    from: OverlayCall(
      'set_layers',
      overlayId,
      json: layersJson,
      placementKind: placementKind,
      below: belowLayerId,
      child: orderChild,
      seq: orderSeq,
    ),
  );

  @override
  void setOverlaySource(
    int overlayId,
    String sourceId, {
    required String sourceJson,
    required bool geoJson,
    Uint8List? data,
  }) => _overlay(
    'set_source',
    overlayId,
    id: sourceId,
    json: sourceJson,
    geoJson: geoJson,
    data: data,
  );

  @override
  void removeOverlaySource(int overlayId, String sourceId) =>
      _overlay('remove_source', overlayId, id: sourceId);

  @override
  void setOverlayLayerProperties(
    int overlayId,
    String layerId, {
    required String layerJson,
    required String propertiesJson,
  }) => _overlay(
    'set_layer_properties',
    overlayId,
    id: layerId,
    json: layerJson,
    properties: propertiesJson,
  );

  @override
  void setOverlayImage(
    int overlayId,
    String imageId, {
    required Uint8List pixels,
    required int width,
    required int height,
    required double pixelRatio,
    required bool sdf,
  }) => _overlay(
    'set_image',
    overlayId,
    id: imageId,
    from: OverlayCall(
      'set_image',
      overlayId,
      id: imageId,
      data: pixels,
      width: width,
      height: height,
      pixelRatio: pixelRatio,
      sdf: sdf,
    ),
  );

  @override
  void removeOverlayImage(int overlayId, String imageId) =>
      _overlay('remove_image', overlayId, id: imageId);

  @override
  void removeOverlay(int overlayId) => _overlay('remove', overlayId);

  @override
  Future<List<Map<String, Object?>>> queryRenderedFeatures(
    List<Offset> worldCorners, {
    List<String>? layerIds,
    String? filterJson,
  }) async {
    queries.add(worldCorners);
    return queryResult;
  }

  /// The style calls, in order: the target, layer ID, name, and for a set
  /// the value's JSON.
  final styleCalls = <(StyleTarget, String?, String?, String?)>[];

  /// The result of each style call; null by default.
  Future<Object?> Function(StyleTarget target, String? layerId, String? name)
  onStyleCall = (_, _, _) async => null;

  @override
  Future<void> setStyleProperty(
    StyleTarget target, {
    String? layerId,
    required String name,
    required String valueJson,
  }) {
    styleCalls.add((target, layerId, name, valueJson));
    return onStyleCall(target, layerId, name);
  }

  @override
  Future<Object?> styleProperty(
    StyleTarget target, {
    String? layerId,
    String? name,
  }) {
    styleCalls.add((target, layerId, name, null));
    return onStyleCall(target, layerId, name);
  }

  @override
  void cameraCommand(
    int requestId,
    int mode,
    NativeCamera camera, {
    double durationMs = -1,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    commands.add((requestId, mode, camera, durationMs));
  }

  @override
  void fitBounds(
    int requestId,
    int mode,
    NativeFit fit, {
    double durationMs = -1,
  }) => fits.add((requestId, mode, fit, durationMs));

  @override
  void cancelTransitions() => cancels++;

  @override
  void setLimits(NativeLimits value) => limits.add(value);

  @override
  void createGestureRecognizer(NativeGestureOptions options) =>
      gestureOptions.add(options);

  @override
  void setGestureOptions(NativeGestureOptions options) =>
      gestureOptions.add(options);

  @override
  GestureResult handleGesture(GestureInput input, double timeMs) {
    inputs.add(input);
    return onGesture(input, timeMs);
  }

  @override
  GestureResult tickGesture(double timeMs) => onTick(timeMs);

  @override
  void dispose() {
    _disposed = true;
  }

  /// The marker lists that the map was given, by list.
  final markerLists = <int, List<LatLng>>{};
  int _markerVersion = 0;

  @override
  int setMarkers(int list, List<LatLng> coordinates) {
    if (coordinates.isEmpty) {
      markerLists.remove(list);
    } else {
      markerLists[list] = coordinates;
    }
    return markerVersions[list] = ++_markerVersion;
  }

  /// The version that [setMarkers] returned last for each list.
  final markerVersions = <int, int>{};

  /// What [markerPositions] returns; null by default, as for a frame that
  /// isn't kept.
  ({Float64List points, int version})? Function(int frameId, int list)?
  onMarkerPositions;

  /// What [frameProject] returns; null by default.
  ({double x, double y, double elevation})? Function(
    int frameId,
    LatLng coordinate,
  )?
  onFrameProject;

  /// What [frameUnproject] returns; null by default.
  LatLng? Function(int frameId, Offset position)? onFrameUnproject;

  @override
  ({Float64List points, int version})? markerPositions(
    int frameId,
    int list,
    int capacity,
  ) => onMarkerPositions?.call(frameId, list);

  @override
  ({double x, double y, double elevation})? frameProject(
    int frameId,
    LatLng coordinate,
  ) => onFrameProject?.call(frameId, coordinate);

  @override
  LatLng? frameUnproject(int frameId, Offset position) =>
      onFrameUnproject?.call(frameId, position);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One overlay call that a [FakeMapController] received.
class OverlayCall {
  OverlayCall(
    this.name,
    this.overlayId, {
    this.id,
    this.json,
    this.properties,
    this.geoJson,
    this.data,
    this.placementKind,
    this.below,
    this.child,
    this.seq,
    this.width,
    this.height,
    this.pixelRatio,
    this.sdf,
  });

  /// The call without `map_texture_overlay_`, such as `set_source`.
  final String name;
  final int overlayId;

  /// The source, layer or image ID.
  final String? id;

  /// The source JSON, the layers JSON or the layer JSON.
  final String? json;
  final String? properties;
  final bool? geoJson;

  /// The GeoJSON data or the pixels.
  final Uint8List? data;
  final int? placementKind;
  final String? below;
  final int? child;
  final int? seq;
  final int? width;
  final int? height;
  final double? pixelRatio;
  final bool? sdf;
}

/// A frame with [camera] fields, the [source] of its camera, the map update
/// [generation], and whether it draws a [globe].
FrameCamera fakeFrame({
  int id = 1,
  double latitude = 0,
  double longitude = 0,
  double zoom = 3,
  double bearing = 0,
  double pitch = 0,
  NativeCameraSource source = NativeCameraSource.command,
  int generation = 1,
  Float64List? matrix,
  Size logicalSize = const Size(400, 300),
  bool globe = false,
}) => FrameCamera(
  frameId: id,
  camera: MapCamera(
    latitude: latitude,
    longitude: longitude,
    zoom: zoom,
    bearing: bearing,
  ),
  physicalSize: logicalSize * 2,
  scaleFactor: 2,
  displayTime: null,
  slot: id % 4,
  view: FrameView(
    pitch: pitch,
    centerAltitude: 0,
    paddingTop: 0,
    paddingLeft: 0,
    paddingBottom: 0,
    paddingRight: 0,
    roll: 0,
    fieldOfView: 36.86989764584402,
    matrix: matrix ?? Float64List(16),
    clipDepthRange: 1,
    cameraSource: source,
    mapUpdateGeneration: generation,
    globe: globe,
  ),
);
