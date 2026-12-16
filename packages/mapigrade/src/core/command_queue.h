// Commands from Dart to the map thread.
//
// Style loads, resizes, memory reduction, feature state, style properties,
// overlays, target tasks and dispose go into an ordered queue and are never
// dropped or reordered. Consecutive resizes are coalesced so that a window drag doesn't
// allocate a buffer set per intermediate size. Camera updates of a map whose
// camera Dart owns go into a single slot where the latest update wins, with
// its sequence number. Camera commands of a map that owns its camera (design
// D235) go into the ordered queue.
//
// All methods are safe to call from any thread.
#pragma once

#include <cstdint>
#include <deque>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include "overlay.h"

namespace map_texture {

// The GeoJSON text of an overlay source, which the map stores as long as the
// source exists, to install it again after each style load (design D224).
using GeoJsonText = std::shared_ptr<const std::string>;

struct EdgeInsets {
  double top = 0;
  double left = 0;
  double bottom = 0;
  double right = 0;

  bool operator==(const EdgeInsets&) const = default;
};

// Where the camera's center is drawn in the map, as a fraction of its width
// and height; mln_focus.
struct Focus {
  double x = 0.5;
  double y = 0.5;

  bool operator==(const Focus&) const = default;
};

// A camera with the fields of mln_camera (design D247). A map whose camera
// Dart owns sets only the center, zoom and bearing.
struct Camera {
  double latitude = 0;
  double longitude = 0;
  double zoom = 0;
  double bearing = 0;
  double pitch = 0;
  double center_altitude = 0;
  Focus focus = {};
  double roll = 0;
  double field_of_view = 0;

  bool operator==(const Camera&) const = default;
};

// The limits of a map that owns its camera, as in mln_map_options.
struct CameraLimits {
  double min_zoom = 0;
  double max_zoom = 25.5;
  double min_pitch = 0;
  double max_pitch = 60;
  bool has_bounds = false;
  double south = 0;
  double west = 0;
  double north = 0;
  double east = 0;
};

// A camera command of a map that owns its camera (design D236).
struct CameraCommand {
  enum class Type { kUpdate, kFit, kCancel, kLimits };
  Type type = Type::kUpdate;
  int64_t request_id = 0;
  // An mln_camera_update_mode, for kUpdate and kFit.
  uint32_t mode = 0;
  // For kUpdate: the mln_camera_option_field bits of the fields of `camera`
  // that the command sets. For kFit: the mln_camera_fit_option_field bits of
  // `camera.bearing` and `camera.pitch`.
  uint32_t fields = 0;
  Camera camera;
  // For kFit: the area fits in the map less this, centered in what remains
  // (design D560 of the adopt-ffi-0-202612-5 change).
  EdgeInsets fit_padding;
  // A negative duration leaves the animation's duration to MapLibre.
  double duration_ms = -1;
  // For kFit, and for kLimits in `limits`.
  double south = 0;
  double west = 0;
  double north = 0;
  double east = 0;
  CameraLimits limits;
};

struct CameraUpdate {
  Camera camera;
  int64_t seq = 0;
  // When the camera was set (steady clock, ns), or 0 if unknown.
  int64_t set_at_ns = 0;
};

struct Viewport {
  double logical_width = 0;
  double logical_height = 0;
  double pixel_ratio = 1;

  bool operator==(const Viewport&) const = default;
};

// The features whose feature state a command sets or removes.
struct FeatureStateTarget {
  std::string source_id;
  std::optional<std::string> source_layer_id;
  // Required to set state. To remove, nothing removes the state of every
  // feature of the source or source layer.
  std::optional<std::string> feature_id;
  // To remove, the one key to remove; nothing removes every key.
  std::optional<std::string> key;
};

// The pixels and options of an overlay's style image (design D337):
// premultiplied RGBA8 rows of `width` * 4 bytes, from the top row down.
struct OverlayImage {
  std::shared_ptr<const std::string> pixels;
  int32_t width = 0;
  int32_t height = 0;
  float pixel_ratio = 1;
  bool sdf = false;
};

// One style layer of an overlay: its ID, the source it names, or empty for a
// layer without one, and its JSON object.
struct OverlayLayerSpec {
  std::string id;
  std::string source;
  std::string json;

