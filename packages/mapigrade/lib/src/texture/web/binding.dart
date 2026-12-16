// The js_interop types of the FFI's TypeScript binding (bindings/typescript,
// browser entry), which the browser archives bundle into `binding.js` (design
// D451 of the add-web-map change). Only the calls that the web controller
// makes are declared. Options and descriptors are plain objects, which the
// controller makes with `jsify()` from the binding's field names.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// The ES module `binding.js`.
extension type BindingModule._(JSObject _) implements JSObject {
  /// Loads the browser module from the URL of its `maplibre_native_ffi.js`.
  external JSPromise<JSAny?> loadModule(String url);

  /// The class `RuntimeHandle`.
  @JS('RuntimeHandle')
  external RuntimeHandleClass get runtimeHandle;

  /// The class `WebObject`.
  @JS('WebObject')
  external WebObjectClass get webObject;
}

/// Imports the bundled binding at [url].
Future<BindingModule> importBinding(String url) async =>
    (await importModule(url.toJS).toDart) as BindingModule;

/// The static members of `RuntimeHandle`.
extension type RuntimeHandleClass._(JSObject _) implements JSObject {
  /// Creates a runtime.
  external RuntimeHandleJs create(JSObject options);
}

/// The static members of `WebObject`.
extension type WebObjectClass._(JSObject _) implements JSObject {
  /// Lends [value] to the module.
  external WebObjectJs of(JSObject value);
}

/// A `WebObject`.
extension type WebObjectJs._(JSObject _) implements JSObject {
  /// The `mln_web_object` handle.
  external int get handle;

  /// Releases the module's reference to the object.
  external void close();
}

/// A `RuntimeHandle`.
extension type RuntimeHandleJs._(JSObject _) implements JSObject {
  /// Creates a map with the `MapCreateOptions` [options].
  external MapHandleJs createMap(JSObject options);

  /// Sets the event handler `{callback}`.
  external JSPromise<JSAny?> setEventHandler(JSObject handler);

  /// Sets the `ResourceTransform` `{callback}`.
  external JSPromise<JSAny?> setResourceTransform(JSObject transform);

  /// Releases the runtime in any state.
  external void dispose();
}

/// A `ResourceTransformRequestHandle`, which [complete] ends.
extension type ResourceTransformRequestJs._(JSObject _) implements JSObject {
  /// Answers the request with the `ResourceTransformResponse` [response].
  external void complete(JSObject response);
}

/// A `MapHandle`.
extension type MapHandleJs._(JSObject _) implements JSObject {
  /// The map's id, which its events name as their source.
  external JSBigInt get id;

  /// Completes when the map has been created.
  external JSPromise<JSAny?> get ready;

  /// Attaches the `RenderTarget` [target]. Completes when the attach has
  /// completed, in driver work.
  external JSPromise<JSAny?> attachTarget(
    JSObject target,
    JSAny? device,
    JSObject options,
  );

  /// Detaches the target, in driver work.
  external JSPromise<JSAny?> detachTarget();

  /// Detaches the target without its pending work.
  external JSObject abandonTarget(bool keepGraphics);

  /// Runs the driver work that the map has, also after its dispose.
  external void serviceDriverWork();

  /// The results of the frames that ended since the last call.
  external JSArray<RenderFrameResultJs> drainFrameResults();

  /// Asks for a frame with the `FrameDemand` [demand].
  external void demandFrame(JSObject demand);

  /// Why rendering failed.
  external String getRenderFailure();

  /// The state of the target.
  external RenderSnapshotJs getRenderSnapshot();

  /// See `MapHandle.queryRenderedFeatures`.
  external JSPromise<JSArray<JSObject>> queryRenderedFeatures(
    JSObject geometry,
    JSObject options,
  );

  /// The map's commands without completions.
  external MapHandleDiscardingJs get discarding;

  /// Applies the `CameraUpdate` [update].
  external JSPromise<CommandCompletionJs> updateCamera(JSObject update);

  /// Fits the camera to the `CameraFitArea` [area] with the
  /// `CameraFitUpdate` [update].
  external JSPromise<CommandCompletionJs> fitCamera(
    JSObject area,
    JSObject update,
  );

  /// Cancels the running camera transitions.
  external JSPromise<CommandCompletionJs> cancelCameraTransitions();

  /// Sets the `MapOptions` [options].
  external JSPromise<CommandCompletionJs> setOptions(JSObject options);

  /// Resizes the map and its target to the `LogicalExtent` [extent].
  external JSPromise<CommandCompletionJs> resize(JSObject extent);

