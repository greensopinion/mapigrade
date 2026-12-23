// MapTextureController.create and MapTextureController.setMaximumCacheSize
// check that the native library is available before they call these
// functions.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi' hide Size;
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show ValueListenable, ValueNotifier;
import 'package:latlong2/latlong.dart';

import 'bindings.dart';
import 'engine_token.dart';
import 'map_texture_controller.dart';
import 'pending_queries.dart';
import 'pending_style_calls.dart';

// kMaxBufferCount in src/core/buffer_state.h.
const _maxSlots = 6;

var _openEventPorts = 0;

/// The number of event ports of maps that are open: a disposed map's port
/// stays open until its end message arrives (design D579 of the
/// post-events-without-isolate-entry change).
int openEventPortsForTesting() => _openEventPorts;

void _closeEventPort(RawReceivePort port) {
  port.close();
  _openEventPorts--;
}

/// Creates the native map of [MapTextureController.create].
Future<MapTextureController> createMapTextureController({
  required double pixelRatio,
  required bool copyFree,
  required List<HeaderRule> httpHeaders,
  String? defaultUserAgent,
  NativeCamera? initialCamera,
  NativeLimits? limits,
  int? terrainDrapeMemoryLimitBytes,
}) async {
  final engine = await engineToken();
  late final _FfiMapTextureController controller;
  // The map posts its events to this port without entering an isolate
  // (design D578 of the post-events-without-isolate-entry change).
  final port = RawReceivePort(
    (Object? message) => controller._onMessage(message),
    'mapigrade map events',
  );
  _openEventPorts++;
  final (handle, error) = using((arena) {
    // Each rule's URL, then its names and values.
    final strings = [
      for (final rule in httpHeaders) ...[
        rule.url,
        for (final MapEntry(:key, :value) in rule.headers.entries) ...[
          key,
          value,
        ],
      ],
    ];
    final headerStrings = arena<Pointer<Utf8>>(strings.length);
    for (var i = 0; i < strings.length; ++i) {
      headerStrings[i] = strings[i].toNativeUtf8(allocator: arena);
    }
    final headerCounts = arena<Int32>(httpHeaders.length);
    for (var i = 0; i < httpHeaders.length; ++i) {
      headerCounts[i] = httpHeaders[i].headers.length;
    }
    final outError = arena<Pointer<Utf8>>();
    Pointer<MapTextureCameraStruct> camera = nullptr;
    Pointer<MapTextureLimitsStruct> nativeLimits = nullptr;
    if (initialCamera != null) {
      camera = arena<MapTextureCameraStruct>();
      _writeCamera(camera.ref, initialCamera);
    }
    if (limits != null) {
      nativeLimits = arena<MapTextureLimitsStruct>();
      _writeLimits(nativeLimits.ref, limits);
    }
    final handle = mapTextureCreate(
      engine,
      pixelRatio,
      copyFree ? 1 : 0,
      port.sendPort.nativePort,
      NativeApi.postCObject,
      headerStrings,
      headerCounts,
      httpHeaders.length,
      defaultUserAgent == null
          ? nullptr
          : defaultUserAgent.toNativeUtf8(allocator: arena),
      camera,
      nativeLimits,
      terrainDrapeMemoryLimitBytes ?? -1,
      outError,
    );
    String? error;
    if (outError.value != nullptr) {
      error = outError.value.toDartString();
      mapTextureStringFree(outError.value);
    }
    return (handle, error);
  });
  if (handle <= 0) {
    _closeEventPort(port);
    throw MapTextureException(
      error ?? 'map_texture_create failed with $handle',
    );
  }
  controller = _FfiMapTextureController(handle, copyFree, port);
  return controller;
}

void _writeCamera(MapTextureCameraStruct out, NativeCamera camera) {
  out
    ..fields = camera.fields
    ..latitude = camera.latitude
    ..longitude = camera.longitude
    ..centerAltitude = camera.centerAltitude
    ..focusX = camera.focusX
    ..focusY = camera.focusY
    ..zoom = camera.zoom
    ..bearing = camera.bearing
    ..pitch = camera.pitch
    ..roll = camera.roll
    ..fieldOfView = camera.fieldOfView;
}