  bool operator==(const OverlayLayerSpec&) const = default;
};

// An overlay command (design D198 of the add-mapigrade-polyline-layer change,
// D335, D337 and D338 of the add-style-overlay change): the overlay `id`, and
// - kOverlaySetSource: the source `item_id`, its kind and JSON, and for a
//   GeoJSON source its data, or none to keep the data it has;
// - kOverlayRemoveSource and kOverlayRemoveImage: the ID `item_id`;
// - kOverlaySetLayers: the style layers, placement and order key;
// - kOverlaySetLayerProperties: the layer `item_id`, its new JSON, and the
//   changed properties as names and JSON values;
// - kOverlaySetImage: the image `item_id` and its pixels.
struct OverlayCommand {
  int64_t id = 0;
  std::string item_id;
  SourceKind source_kind = SourceKind::kJson;
  std::string json;
  GeoJsonText data;
  std::vector<OverlayLayerSpec> layers;
  std::vector<std::pair<std::string, std::string>> properties;
  OverlayImage image;
  Placement placement;
  OrderKey order;
};

// A set or read of a style property (map_texture_style_set() and
// map_texture_style_get()). `target` is a MAP_TEXTURE_STYLE_*; `value` is the
// JSON value of a set.
struct StyleCommand {
  int64_t request_id = 0;
  int32_t target = 0;
  std::string layer_id;
  std::string name;
  std::string value;
};

struct Command {
  enum class Kind {
    kStyleUrl,
    kStyleJson,
    kResize,
    kReduceMemoryUse,
    kSetFeatureState,
    kRemoveFeatureState,
    kOverlaySetSource,
    kOverlayRemoveSource,
    kOverlaySetLayers,
    kOverlaySetLayerProperties,
    kOverlaySetImage,
    kOverlayRemoveImage,
    kOverlayRemove,
    kCamera,
    kStyleSet,
    kStyleGet,
    // Work of the platform render target on the map thread.
    kTargetTask,
    // For tests: records a rest probe, which the map thread answers at the
    // end of the loop iteration (MapTexture::AtRestForTesting).
    kRestProbe,
    // The map sleeps or wakes (design D289 of the sleep-maps-when-hidden
    // change).
    kSleep,
    kWake,
    kDispose,
  };

  Kind kind;
  // The URL for kStyleUrl, the JSON document for kStyleJson, the state JSON
  // object for kSetFeatureState.
  std::string text;
  // Set for kResize.
  Viewport viewport;
  // Set for kTargetTask.
  std::function<void()> task;
  // Set for kSetFeatureState and kRemoveFeatureState.
  FeatureStateTarget feature;
  // Set for the kOverlay* kinds.
  OverlayCommand overlay;
  // Set for kCamera.
  CameraCommand camera = {};
  // Set for kStyleSet and kStyleGet.
  StyleCommand style = {};
  // Set for kSleep: whether the map keeps the frame Dart displays.
  bool keep_displayed = false;