  /// The map's state now.
  external MapSnapshotJs getSnapshot();

  /// Creates the map's gesture recognizer with `GestureOptions`.
  external GestureRecognizerJs gestureRecognizerCreate(JSObject options);

  /// The logical positions of the `LatLng`s [coordinates] in the `MapView`
  /// [view].
  external JSArray<ScreenPointJs> pixelsForLatLngs(
    JSObject view,
    JSArray<JSObject> coordinates,
  );

  /// The coordinates at the `ScreenPoint`s [points] of the `MapView` [view],
  /// with longitudes within ±180° when [wrapped].
  external JSArray<LatLngJs> latLngsForPixels(
    JSObject view,
    JSArray<JSObject> points,
    bool wrapped,
  );

  /// The values of the `LatLng` [coordinate] in the `MapView` [view] that
  /// [fields], a set of `ViewLocationInfoField` bits, selects.
  external ViewLocationInfoJs getLocationInfo(
    JSObject view,
    JSObject coordinate,
    int fields,
  );

  /// See `MapHandle.addStyleSourceJson`.
  external JSPromise<CommandCompletionJs> addStyleSourceJson(
    String sourceId,
    JSAny? sourceJson,
  );

  /// See `MapHandle.addStyleLayerJson`.
  external JSPromise<CommandCompletionJs> addStyleLayerJson(
    JSAny? layerJson,
    String beforeLayerId,
  );

  /// See `MapHandle.moveStyleLayer`.
  external JSPromise<CommandCompletionJs> moveStyleLayer(
    String layerId,
    String beforeLayerId,
  );

  /// See `MapHandle.removeStyleLayer`.
  external JSPromise<CommandCompletionJs> removeStyleLayer(String layerId);

  /// See `MapHandle.removeStyleSource`.
  external JSPromise<CommandCompletionJs> removeStyleSource(String sourceId);

  /// See `MapHandle.removeStyleImage`.
  external JSPromise<CommandCompletionJs> removeStyleImage(String imageId);

  /// See `MapHandle.setStyleImage`.
  external JSPromise<CommandCompletionJs> setStyleImage(
    String imageId,
    JSObject image,
    JSObject options,
  );

  /// See `MapHandle.getStyleImage`.
  external JSPromise<JSAny?> getStyleImage(String imageId);

  /// Sets the data of a GeoJSON source to the `JsonDocument` [data].
  external JSPromise<CommandCompletionJs> setGeoJsonSourceData(
    String sourceId,
    JSObject data,
  );

  /// See `MapHandle.listStyleLayers`.
  external JSPromise<JSArray<StyleLayerInfoJs>> listStyleLayers();

  /// The style's sources: an object of source objects by ID, without the
  /// data of GeoJSON sources.
  external JSPromise<JSAny?> listStyleSources();

  /// See `MapHandle.setFeatureState`.
  external JSPromise<CommandCompletionJs> setFeatureState(
    JSObject selector,
    JSAny? state,
  );

  /// See `MapHandle.removeFeatureState`.
  external JSPromise<CommandCompletionJs> removeFeatureState(JSObject selector);

  /// See `MapHandle.setStyleRootProperty`.
  external JSPromise<CommandCompletionJs> setStyleRootProperty(
    String propertyName,
    JSAny? value,
  );

  /// See `MapHandle.setStyleLayerProperty`.
  external JSPromise<CommandCompletionJs> setStyleLayerProperty(
    String layerId,
    String propertyName,
    JSAny? value,
  );

  /// See `MapHandle.setGlobalStateProperty`.
  external JSPromise<CommandCompletionJs> setGlobalStateProperty(
    String propertyName,
    JSAny? value,
  );

  /// See `MapHandle.getStyleRootProperty`.
  external JSPromise<JSAny?> getStyleRootProperty(String propertyName);

  /// See `MapHandle.getStyleLayerProperty`.
  external JSPromise<JSAny?> getStyleLayerProperty(
    String layerId,
    String propertyName,
  );

  /// See `MapHandle.getGlobalState`.
  external JSPromise<JSAny?> getGlobalState();

  /// Releases the map in any state.
  external void dispose();
}

/// A `MapHandleDiscarding`: commands that throw when the map refuses them,
/// and report nothing else.
extension type MapHandleDiscardingJs._(JSObject _) implements JSObject {
  /// Loads the `JsonDocument` [style]. A failed load raises a loading-failed
  /// event.
  external void setStyle(JSObject style);
}

/// The `JsonDocument` at [url].
JSObject jsonDocumentAt(String url) => JSObject()
  ..['kind'] = 'url'.toJS
  ..['value'] = url.toJS;