void _writeLimits(MapTextureLimitsStruct out, NativeLimits limits) {
  out
    ..minZoom = limits.minZoom
    ..maxZoom = limits.maxZoom
    ..minPitch = limits.minPitch
    ..maxPitch = limits.maxPitch
    ..hasBounds = limits.hasBounds ? 1 : 0
    ..south = limits.south
    ..west = limits.west
    ..north = limits.north
    ..east = limits.east;
}

void _writeGestureOptions(
  MapTextureGestureOptionsStruct out,
  NativeGestureOptions options,
) {
  out
    ..pan = options.pan ? 1 : 0
    ..zoom = options.zoom ? 1 : 0
    ..rotate = options.rotate ? 1 : 0
    ..pitch = options.pitch ? 1 : 0
    ..glides = options.glides ? 1 : 0
    ..snapToNorth = options.snapToNorth ? 1 : 0
    ..doubleTapZoom = options.doubleTapZoom
    ..twoFingerTapZoom = options.twoFingerTapZoom
    ..halfLifeMs = options.halfLifeMs;
}

FrameView _viewOf(MapTextureFrameViewStruct v) {
  final matrix = Float64List(16);
  for (var i = 0; i < 16; ++i) {
    matrix[i] = v.matrix[i];
  }
  return FrameView(
    pitch: v.pitch,
    centerAltitude: v.centerAltitude,
    focusX: v.focusX,
    focusY: v.focusY,
    roll: v.roll,
    fieldOfView: v.fieldOfView,
    matrix: matrix,
    clipDepthRange: v.clipDepthRange,
    cameraSource: NativeCameraSource
        .values[v.cameraSource.clamp(0, NativeCameraSource.values.length - 1)],
    mapUpdateGeneration: v.mapUpdateGeneration,
    globe: v.globe != 0,
  );
}

GestureResult _gestureResultOf(MapTextureGestureResultStruct r) =>
    GestureResult(
      handled: r.handled != 0,
      nextTick: GestureNextTick.values[r.nextTick.clamp(0, 2)],
      nextTickMs: r.nextTickMs,
      boxZoom: r.boxZoomActive != 0
          ? Rect.fromPoints(
              Offset(r.boxMinX, r.boxMinY),
              Offset(r.boxMaxX, r.boxMaxY),
            )
          : null,
      events: [
        for (var i = 0; i < r.eventCount && i < 4; ++i)
          GestureEvent(
            type: r.events[i].type,
            pointerId: r.events[i].pointerId,
            position: Offset(r.events[i].x, r.events[i].y),
          ),
      ],
    );

/// The native call of [MapTextureController.setMaximumCacheSize].
void setMaximumCacheSize(int bytes) {
  final status = mapTextureSetMaximumCacheSize(bytes);
  if (status != mapTextureOk) {
    throw MapTextureException(
      'map_texture_set_maximum_cache_size failed with $status',
    );
  }
}

