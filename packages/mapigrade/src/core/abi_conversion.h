// The conversions and checks of the C ABI's arguments and results (design
// D312 of the extract-core-units change). Each function is pure.
#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <initializer_list>
#include <optional>
#include <string>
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
      // The runtime validates the headers when the map thread registers the
      // rules, and map creation fails with its diagnostic.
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

// The camera of `camera`, or nothing for a value that isn't finite or a field
// that isn't a MAP_TEXTURE_CAMERA_* bit.
inline std::optional<Camera> CameraOf(const map_texture_camera& camera) {
  constexpr int32_t kFields =
      MAP_TEXTURE_CAMERA_CENTER | MAP_TEXTURE_CAMERA_ZOOM |
      MAP_TEXTURE_CAMERA_BEARING | MAP_TEXTURE_CAMERA_PITCH |
      MAP_TEXTURE_CAMERA_CENTER_ALTITUDE | MAP_TEXTURE_CAMERA_PADDING |
      MAP_TEXTURE_CAMERA_ROLL | MAP_TEXTURE_CAMERA_FIELD_OF_VIEW;
  if ((camera.fields & ~kFields) != 0 ||
      !Finite({camera.latitude, camera.longitude, camera.center_altitude,
               camera.padding_top, camera.padding_left, camera.padding_bottom,
               camera.padding_right, camera.zoom, camera.bearing, camera.pitch,
               camera.roll, camera.field_of_view})) {
    return std::nullopt;
  }
  return Camera{camera.latitude,
                             camera.longitude,
                             camera.zoom,
                             camera.bearing,
                             camera.pitch,
                             camera.center_altitude,
                             {camera.padding_top, camera.padding_left,
                              camera.padding_bottom, camera.padding_right},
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

inline mln_momentum_decay Decay(const map_texture_gesture_options& options) {
  mln_momentum_decay decay{};
  decay.fields = MLN_MOMENTUM_DECAY_MODEL;
  decay.model = static_cast<mln_momentum_decay_model>(options.momentum_model);
  if (decay.model == MLN_MOMENTUM_DECAY_MODEL_FRICTION) {
    decay.fields |= MLN_MOMENTUM_DECAY_HALF_LIFE_MS;
    decay.half_life_ms = options.half_life_ms;
  }
  return decay;
}

inline mln_gesture_axis_options Axis(bool enabled,
                              const map_texture_gesture_options& options) {
  mln_gesture_axis_options axis{};
  axis.fields = MLN_GESTURE_AXIS_OPTION_ENABLED |
                MLN_GESTURE_AXIS_OPTION_GLIDES |
                MLN_GESTURE_AXIS_OPTION_MOMENTUM;
  axis.enabled = enabled;
  axis.glides = options.glides != 0;
  axis.momentum = Decay(options);
  return axis;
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
  axes.pan.fields = MLN_GESTURE_PAN_OPTION_ENABLED |
                    MLN_GESTURE_PAN_OPTION_GLIDES |
                    MLN_GESTURE_PAN_OPTION_MOMENTUM;
  axes.pan.enabled = options.pan != 0;
  axes.pan.glides = options.glides != 0;
  axes.pan.momentum = Decay(options);
  axes.zoom = Axis(options.zoom != 0, options);
  axes.bearing = Axis(options.rotate != 0, options);
  axes.bearing.fields |= MLN_GESTURE_AXIS_OPTION_SNAPS;
  axes.bearing.snaps = options.snap_to_north != 0;
  axes.pitch = Axis(options.pitch != 0, options);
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
      break;
  }
  return out;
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
    if (event.type == MLN_GESTURE_EVENT_NOTCH) {
      flat.axis = static_cast<int32_t>(event.data.notch.axis);
      flat.kind = static_cast<int32_t>(event.data.notch.kind);
      flat.value = event.data.notch.value;
    } else {
      // Every other event is a tap of some kind.
      flat.pointer_id = static_cast<int32_t>(event.data.tap.id);
      flat.x = event.data.tap.position.x;
      flat.y = event.data.tap.position.y;
    }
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
      ((fit.fields & MAP_TEXTURE_FIT_PADDING) != 0
           ? MLN_CAMERA_FIT_OPTION_PADDING
           : 0) |
      ((fit.fields & MAP_TEXTURE_FIT_BEARING) != 0
           ? MLN_CAMERA_FIT_OPTION_BEARING
           : 0) |
      ((fit.fields & MAP_TEXTURE_FIT_PITCH) != 0 ? MLN_CAMERA_FIT_OPTION_PITCH
                                                  : 0);
  command.camera.padding = {fit.padding_top, fit.padding_left,
                            fit.padding_bottom, fit.padding_right};
  command.camera.bearing = fit.bearing;
  command.camera.pitch = fit.pitch;
  command.duration_ms = duration_ms;
  command.south = fit.south;
  command.west = fit.west;
  command.north = fit.north;
  command.east = fit.east;
  return command;
}

// The layers of map_texture_overlay_set_layers(): each layer's JSON object,
// the indexes of the sources they name in order of first use, and the
// placement.
struct OverlayLayers {
  std::vector<std::string> layers;
  std::vector<int32_t> sources;
  Placement placement;
};

// The layers of map_texture_overlay_set_layers(), or nothing for invalid
// arguments: a placement kind that isn't a PlacementKind, a missing below
// layer ID, text that isn't an array of objects, a layer whose ID isn't the
// overlay's layer ID at its index, or a layer whose source isn't one of the
// overlay's sources.
inline std::optional<OverlayLayers> OverlayLayersOf(int64_t overlay_id,
                                                    const char* layers_json,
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
  for (size_t i = 0; i < layers->size(); ++i) {
    auto id = JsonStringMember((*layers)[i], "id");
    if (!id || *id != OverlayLayerId(overlay_id, i)) return std::nullopt;
    auto source = JsonStringMember((*layers)[i], "source");
    auto index = source ? OverlaySourceIndex(overlay_id, *source) : std::nullopt;
    if (!index) return std::nullopt;
    if (std::find(out.sources.begin(), out.sources.end(), *index) ==
        out.sources.end()) {
      out.sources.push_back(*index);
    }
  }
  out.layers = std::move(*layers);
  return out;
}

}  // namespace abi
}  // namespace map_texture