/// The `JsonDocument` of the parsed JSON [value].
JSObject jsonDocumentOf(JSAny? value) => JSObject()
  ..['kind'] = 'text'.toJS
  ..['value'] = value;

/// A `CommandCompletion`.
extension type CommandCompletionJs._(JSObject _) implements JSObject {
  /// The render update that includes the command.
  external JSBigInt get renderUpdateGeneration;
}

/// A `MapSnapshot`.
extension type MapSnapshotJs._(JSObject _) implements JSObject {
  /// Whether a gesture or its glide moves the camera.
  external bool get gestureInProgress;

  /// Whether a camera transition runs.
  external bool get transitionInProgress;

  /// The render updates that the map has made.
  external JSBigInt get latestRenderUpdateGeneration;

  /// The map's view.
  external MapViewJs get view;

  /// How the map selects tiles.
  external MapTileSettingsJs get tile;

  /// The camera's limits and motion.
  external CameraSettingsJs get cameraSettings;
}

/// A `CameraSettings`.
extension type CameraSettingsJs._(JSObject _) implements JSObject {
  /// A `CameraMomentum`.
  external JSObject get momentum;

  /// A `CameraDetents`.
  external JSObject get detents;
}

/// A `MapTileSettings`.
extension type MapTileSettingsJs._(JSObject _) implements JSObject {
  /// How much of a pitched view keeps the map's zoom.
  external double get lodZoomTolerance;
}

/// A `RenderSnapshot`.
extension type RenderSnapshotJs._(JSObject _) implements JSObject {
  /// A `RenderState`.
  external int get state;

  /// The `Status` that rendering failed with.
  external int get failureStatus;
}

/// A `RenderFrameResult`.
extension type RenderFrameResultJs._(JSObject _) implements JSObject {
  /// A `RenderResult`.
  external int get disposition;

  /// The map update that the frame shows.
  external JSBigInt get mapUpdateGeneration;

  /// Whether the map needs another frame.
  external bool get needsRepaint;

  /// The view that the frame drew.
  external MapViewJs get view;

  /// How the frame drew world positions.
  external FrameTransformJs get frameTransform;

  /// A `RenderMode`: 0 partial, 1 full.
  external int get mode;
}

/// A `MapView`. It is passed back to [MapHandleJs.pixelsForLatLngs] and the
/// other conversions as it is.
extension type MapViewJs._(JSObject _) implements JSObject {
  /// The view's camera.
  external CameraJs get camera;

  /// The view's size.
  external LogicalExtentJs get extent;
}

/// A `LogicalExtent`.
extension type LogicalExtentJs._(JSObject _) implements JSObject {
  /// The logical width.
  external double get width;

  /// The logical height.
  external double get height;

  /// Physical pixels per logical pixel.
  external double get scaleFactor;
}

/// A `Camera`.
extension type CameraJs._(JSObject _) implements JSObject {
  /// The center.
  external LatLngJs get center;

  /// The altitude of the center in meters.
  external double get centerAltitude;

  /// Where the center draws in the visible area.
  external FocusJs get focus;

  /// The zoom.
  external double get zoom;

  /// The bearing in degrees.
  external double get bearing;

  /// The pitch in degrees.
  external double get pitch;

  /// The roll in degrees.
  external double get roll;

  /// The vertical field of view in degrees.
  external double get fieldOfView;
}

/// A `LatLng`.
extension type LatLngJs._(JSObject _) implements JSObject {
  /// The latitude in degrees.
  external double get latitude;

  /// The longitude in degrees.
  external double get longitude;
}

/// A `Focus`: fractions of the visible area's width and height.
extension type FocusJs._(JSObject _) implements JSObject {
  /// The fraction of the width.
  external double get x;

  /// The fraction of the height.
  external double get y;
}

/// A `FrameTransform`.
extension type FrameTransformJs._(JSObject _) implements JSObject {
  /// The clip matrix, by columns.
  external Mat4Js get matrix;

  /// A `ClipDepthRange`.
  external int get clipDepthRange;

  /// Whether the frame drew a globe.
  external bool get globe;
}

/// A `Mat4`: four columns.
extension type Mat4Js._(JSObject _) implements JSObject {
  /// The first column.
  external Vec4Js get x;

  /// The second column.
  external Vec4Js get y;

  /// The third column.
  external Vec4Js get z;

  /// The fourth column.
  external Vec4Js get w;
}

/// A `Vec4`.
extension type Vec4Js._(JSObject _) implements JSObject {
  /// The first component.
  external double get x;