MapTextureStats _statsOf(MapTextureStatsStruct s) => MapTextureStats(
  renderedFrames: s.renderedFrames,
  skippedRenders: s.skippedRenders,
  waitsForDisplay: s.waitsForDisplay,
  renderUpdateCount: s.renderUpdateCount,
  renderUpdateTotal: Duration(microseconds: s.renderUpdateTotalNs ~/ 1000),
  renderUpdateMax: Duration(microseconds: s.renderUpdateMaxNs ~/ 1000),
  copyCount: s.copyCount,
  copyTotal: Duration(microseconds: s.copyTotalNs ~/ 1000),
  copyMax: Duration(microseconds: s.copyMaxNs ~/ 1000),
  presentedFrames: s.presentedFrames,
  renderUpdateAvailableEvents: s.renderUpdateAvailableEvents,
  needsRepaintFrames: s.needsRepaintFrames,
  pausedRenders: s.pausedRenders,
  memoryReductions: s.memoryReductions,
  frameCycleCount: s.frameCycleCount,
  frameCycleTotal: Duration(microseconds: s.frameCycleTotalNs ~/ 1000),
  pickupWaitCount: s.pickupWaitCount,
  pickupWaitTotal: Duration(microseconds: s.pickupWaitTotalNs ~/ 1000),
  presentToRenderCount: s.presentToRenderCount,
  presentToRenderTotal: Duration(
    microseconds: s.presentToRenderTotalNs ~/ 1000,
  ),
  renderAheadFrames: s.renderAheadFrames,
  intervalWaits: s.intervalWaits,
  maxSlotsInUse: s.maxSlotsInUse,
  cameraLatencyCount: s.cameraLatencyCount,
  cameraLatencyTotal: Duration(microseconds: s.cameraLatencyTotalNs ~/ 1000),
  cameraLatencyMax: Duration(microseconds: s.cameraLatencyMaxNs ~/ 1000),
  sleeps: s.sleeps,
  sessionAttachments: s.sessionAttachments,
  wakePartialFramesHeld: s.wakePartialFramesHeld,
  wakeTimeouts: s.wakeTimeouts,
);

class _FfiMapTextureController implements MapTextureController {
  _FfiMapTextureController(this._handle, this.copyFree, this._port) {
    _readTextureIds();
  }

  final int _handle;
  final RawReceivePort _port;
  final Pointer<MapTextureFrameStruct> _chosen =
      calloc<MapTextureFrameStruct>();
  // Reused by every gesture call, which runs synchronously on this isolate.
  final Pointer<MapTextureGestureInputStruct> _gestureInput =
      calloc<MapTextureGestureInputStruct>();
  final Pointer<MapTextureGestureResultStruct> _gestureResult =
      calloc<MapTextureGestureResultStruct>();

  // The texture ids as the platform registered them last, and the buffer
  // they are read into (design D293 of the sleep-maps-when-hidden change).
  List<int> _textureIds = const [];
  final Pointer<Int64> _textureIdBuffer = calloc<Int64>(_maxSlots);

  @override
  List<int> get textureIds {
    if (!_disposed) _readTextureIds();
    return _textureIds;
  }

  void _readTextureIds() {
    final count = mapTextureTextureIds(_handle, _textureIdBuffer, _maxSlots);
    if (count < 0) return;
    final n = count < _maxSlots ? count : _maxSlots;
    var same = _textureIds.length == n;
    for (var i = 0; same && i < n; ++i) {
      same = _textureIds[i] == _textureIdBuffer[i];
    }
    if (same) return;
    _textureIds = List.unmodifiable([
      for (var i = 0; i < n; ++i) _textureIdBuffer[i],
    ]);
  }

  @override
  final bool copyFree;

  final _events = StreamController<MapEvent>.broadcast();
  final _frames = StreamController<FrameCamera>.broadcast();
  final _readyFrames = StreamController<FrameCamera>.broadcast();
  bool _disposed = false;
  double? _width, _height, _pixelRatio, _refreshRate;
  bool _hidden = false;
  int _seq = 0;
  final _queries = PendingQueries();
  final _styleCalls = PendingStyleCalls();

  @override
  Stream<MapEvent> get events => _events.stream;

  @override
  ValueListenable<List<String>> get attribution => _attribution;
  final _attribution = ValueNotifier<List<String>>(const []);

  @override
  Stream<FrameCamera> get frames => _frames.stream;

  @override
  FrameCamera? get displayedFrame => _displayedFrame;
  FrameCamera? _displayedFrame;

  @override
  Stream<FrameCamera> get readyFrames => _readyFrames.stream;

  @override
  FrameCamera? get readyFrame => _readyFrame;
  FrameCamera? _readyFrame;

  @override
  FrameCamera? get selectedFrame => _selectedFrame;
  FrameCamera? _selectedFrame;

