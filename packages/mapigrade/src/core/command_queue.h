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

// A camera with the fields of mln_camera (design D247). A map whose camera
// Dart owns sets only the center, zoom and bearing.
struct Camera {
  double latitude = 0;
  double longitude = 0;
  double zoom = 0;
  double bearing = 0;
  double pitch = 0;
  double center_altitude = 0;
  EdgeInsets padding = {};
  double roll = 0;
  double field_of_view = 0;

  bool operator==(const Camera&) const = default;
};

// The limits of a map that owns its camera; mln_bound_options.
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
  // `camera.padding`, `camera.bearing` and `camera.pitch`.
  uint32_t fields = 0;
  Camera camera;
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

// An overlay command (design D198): the overlay; for kOverlaySetSource and
// kOverlayRemoveSource the source's index, and for the former its options and
// GeoJSON text; for kOverlaySetLayers its style layers as JSON objects, the
// indexes of the sources they name, placement and order key.
struct OverlayCommand {
  int64_t id = 0;
  int32_t source_index = 0;
  int32_t source_options = 0;
  GeoJsonText data;
  std::vector<std::string> layers;
  std::vector<int32_t> layer_sources;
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
  static Command OverlaySetSource(int64_t id, int32_t source_index,
                                  int32_t source_options,
                                  GeoJsonText data) {
    return {Kind::kOverlaySetSource, {}, {}, {}, {},
            {id, source_index, source_options, std::move(data), {}, {}, {}, {}}};
  }
  static Command OverlayRemoveSource(int64_t id, int32_t source_index) {
    return {Kind::kOverlayRemoveSource, {}, {}, {}, {},
            {id, source_index, 0, nullptr, {}, {}, {}, {}}};
  }
  static Command OverlaySetLayers(int64_t id, std::vector<std::string> layers,
                                  std::vector<int32_t> layer_sources,
                                  Placement placement, OrderKey order) {
    return {Kind::kOverlaySetLayers, {}, {}, {}, {},
            {id, 0, 0, nullptr, std::move(layers), std::move(layer_sources),
             std::move(placement), order}};
  }
  static Command OverlayRemove(int64_t id) {
    return {Kind::kOverlayRemove, {}, {}, {}, {}, {id, 0, 0, nullptr, {}, {}, {}, {}}};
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