  /// The second component.
  external double get y;

  /// The third component.
  external double get z;

  /// The fourth component.
  external double get w;
}

/// A `ScreenPoint`.
extension type ScreenPointJs._(JSObject _) implements JSObject {
  /// The logical x.
  external double get x;

  /// The logical y.
  external double get y;
}

/// A `ViewLocationInfo`.
extension type ViewLocationInfoJs._(JSObject _) implements JSObject {
  /// Whether the globe hides the coordinate from the camera.
  external bool? get occluded;

  /// Meters above sea level, with the terrain's exaggeration; null where the
  /// frame drew no terrain.
  external double? get elevationMeters;
}

/// A `GestureRecognizerHandle`.
extension type GestureRecognizerJs._(JSObject _) implements JSObject {
  /// Passes the `GestureInput` [input] at [timeMs].
  external GestureResultJs handle(JSObject input, double timeMs);

  /// Replaces the `GestureOptions`.
  external void setOptions(JSObject options);

  /// Releases the recognizer.
  external void dispose();
}

/// A `GestureResult`.
extension type GestureResultJs._(JSObject _) implements JSObject {
  /// Whether the recognizer used the input.
  external bool get handled;

  /// A `GestureNextTick`.
  external int get nextTick;

  /// For `GestureNextTick.at`.
  external double get nextTickMs;

  /// Whether a box zoom is being drawn.
  external bool get boxZoomActive;

  /// The box of the box zoom.
  external ScreenBoxJs get boxZoom;

  /// The events, in order.
  external JSArray<TaggedJs> get events;
}

/// A `ScreenBox`.
extension type ScreenBoxJs._(JSObject _) implements JSObject {
  /// The minimum corner.
  external ScreenPointJs get min;

  /// The maximum corner.
  external ScreenPointJs get max;
}

/// A value of a tagged union of the binding: `{kind, value}`.
extension type TaggedJs._(JSObject _) implements JSObject {
  /// The variant.
  external String get kind;

  /// The variant's value, if it has one.
  external JSObject? get value;
}

/// A `RuntimeEvent`.
extension type RuntimeEventJs._(JSObject _) implements JSObject {
  /// A `RuntimeEventType`.
  external int get type;

  /// The id of the map that raised the event.
  external JSBigInt get source;

  /// The text of a failure, or empty.
  external String get message;

  /// The event's payload.
  external TaggedJs get payload;
}

/// The number value of the bigint [value], which is below 2^53.
int bigIntToInt(JSBigInt value) =>
    globalContext.callMethod<JSNumber>('Number'.toJS, value).toDartInt;

/// The bigint of [value].
JSBigInt intToBigInt(int value) =>
    globalContext.callMethod<JSBigInt>('BigInt'.toJS, value.toJS);

/// An entry of `MapHandle.listStyleLayers`.
extension type StyleLayerInfoJs._(JSObject _) implements JSObject {
  /// The layer's ID.
  external String get id;

  /// The layer's type.
  external String get type;
}

/// A `MaplibreError` of the binding.
extension type MaplibreErrorJs._(JSObject _) implements JSObject {
  /// The `mln_status` of the failed call.
  external int get status;

  /// The diagnostic message, which may be empty.
  external String get diagnostic;
}

@JS('JSON.parse')
external JSAny? _jsonParse(String text);

@JS('JSON.stringify')
external String? _jsonStringify(JSAny? value);

/// Parses the JSON [text] into a JavaScript value.
JSAny? parseJson(String text) => _jsonParse(text);

/// The JSON text of the JavaScript [value], or null for undefined.
String? stringifyJson(JSAny? value) => _jsonStringify(value);

extension on JSPromise<JSAny?> {
  @JS('then')
  external void _then(JSFunction onFulfilled, JSFunction onRejected);
}

/// Calls [onValue] with the value of [promise], or [onError] with the status
/// and diagnostic of the `MaplibreError` it rejects with; another error has
/// the status `nativeError` (-5) and its text.
void settle<T extends JSAny?>(
  JSPromise<T> promise,
  void Function(T value) onValue,
  void Function(int status, String message) onError,
) {
  (promise as JSPromise<JSAny?>)._then(
    ((JSAny? value) => onValue(value as T)).toJS,
    ((JSAny? error) {
      if (error.isA<JSObject>() && (error as JSObject).has('status')) {
        final maplibre = error as MaplibreErrorJs;
        onError(maplibre.status, maplibre.diagnostic);
      } else {
        onError(-5, '$error');
      }
    }).toJS,
  );
}