  @override
  bool get isDisposed => _disposed;

  @override
  void loadStyleUrl(String url) =>
      _withString(url, (p) => mapTextureLoadStyleUrl(_handle, p));

  @override
  void loadStyleJson(String json) =>
      _withString(json, (p) => mapTextureLoadStyleJson(_handle, p));

  @override
  int setCamera(MapCamera camera) {
    if (_disposed) throw const MapTextureDisposedException();
    final seq = _seq + 1;
    _check(
      mapTextureSetCamera(
        _handle,
        camera.latitude,
        camera.longitude,
        camera.zoom,
        camera.bearing,
        seq,
      ),
    );
    _seq = seq;
    return seq;
  }

  @override
  FrameCamera? selectNewest() {
    if (_disposed) throw const MapTextureDisposedException();
    final status = mapTextureSelectNewest(_handle, _chosen);
    if (status == mapTextureNotSelected) return null;
    _check(status);
    final f = _chosen.ref;
    final frame = FrameCamera(
      frameId: f.frameId,
      camera: MapCamera(
        latitude: f.latitude,
        longitude: f.longitude,
        zoom: f.zoom,
        bearing: f.bearing,
      ),
      physicalSize: Size(
        f.physicalWidth.toDouble(),
        f.physicalHeight.toDouble(),
      ),
      scaleFactor: f.scaleFactor,
      displayTime: null,
      slot: f.slot,
      seq: f.seq,
      view: _viewOf(f.view),
    );
    _selectedFrame = frame;
    // On Android the choice displays the frame, and the map sends no event
    // for it. Through the port, the report arrives after the Flutter frame and
    // after the events sent before it, as an event would (design D580 of the
    // post-events-without-isolate-entry change).
    if (f.displayed == 1) _port.sendPort.send(frame);
    return frame;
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
    final (id, result) = _queries.add();
    // The native side reads an empty array of layer ids as no array.
    if (layerIds != null && layerIds.isEmpty) {
      _queries.complete(id, 0, '[]');
      return result;
    }
    final status = using((arena) {
      final corners = arena<Double>(8);
      for (var i = 0; i < 4; ++i) {
        corners[2 * i] = worldCorners[i].dx;
        corners[2 * i + 1] = worldCorners[i].dy;
      }
      Pointer<Pointer<Utf8>> ids = nullptr;
      if (layerIds != null) {
        ids = arena<Pointer<Utf8>>(layerIds.length);
        for (var i = 0; i < layerIds.length; ++i) {
          ids[i] = layerIds[i].toNativeUtf8(allocator: arena);
        }
      }
      return mapTextureQueryRenderedFeatures(
        _handle,
        id,
        corners,
        ids,
        layerIds?.length ?? 0,
        filterJson?.toNativeUtf8(allocator: arena) ?? nullptr,
      );
    });
    if (status != mapTextureOk) {
      _queries.complete(id, status, 'native call failed with status $status');
    }
    return result;
  }

