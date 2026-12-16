// The conversions and checks of the C ABI's arguments and results (design
// D312 of the extract-core-units change). Each function is pure.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <initializer_list>
#include <memory>
#include <optional>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "command_queue.h"
#include "map_texture_api.h"
#include "mln.h"
#include "overlay.h"

namespace map_texture {

// Headers for requests whose URL matches the glob `url`.
struct HttpHeaderRule {
  std::string url;
  // Names and values.
  std::vector<std::pair<std::string, std::string>> headers;
};

namespace abi {

// Copies and validates the rules of map_texture_create(). On failure, `error`
// names the header without its value.
inline bool ReadHeaderRules(const char* const* strings, const int32_t* counts,
                     int32_t rule_count,
                     std::vector<HttpHeaderRule>* rules,
                     std::string* error) {
  if (rule_count < 0) {
    *error = "rule_count is negative";
    return false;
  }
  if (rule_count > 0 && (strings == nullptr || counts == nullptr)) {
    *error = "header rules are null";
    return false;
  }
  size_t next = 0;
  for (int32_t i = 0; i < rule_count; ++i) {
    if (counts[i] < 0) {
      *error = "a header count is negative";
      return false;
    }
    HttpHeaderRule rule;
    const char* url = strings[next++];
    if (url == nullptr) {
      *error = "a rule URL is null";
      return false;
    }
    rule.url = url;
    for (int32_t j = 0; j < counts[i]; ++j) {
      const char* name = strings[next++];
      const char* value = strings[next++];
      if (name == nullptr || value == nullptr) {
        *error = "a header name or value is null";
        return false;
      }
      // Dart's HttpHeaderRule has validated the name and the value.
      rule.headers.push_back({name, value});
    }
    rules->push_back(std::move(rule));
  }
  return true;
}

inline bool Finite(std::initializer_list<double> values) {
  for (double value : values) {
    if (!std::isfinite(value)) return false;
  }
  return true;
}

// Whether `mode` is an mln_camera_update_mode.
inline bool ValidMode(int32_t mode) {
  return mode >= static_cast<int32_t>(MLN_CAMERA_UPDATE_MODE_JUMP) &&
         mode <= static_cast<int32_t>(MLN_CAMERA_UPDATE_MODE_FLY);
}

inline bool ValidDuration(double duration_ms) {
  return std::isfinite(duration_ms);
}

// The terrain drape memory limit of map_texture_create(): nothing for a
// negative value.
inline std::optional<uint64_t> DrapeMemoryLimitOf(int64_t limit) {
  if (limit < 0) return std::nullopt;
  return static_cast<uint64_t>(limit);
}

// The camera of `camera`, or nothing for a value that isn't finite or a field
// that isn't a MAP_TEXTURE_CAMERA_* bit.
inline std::optional<Camera> CameraOf(const map_texture_camera& camera) {
  constexpr int32_t kFields =
      MAP_TEXTURE_CAMERA_CENTER | MAP_TEXTURE_CAMERA_ZOOM |
      MAP_TEXTURE_CAMERA_BEARING | MAP_TEXTURE_CAMERA_PITCH |
      MAP_TEXTURE_CAMERA_CENTER_ALTITUDE | MAP_TEXTURE_CAMERA_FOCUS |
      MAP_TEXTURE_CAMERA_ROLL | MAP_TEXTURE_CAMERA_FIELD_OF_VIEW;
  if ((camera.fields & ~kFields) != 0 ||
      !Finite({camera.latitude, camera.longitude, camera.center_altitude,
               camera.focus_x, camera.focus_y, camera.zoom, camera.bearing,
               camera.pitch, camera.roll, camera.field_of_view})) {
    return std::nullopt;
  }
  return Camera{camera.latitude,
                camera.longitude,
                camera.zoom,
                camera.bearing,
                camera.pitch,
                camera.center_altitude,
                {camera.focus_x, camera.focus_y},
                camera.roll,
                camera.field_of_view};
}

// The limits of `limits`, or nothing for values that aren't finite or ranges
// whose minimum is above their maximum.
inline std::optional<CameraLimits> LimitsOf(
    const map_texture_limits& limits) {
  if (!Finite({limits.min_zoom, limits.max_zoom, limits.min_pitch,
               limits.max_pitch, limits.south, limits.west, limits.north,
               limits.east}) ||
      limits.min_zoom > limits.max_zoom || limits.min_pitch > limits.max_pitch ||
      (limits.has_bounds != 0 && limits.south > limits.north)) {
    return std::nullopt;
  }
  return CameraLimits{limits.min_zoom,  limits.max_zoom,
                                   limits.min_pitch, limits.max_pitch,
                                   limits.has_bounds != 0, limits.south,
                                   limits.west,      limits.north,
                                   limits.east};
}

// The base momentum and detents of a map: the FFI's, as
// mln_map_get_snapshot() reads them after the map's creation.
struct CameraMotion {
  mln_camera_momentum momentum{};
  mln_camera_detents detents{};
};

inline mln_axis_momentum AxisMomentumOf(
    mln_axis_momentum base, const map_texture_gesture_options& options) {
  if (options.glides == 0) return mln_axis_momentum{};
  if (options.half_life_ms > 0 && base.model == MLN_MOMENTUM_MODEL_FRICTION) {
    base.data.friction.half_life_ms = options.half_life_ms;
  }
  return base;
}

// The map options that set the momentum and the detents of `options` on the
// map's `base` (designs D561 and D562 of the adopt-ffi-0-202612-5 change).
// The notches keep the FFI's, so that haptic feedback doesn't depend on the
// snap to north.
inline mln_map_options MotionOptionsOf(
    const CameraMotion& base, const map_texture_gesture_options& options) {
  mln_map_options out{};
  out.size = sizeof(out);
  out.fields = MLN_MAP_OPTION_MOMENTUM | MLN_MAP_OPTION_DETENTS;
  out.momentum.pan = AxisMomentumOf(base.momentum.pan, options);
  out.momentum.zoom = AxisMomentumOf(base.momentum.zoom, options);
  out.momentum.bearing = AxisMomentumOf(base.momentum.bearing, options);
  out.momentum.pitch = AxisMomentumOf(base.momentum.pitch, options);
  out.detents = base.detents;
  if (options.snap_to_north == 0) out.detents.bearing = {};
  return out;
}

// Whether the FFI can take `options`: a half-life that is finite and not
// negative.
inline bool ValidGestureOptions(const map_texture_gesture_options& options) {
  return std::isfinite(options.half_life_ms) && options.half_life_ms >= 0;
}

// A zoom of 0 leaves the tap to Dart; the recognizer still reports it.
inline mln_gesture_tap_zoom_options TapZoom(double zoom_levels) {
  mln_gesture_tap_zoom_options tap{};
  tap.fields =
      MLN_GESTURE_TAP_ZOOM_OPTION_ENABLED | MLN_GESTURE_TAP_ZOOM_OPTION_ZOOM_LEVELS;
  tap.enabled = zoom_levels != 0;
  tap.zoom_levels = zoom_levels;
  return tap;
}

// The FFI's options for `options` (designs D240 and D285).
inline mln_gesture_options GestureOptionsOf(
    const map_texture_gesture_options& options) {
  mln_gesture_options out{};
  out.size = sizeof(out);
  mln_gesture_axes& axes = out.axes;
  axes.fields = MLN_GESTURE_AXES_PAN | MLN_GESTURE_AXES_ZOOM |
                MLN_GESTURE_AXES_BEARING | MLN_GESTURE_AXES_PITCH;
  axes.pan = options.pan != 0;
  axes.zoom = options.zoom != 0;
  axes.bearing = options.rotate != 0;
  axes.pitch = options.pitch != 0;
  out.gestures.double_tap = TapZoom(options.double_tap_zoom);
  out.gestures.two_finger_tap = TapZoom(options.two_finger_tap_zoom);
  return out;
}

inline mln_gesture_input GestureInputOf(const map_texture_gesture_input& input) {
  mln_gesture_input out{};
  out.size = sizeof(out);
  out.type = static_cast<mln_gesture_input_type>(input.type);
  mln_screen_point position{input.x, input.y};
  uint32_t id = static_cast<uint32_t>(input.pointer_id);
  switch (out.type) {
    case MLN_GESTURE_INPUT_POINTER_DOWN:
      out.data.pointer_down = {
          id, static_cast<mln_pointer_kind>(input.pointer_kind), position,
          static_cast<mln_gesture_drag_action>(input.drag_action),
          static_cast<mln_gesture_pointer_flags>(input.flags)};
      break;
    case MLN_GESTURE_INPUT_POINTER_MOVE:
      out.data.pointer_move = {id, position};
      break;
    case MLN_GESTURE_INPUT_POINTER_UP:
      out.data.pointer_up = {id, position};
      break;
    case MLN_GESTURE_INPUT_POINTER_CANCEL:
      out.data.pointer_cancel = {id, position};
      break;
    case MLN_GESTURE_INPUT_MODES:
      out.data.modes = static_cast<mln_gesture_modes>(input.modes);
      break;
    case MLN_GESTURE_INPUT_DELTA:
      out.data.delta = {input.has_anchor != 0,
                        position,
                        input.discrete != 0,
                        {input.pan_x, input.pan_y},
                        input.zoom,
                        input.bearing,
                        input.pitch};
      break;
    case MLN_GESTURE_INPUT_DELTA_END:
      out.data.delta_end = {};
      break;
    case MLN_GESTURE_INPUT_DELTA_CANCEL:
    // The plugin never presses with MLN_GESTURE_DRAG_DEFER, so it has no
    // decision to send.
    case MLN_GESTURE_INPUT_DRAG_DECISION:
    // The plugin waits for the double-tap interval to confirm a tap.
    case MLN_GESTURE_INPUT_CONFIRM_TAP:
    // MapTexture::GestureTick() makes the ticks.
    case MLN_GESTURE_INPUT_TICK:
      break;
  }
  return out;
}

// Whether `message`, of an MLN_RUNTIME_EVENT_MAP_RENDER_ERROR, says that a
// window didn't take a frame. A resize on Android closes the window that the
// session may still draw a frame for, and the next frame goes to its
// replacement.
inline bool IsFailedSwap(std::string_view message) {
  return message.starts_with("eglSwapBuffers() failed");
}

inline void GestureResultOf(const mln_gesture_result& result,
                     map_texture_gesture_result* out) {
  *out = {};
  out->handled = result.handled ? 1 : 0;
  out->next_tick = static_cast<int32_t>(result.next_tick);
  out->next_tick_ms = result.next_tick_ms;
  out->box_zoom_active = result.box_zoom_active ? 1 : 0;
  out->box_min_x = result.box_zoom.min.x;
  out->box_min_y = result.box_zoom.min.y;
  out->box_max_x = result.box_zoom.max.x;
  out->box_max_y = result.box_zoom.max.y;
  size_t count = std::min<size_t>(result.event_count, 4);
  out->event_count = static_cast<int32_t>(count);
  for (size_t i = 0; i < count; ++i) {
    const mln_gesture_event& event = result.events[i];
    map_texture_gesture_event& flat = out->events[i];
    flat.type = static_cast<int32_t>(event.type);
    // Every event is a tap of some kind: the plugin never defers a drag.
    flat.pointer_id = static_cast<int32_t>(event.data.tap.id);
    flat.x = event.data.tap.position.x;
    flat.y = event.data.tap.position.y;
  }
}

// The command of map_texture_fit_bounds(), or nothing for invalid arguments.
inline std::optional<CameraCommand> FitCommandOf(int64_t request_id,
                                                 int32_t mode,
                                                 const map_texture_fit& fit,
                                                 double duration_ms) {
  if (!ValidMode(mode) || !ValidDuration(duration_ms) ||
      (fit.fields & ~(MAP_TEXTURE_FIT_PADDING | MAP_TEXTURE_FIT_BEARING |
                      MAP_TEXTURE_FIT_PITCH)) != 0 ||
      !Finite({fit.south, fit.west, fit.north, fit.east, fit.padding_top,
               fit.padding_left, fit.padding_bottom, fit.padding_right,
               fit.bearing, fit.pitch}) ||
      fit.south > fit.north) {
    return std::nullopt;
  }
  CameraCommand command;
  command.type = CameraCommand::Type::kFit;
  command.request_id = request_id;
  command.mode = static_cast<uint32_t>(mode);
  command.fields =
      ((fit.fields & MAP_TEXTURE_FIT_BEARING) != 0
           ? MLN_CAMERA_FIT_OPTION_BEARING
           : 0) |
      ((fit.fields & MAP_TEXTURE_FIT_PITCH) != 0 ? MLN_CAMERA_FIT_OPTION_PITCH
                                                  : 0);
  if ((fit.fields & MAP_TEXTURE_FIT_PADDING) != 0) {
    command.fit_padding = {fit.padding_top, fit.padding_left,
                           fit.padding_bottom, fit.padding_right};
  }
  command.camera.bearing = fit.bearing;
  command.camera.pitch = fit.pitch;
  command.duration_ms = duration_ms;
  command.south = fit.south;
  command.west = fit.west;
  command.north = fit.north;
  command.east = fit.east;
  return command;
}

// The margin and the focus of a fit with `padding` in a map of `width` by
// `height` logical pixels: the area fits in the map less the padding,
// centered in what remains (design D560 of the adopt-ffi-0-202612-5 change).
// Without a size, the fit has no focus, and the FFI keeps the map's.
inline void FitPlacementOf(const EdgeInsets& padding, double width,
                           double height, mln_camera_fit_options* fit) {
  fit->fields |= MLN_CAMERA_FIT_OPTION_MARGIN;
  fit->margin = {padding.top, padding.left, padding.bottom, padding.right};
  if (!(width > 0) || !(height > 0)) return;
  fit->fields |= MLN_CAMERA_FIT_OPTION_FOCUS;
  fit->focus = {(padding.left + (width - padding.left - padding.right) / 2) /
                    width,
                (padding.top + (height - padding.top - padding.bottom) / 2) /
                    height};
}

// The layers and placement of map_texture_overlay_set_layers().
struct OverlayLayers {
  std::vector<OverlayLayerSpec> layers;
  Placement placement;
};

// The layers of map_texture_overlay_set_layers(), or nothing for invalid
// arguments: a placement kind that isn't a PlacementKind, a missing below
// layer ID, text that isn't an array of objects, a layer without an `id`
// member that is a non-empty string, two layers with the same ID, or a
// `source` member that isn't a string.
inline std::optional<OverlayLayers> OverlayLayersOf(const char* layers_json,
                                                    int32_t placement_kind,
                                                    const char* below_layer_id) {
  if (layers_json == nullptr || placement_kind < 0 ||
      placement_kind > kLastPlacementKind) {
    return std::nullopt;
  }
  OverlayLayers out;
  out.placement.kind = static_cast<PlacementKind>(placement_kind);
  if (out.placement.kind == PlacementKind::kBelowLayer) {
    if (below_layer_id == nullptr || below_layer_id[0] == '\0') {
      return std::nullopt;
    }
    out.placement.below_layer_id = below_layer_id;
  }
  auto layers = SplitJsonObjectArray(layers_json);
  if (!layers) return std::nullopt;
  for (std::string& layer : *layers) {
    auto members = JsonObjectMembers(layer);
    if (!members) return std::nullopt;
    OverlayLayerSpec spec;
    bool has_id = false;
    for (const auto& [key, value] : *members) {
      auto name = JsonStringValue(key);
      if (name == "id" || name == "source") {
        auto text = JsonStringValue(value);
        if (!text) return std::nullopt;
        (name == "id" ? spec.id : spec.source) = std::move(*text);
        has_id = has_id || name == "id";
      }
    }
    if (!has_id || spec.id.empty()) return std::nullopt;
    for (const OverlayLayerSpec& other : out.layers) {
      if (other.id == spec.id) return std::nullopt;
    }
    spec.json = std::move(layer);
    out.layers.push_back(std::move(spec));
  }
  return out;
}

// The properties of map_texture_overlay_set_layer_properties() as names and
// JSON values, or nothing when `properties_json` isn't a JSON object.
inline std::optional<std::vector<std::pair<std::string, std::string>>>
OverlayLayerPropertiesOf(const char* properties_json) {
  if (properties_json == nullptr) return std::nullopt;
  auto members = JsonObjectMembers(properties_json);
  if (!members) return std::nullopt;
  for (auto& [key, value] : *members) {
    auto name = JsonStringValue(key);
    if (!name || name->empty()) return std::nullopt;
    key = std::move(*name);
  }
  return members;
}

// Why the arguments of map_texture_overlay_set_source() are invalid, or null.
inline const char* InvalidOverlaySource(const char* source_id, int32_t kind,
                                        const char* source_json,
                                        const uint8_t* geojson, int64_t length) {
  if (source_id == nullptr || source_id[0] == '\0') {
    return "the source ID is empty";
  }
  if (kind < 0 || kind > kLastSourceKind) return "unknown source kind";
  if (source_json == nullptr || source_json[0] == '\0') {
    return "the source JSON is empty";
  }
  if (geojson == nullptr) return length == 0 ? nullptr : "the GeoJSON is null";
  if (static_cast<SourceKind>(kind) != SourceKind::kGeoJson) {
    return "only a GeoJSON source takes data";
  }
  return length > 0 ? nullptr : "the GeoJSON is empty";
}

// The image of map_texture_overlay_set_image(), with a copy of its pixels, or
// nothing for invalid arguments: a size that isn't positive, a number of
// bytes other than width * height * 4, or a pixel ratio that isn't positive
// and finite.
inline std::optional<OverlayImage> OverlayImageOf(const uint8_t* pixels,
                                                  int64_t length, int32_t width,
                                                  int32_t height,
                                                  double pixel_ratio,
                                                  int32_t sdf) {
  if (pixels == nullptr || width <= 0 || height <= 0 ||
      length != static_cast<int64_t>(width) * height * 4 ||
      !(pixel_ratio > 0) || !std::isfinite(pixel_ratio)) {
    return std::nullopt;
  }
  OverlayImage image;
  image.pixels = std::make_shared<const std::string>(
      reinterpret_cast<const char*>(pixels), static_cast<size_t>(length));
  image.width = width;
  image.height = height;
  image.pixel_ratio = static_cast<float>(pixel_ratio);
  image.sdf = sdf != 0;
  return image;
}

}  // namespace abi
}  // namespace map_texture