  static Command StyleUrl(std::string url) {
    return {Kind::kStyleUrl, std::move(url), {}, {}, {}, {}};
  }
  static Command StyleJson(std::string json) {
    return {Kind::kStyleJson, std::move(json), {}, {}, {}, {}};
  }
  static Command Resize(Viewport viewport) {
    return {Kind::kResize, {}, viewport, {}, {}, {}};
  }
  static Command ReduceMemoryUse() {
    return {Kind::kReduceMemoryUse, {}, {}, {}, {}, {}};
  }
  static Command SetFeatureState(FeatureStateTarget feature,
                                 std::string state) {
    return {Kind::kSetFeatureState, std::move(state), {}, {},
            std::move(feature), {}};
  }
  static Command RemoveFeatureState(FeatureStateTarget feature) {
    return {Kind::kRemoveFeatureState, {}, {}, {}, std::move(feature), {}};
  }
  static Command ForOverlay(Kind kind, OverlayCommand overlay) {
    Command command{kind, {}, {}, {}, {}, {}};
    command.overlay = std::move(overlay);
    return command;
  }
  static Command OverlaySetSource(int64_t id, std::string source_id,
                                  SourceKind kind, std::string json,
                                  GeoJsonText data) {
    OverlayCommand overlay;
    overlay.id = id;
    overlay.item_id = std::move(source_id);
    overlay.source_kind = kind;
    overlay.json = std::move(json);
    overlay.data = std::move(data);
    return ForOverlay(Kind::kOverlaySetSource, std::move(overlay));
  }
  static Command OverlayRemoveSource(int64_t id, std::string source_id) {
    OverlayCommand overlay;
    overlay.id = id;
    overlay.item_id = std::move(source_id);
    return ForOverlay(Kind::kOverlayRemoveSource, std::move(overlay));
  }
  static Command OverlaySetLayers(int64_t id,
                                  std::vector<OverlayLayerSpec> layers,
                                  Placement placement, OrderKey order) {
    OverlayCommand overlay;
    overlay.id = id;
    overlay.layers = std::move(layers);
    overlay.placement = std::move(placement);
    overlay.order = order;
    return ForOverlay(Kind::kOverlaySetLayers, std::move(overlay));
  }
  static Command OverlaySetLayerProperties(
      int64_t id, std::string layer_id, std::string layer_json,
      std::vector<std::pair<std::string, std::string>> properties) {
    OverlayCommand overlay;
    overlay.id = id;
    overlay.item_id = std::move(layer_id);
    overlay.json = std::move(layer_json);
    overlay.properties = std::move(properties);
    return ForOverlay(Kind::kOverlaySetLayerProperties, std::move(overlay));
  }
  static Command OverlaySetImage(int64_t id, std::string image_id,
                                 OverlayImage image) {
    OverlayCommand overlay;
    overlay.id = id;
    overlay.item_id = std::move(image_id);
    overlay.image = std::move(image);
    return ForOverlay(Kind::kOverlaySetImage, std::move(overlay));
  }
  static Command OverlayRemoveImage(int64_t id, std::string image_id) {
    OverlayCommand overlay;
    overlay.id = id;
    overlay.item_id = std::move(image_id);
    return ForOverlay(Kind::kOverlayRemoveImage, std::move(overlay));
  }
  static Command OverlayRemove(int64_t id) {
    OverlayCommand overlay;
    overlay.id = id;
    return ForOverlay(Kind::kOverlayRemove, std::move(overlay));
  }
  static Command ForCamera(CameraCommand camera) {
    Command command{Kind::kCamera, {}, {}, {}, {}, {}};
    command.camera = camera;
    return command;
  }
  static Command ForStyle(Kind kind, StyleCommand style) {
    Command command{kind, {}, {}, {}, {}, {}};
    command.style = std::move(style);
    return command;
  }
  static Command TargetTask(std::function<void()> task) {
    return {Kind::kTargetTask, {}, {}, std::move(task), {}, {}};
  }
  static Command RestProbe(std::function<void()> record) {
    return {Kind::kRestProbe, {}, {}, std::move(record), {}, {}};
  }
  static Command Sleep(bool keep_displayed) {
    Command command{Kind::kSleep, {}, {}, {}, {}, {}};
    command.keep_displayed = keep_displayed;
    return command;
  }
  static Command Wake() { return {Kind::kWake, {}, {}, {}, {}, {}}; }
  static Command Dispose() { return {Kind::kDispose, {}, {}, {}, {}, {}}; }
};

class CommandQueue {
 public:
  void Push(Command command) {
    std::lock_guard lock(mutex_);
    if (command.kind == Command::Kind::kResize && !commands_.empty() &&
        commands_.back().kind == Command::Kind::kResize) {
      commands_.back() = std::move(command);
      return;
    }
    commands_.push_back(std::move(command));
  }

  std::deque<Command> TakeAll() {
    std::lock_guard lock(mutex_);
    return std::exchange(commands_, {});
  }

  bool DisposeQueued() {
    std::lock_guard lock(mutex_);
    for (const Command& command : commands_) {
      if (command.kind == Command::Kind::kDispose) return true;
    }
    return false;
  }

  void SetCamera(const Camera& camera, int64_t seq, int64_t set_at_ns = 0) {
    std::lock_guard lock(mutex_);
    camera_ = CameraUpdate{camera, seq, set_at_ns};
  }

  // Returns the camera set since the last call, or nothing if no camera was
  // set since then.
  std::optional<CameraUpdate> TakeCamera() {
    std::lock_guard lock(mutex_);
    return std::exchange(camera_, std::nullopt);
  }

  // Whether a command or a camera is queued.
  bool HasWork() {
    std::lock_guard lock(mutex_);
    return !commands_.empty() || camera_.has_value();
  }

 private:
  std::mutex mutex_;
  std::deque<Command> commands_;
  std::optional<CameraUpdate> camera_;
};

}  // namespace map_texture