  @override
  void setFeatureState({
    required String sourceId,
    String? sourceLayerId,
    required String featureId,
    required String stateJson,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      _check(
        mapTextureSetFeatureState(
          _handle,
          sourceId.toNativeUtf8(allocator: arena),
          sourceLayerId?.toNativeUtf8(allocator: arena) ?? nullptr,
          featureId.toNativeUtf8(allocator: arena),
          stateJson.toNativeUtf8(allocator: arena),
        ),
      );
    });
  }

  @override
  void removeFeatureState({
    required String sourceId,
    String? sourceLayerId,
    String? featureId,
    String? key,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      _check(
        mapTextureRemoveFeatureState(
          _handle,
          sourceId.toNativeUtf8(allocator: arena),
          sourceLayerId?.toNativeUtf8(allocator: arena) ?? nullptr,
          featureId?.toNativeUtf8(allocator: arena) ?? nullptr,
          key?.toNativeUtf8(allocator: arena) ?? nullptr,
        ),
      );
    });
  }

  @override
  Future<void> setStyleProperty(
    StyleTarget target, {
    String? layerId,
    required String name,
    required String valueJson,
  }) => _styleCall(
    (id, arena) => mapTextureStyleSet(
      _handle,
      id,
      _styleTargetOf(target),
      layerId?.toNativeUtf8(allocator: arena) ?? nullptr,
      name.toNativeUtf8(allocator: arena),
      valueJson.toNativeUtf8(allocator: arena),
    ),
  );

  @override
  Future<Object?> styleProperty(
    StyleTarget target, {
    String? layerId,
    String? name,
  }) => _styleCall(
    (id, arena) => mapTextureStyleGet(
      _handle,
      id,
      _styleTargetOf(target),
      layerId?.toNativeUtf8(allocator: arena) ?? nullptr,
      name?.toNativeUtf8(allocator: arena) ?? nullptr,
    ),
  );

  Future<Object?> _styleCall(int Function(int id, Arena arena) call) {
    if (_disposed) return Future.error(const MapTextureDisposedException());
    final (id, result) = _styleCalls.add();
    final status = using((arena) => call(id, arena));
    if (status == mapTextureErrorDisposed) {
      _styleCalls.fail(id, const MapTextureDisposedException());
    } else if (status != mapTextureOk) {
      _styleCalls.fail(
        id,
        MapTextureException('native call failed with status $status'),
      );
    }
    return result;
  }

  static int _styleTargetOf(StyleTarget target) => switch (target) {
    StyleTarget.root => mapTextureStyleRoot,
    StyleTarget.layer => mapTextureStyleLayer,
    StyleTarget.globalState => mapTextureStyleGlobalState,
  };

  @override
  void setOverlaySource(
    int overlayId,
    String sourceId, {
    required String sourceJson,
    required bool geoJson,
    Uint8List? data,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      var bytes = nullptr.cast<Uint8>();
      if (data != null) {
        bytes = arena<Uint8>(data.isEmpty ? 1 : data.length);
        bytes.asTypedList(data.length).setAll(0, data);
      }
      final outError = arena<Pointer<Utf8>>();
      final status = mapTextureOverlaySetSource(
        _handle,
        overlayId,
        sourceId.toNativeUtf8(allocator: arena),
        geoJson ? mapTextureSourceGeoJson : mapTextureSourceJson,
        sourceJson.toNativeUtf8(allocator: arena),
        bytes,
        data?.length ?? 0,
        outError,
      );
      String? error;
      if (outError.value != nullptr) {
        error = outError.value.toDartString();
        mapTextureStringFree(outError.value);
      }
      if (status == mapTextureOk) return;
      if (status == mapTextureErrorDisposed) {
        throw const MapTextureDisposedException();
      }
      throw MapTextureException(
        error ?? 'native call failed with status $status',
      );
    });
  }

  @override
  void removeOverlaySource(int overlayId, String sourceId) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      _check(
        mapTextureOverlayRemoveSource(
          _handle,
          overlayId,
          sourceId.toNativeUtf8(allocator: arena),
        ),
      );
    });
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
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      _check(
        mapTextureOverlaySetLayers(
          _handle,
          overlayId,
          layersJson.toNativeUtf8(allocator: arena),
          placementKind,
          (belowLayerId ?? '').toNativeUtf8(allocator: arena),
          orderChild,
          orderSeq,
        ),
      );
    });
  }

  @override
  void setOverlayLayerProperties(
    int overlayId,
    String layerId, {
    required String layerJson,
    required String propertiesJson,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      _check(
        mapTextureOverlaySetLayerProperties(
          _handle,
          overlayId,
          layerId.toNativeUtf8(allocator: arena),
          layerJson.toNativeUtf8(allocator: arena),
          propertiesJson.toNativeUtf8(allocator: arena),
        ),
      );
    });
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
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      final bytes = arena<Uint8>(pixels.isEmpty ? 1 : pixels.length);
      bytes.asTypedList(pixels.length).setAll(0, pixels);
      _check(
        mapTextureOverlaySetImage(
          _handle,
          overlayId,
          imageId.toNativeUtf8(allocator: arena),
          bytes,
          pixels.length,
          width,
          height,
          pixelRatio,
          sdf ? 1 : 0,
        ),
      );
    });
  }

  @override
  void removeOverlayImage(int overlayId, String imageId) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      _check(
        mapTextureOverlayRemoveImage(
          _handle,
          overlayId,
          imageId.toNativeUtf8(allocator: arena),
        ),
      );
    });
  }

  @override
  void removeOverlay(int overlayId) {
    if (_disposed) throw const MapTextureDisposedException();
    _check(mapTextureOverlayRemove(_handle, overlayId));
  }

  @override
  void resize(Size logicalSize, double pixelRatio) {
    if (_disposed) throw const MapTextureDisposedException();
    if (logicalSize.width == _width &&
        logicalSize.height == _height &&
        pixelRatio == _pixelRatio) {
      return;
    }
    _check(
      mapTextureResize(
        _handle,
        logicalSize.width,
        logicalSize.height,
        pixelRatio,
      ),
    );
    _width = logicalSize.width;
    _height = logicalSize.height;
    _pixelRatio = pixelRatio;
  }

  @override
  void setDisplayRefreshRate(double hz) {
    if (_disposed) throw const MapTextureDisposedException();
    if (hz == _refreshRate) return;
    _check(mapTextureSetDisplayRefreshRate(_handle, hz));
    _refreshRate = hz;
  }

  @override
  void setHidden(bool hidden) {
    if (_disposed) throw const MapTextureDisposedException();
    if (hidden == _hidden) return;
    _check(mapTextureSetHidden(_handle, hidden ? 1 : 0));
    _hidden = hidden;
  }

  @override
  MapTextureStats stats() {
    final out = calloc<MapTextureStatsStruct>();
    try {
      _check(mapTextureGetStats(_handle, out));
      return _statsOf(out.ref);
    } finally {
      calloc.free(out);
    }
  }

  @override
  void cameraCommand(
    int requestId,
    int mode,
    NativeCamera camera, {
    double durationMs = -1,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      final native = arena<MapTextureCameraStruct>();
      _writeCamera(native.ref, camera);
      _check(
        mapTextureCameraCommand(_handle, requestId, mode, native, durationMs),
      );
    });
  }

  @override
  void fitBounds(
    int requestId,
    int mode,
    NativeFit fit, {
    double durationMs = -1,
  }) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      final native = arena<MapTextureFitStruct>();
      native.ref
        ..south = fit.south
        ..west = fit.west
        ..north = fit.north
        ..east = fit.east
        ..fields = fit.fields
        ..paddingTop = fit.paddingTop
        ..paddingLeft = fit.paddingLeft
        ..paddingBottom = fit.paddingBottom
        ..paddingRight = fit.paddingRight
        ..bearing = fit.bearing
        ..pitch = fit.pitch;
      _check(mapTextureFitBounds(_handle, requestId, mode, native, durationMs));
    });
  }

  @override
  void cancelTransitions() {
    if (_disposed) throw const MapTextureDisposedException();
    _check(mapTextureCancelTransitions(_handle));
  }

  @override
  void setLimits(NativeLimits limits) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      final native = arena<MapTextureLimitsStruct>();
      _writeLimits(native.ref, limits);
      _check(mapTextureSetLimits(_handle, native));
    });
  }

  @override
  void createGestureRecognizer(NativeGestureOptions options) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      final native = arena<MapTextureGestureOptionsStruct>();
      _writeGestureOptions(native.ref, options);
      _check(mapTextureGestureCreate(_handle, native));
    });
  }

  @override
  void setGestureOptions(NativeGestureOptions options) {
    if (_disposed) throw const MapTextureDisposedException();
    using((arena) {
      final native = arena<MapTextureGestureOptionsStruct>();
      _writeGestureOptions(native.ref, options);
      _check(mapTextureGestureSetOptions(_handle, native));
    });
  }

  @override
  GestureResult handleGesture(GestureInput input, double timeMs) {
    if (_disposed) throw const MapTextureDisposedException();
    _gestureInput.ref
      ..type = input.type
      ..pointerId = input.pointerId
      ..pointerKind = input.pointerKind
      ..dragAction = input.dragAction
      ..flags = input.flags
      ..modes = input.modes
      ..hasAnchor = input.hasAnchor ? 1 : 0
      ..x = input.position.dx
      ..y = input.position.dy
      ..discrete = input.discrete ? 1 : 0
      ..panX = input.pan.dx
      ..panY = input.pan.dy
      ..zoom = input.zoom
      ..bearing = input.bearing
      ..pitch = input.pitch;
    _check(
      mapTextureGestureHandle(_handle, _gestureInput, timeMs, _gestureResult),
    );
    return _gestureResultOf(_gestureResult.ref);
  }

  @override
  GestureResult tickGesture(double timeMs) {
    if (_disposed) throw const MapTextureDisposedException();
    _check(mapTextureGestureTick(_handle, timeMs, _gestureResult));
    return _gestureResultOf(_gestureResult.ref);
  }

  @override
  int setMarkers(int list, List<LatLng> coordinates) {
    if (_disposed) throw const MapTextureDisposedException();
    return using((arena) {
      final count = coordinates.length;
      final latLngs = arena<Double>(count == 0 ? 1 : 2 * count);
      for (var i = 0; i < count; ++i) {
        latLngs[2 * i] = coordinates[i].latitude;
        latLngs[2 * i + 1] = coordinates[i].longitude;
      }
      final version = mapTextureSetMarkers(_handle, list, latLngs, count);
      if (version < 0) _check(version);
      return version;
    });
  }

  @override
  ({Float64List points, int version})? markerPositions(
    int frameId,
    int list,
    int capacity,
  ) {
    if (_disposed || capacity <= 0) return null;
    return using((arena) {
      final out = arena<Double>(3 * capacity);
      final count = arena<Int32>(), version = arena<Int64>();
      final status = mapTextureMarkerPositions(
        _handle,
        frameId,
        list,
        out,
        capacity,
        count,
        version,
      );
      if (status != mapTextureOk) return null;
      return (
        points: Float64List.fromList(out.asTypedList(3 * count.value)),
        version: version.value,
      );
    });
  }

  @override
  ({double x, double y, double elevation})? frameProject(
    int frameId,
    LatLng coordinate,
  ) {
    if (_disposed) return null;
    return using((arena) {
      final x = arena<Double>(), y = arena<Double>(), e = arena<Double>();
      final status = mapTextureFrameProject(
        _handle,
        frameId,
        coordinate.latitude,
        coordinate.longitude,
        x,
        y,
        e,
      );
      if (status != mapTextureOk) return null;
      return (x: x.value, y: y.value, elevation: e.value);
    });
  }

  @override
  LatLng? frameUnproject(int frameId, Offset position) {
    if (_disposed) return null;
    return using((arena) {
      final latitude = arena<Double>(), longitude = arena<Double>();
      final status = mapTextureFrameUnproject(
        _handle,
        frameId,
        position.dx,
        position.dy,
        latitude,
        longitude,
      );
      if (status != mapTextureOk) return null;
      return LatLng(latitude.value, longitude.value);
    });
  }

  @override
  Offset? projectForTesting(double latitude, double longitude) {
    if (_disposed) throw const MapTextureDisposedException();
    return using((arena) {
      final x = arena<Double>(), y = arena<Double>();
      final status = mapTextureProjectForTesting(
        _handle,
        latitude,
        longitude,
        x,
        y,
      );
      if (status == mapTextureErrorInvalidArgument) return null;
      _check(status);
      return Offset(x.value, y.value);
    });
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    mapTextureDispose(_handle);
    _queries.failAll(StateError('the map was disposed'));
    _styleCalls.failAll(StateError('the map was disposed'));
    // The port closes when the end message that the dispose posted arrives,
    // after the map's last event, so that every event is freed (D579).
    calloc.free(_chosen);
    calloc.free(_textureIdBuffer);
    calloc.free(_gestureInput);
    calloc.free(_gestureResult);
    _events.close();
    _frames.close();
    _readyFrames.close();
    _attribution.dispose();
  }

  void _withString(String value, int Function(Pointer<Utf8>) call) {
    if (_disposed) throw const MapTextureDisposedException();
    final pointer = value.toNativeUtf8();
    try {
      _check(call(pointer));
    } finally {
      malloc.free(pointer);
    }
  }

  void _check(int status) {
    if (status == mapTextureOk) return;
    if (status == mapTextureErrorDisposed) {
      throw const MapTextureDisposedException();
    }
    throw MapTextureException('native call failed with status $status');
  }

  void _onMessage(Object? message) {
    if (message is int) {
      _onEvent(Pointer.fromAddress(message));
    } else if (message is FrameCamera) {
      if (_disposed) return;
      _displayedFrame = message;
      _frames.add(message);
    } else {
      _closeEventPort(_port);
    }
  }

  void _onEvent(Pointer<MapTextureEventStruct> pointer) {
    final e = pointer.ref;
    final type = e.type;
    final nativeMessage = e.message == nullptr
        ? null
        : e.message.toDartString();
    final message = nativeMessage ?? '';
    final requestId = e.requestId;
    final status = e.status;
    final id = e.id == nullptr ? '' : e.id.toDartString();
    FrameCamera? frame;
    if (type == mapTextureEventFrameDisplayed ||
        type == mapTextureEventFrameReady) {
      frame = FrameCamera(
        frameId: e.frameId,
        camera: MapCamera(
          latitude: e.latitude,
          longitude: e.longitude,
          zoom: e.zoom,
          bearing: e.bearing,
        ),
        physicalSize: Size(
          e.physicalWidth.toDouble(),
          e.physicalHeight.toDouble(),
        ),
        scaleFactor: e.scaleFactor,
        displayTime: type == mapTextureEventFrameReady || e.displayTimeUs < 0
            ? null
            : e.displayTimeUs,
        slot: e.slot,
        seq: e.seq,
        view: _viewOf(e.view),
      );
    }
    final settledGeneration = e.view.mapUpdateGeneration;
    mapTextureEventFree(pointer);
    if (_disposed) return;

    switch (type) {
      case mapTextureEventStyleLoaded:
        _events.add(const StyleLoaded());
      case mapTextureEventLoadingFailed:
        _events.add(LoadingFailed(message));
      case mapTextureEventRenderError:
        _events.add(RenderError(message));
      case mapTextureEventIdle:
        _events.add(const MapIdle());
      case mapTextureEventFrameDisplayed:
        _displayedFrame = frame;
        _frames.add(frame!);
      case mapTextureEventFrameReady:
        _readyFrame = frame;
        _readyFrames.add(frame!);
      case mapTextureEventQueryResult:
        _queries.complete(requestId, status, message);
      case mapTextureEventCameraTransitionEnded:
        _events.add(CameraTransitionEnded(requestId, status));
      case mapTextureEventCameraSettled:
        _events.add(CameraSettled(settledGeneration));
      case mapTextureEventStyleResult:
        _styleCalls.complete(requestId, status, nativeMessage);
      case mapTextureEventAttribution:
        _attribution.value = List.unmodifiable(
          (jsonDecode(message) as List).cast<String>(),
        );
      case mapTextureEventOverlayFailed:
        _events.add(OverlayFailed(status, id, message));
      case mapTextureEventNotch:
        _events.add(
          CameraNotch(
            axis: e.notchAxis,
            kind: e.notchKind,
            value: e.notchValue,
          ),
        );
    }
  }
}
