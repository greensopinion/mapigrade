#include "map_texture_api.h"

#include <cmath>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <string>
#include <unordered_map>
#include <vector>

#include "abi_conversion.h"
#include "map_texture.h"

namespace {

std::optional<std::string> Optional(const char* text) {
  if (text == nullptr) return std::nullopt;
  return std::string(text);
}

using map_texture::MapTexture;
using map_texture::SleepKind;
using map_texture::abi::CameraOf;
using map_texture::abi::GestureInputOf;
using map_texture::abi::GestureOptionsOf;
using map_texture::abi::GestureResultOf;
using map_texture::abi::LimitsOf;
using map_texture::abi::ReadHeaderRules;
using map_texture::abi::ValidDuration;
using map_texture::abi::ValidMode;

// Live maps by handle. A disposed handle is removed, so later calls with it
// find nothing and return MAP_TEXTURE_ERROR_DISPOSED.
std::mutex registry_mutex;
std::unordered_map<int64_t, std::shared_ptr<MapTexture>>& Registry() {
  static auto* registry =
      new std::unordered_map<int64_t, std::shared_ptr<MapTexture>>();
  return *registry;
}
int64_t next_handle = 1;
// Guarded by registry_mutex.
bool all_paused = false;
// Whether all maps sleep, and the engines whose maps sleep (design D290 of the
// sleep-maps-when-hidden change); guarded by registry_mutex.
bool all_asleep = false;
std::set<int64_t>& AsleepEngines() {
  static auto* engines = new std::set<int64_t>();
  return *engines;
}
// The maps that Dart reports hidden in their application (design D297 of the
// light-sleep-when-covered change); guarded by registry_mutex.
std::set<int64_t>& HiddenMaps() {
  static auto* maps = new std::set<int64_t>();
  return *maps;
}
SleepKind SleepKindLocked(int64_t handle, int64_t engine) {
  if (all_asleep || AsleepEngines().count(engine) > 0) {
    return SleepKind::kKeepNothing;
  }
  if (HiddenMaps().count(handle) > 0) return SleepKind::kKeepDisplayed;
  return SleepKind::kAwake;
}

// Applies the sleep state to every live map. The calls run outside the lock,
// because a target's WillSleep() can wait for the map thread.
void ApplySleepStates() {
  std::vector<std::pair<std::shared_ptr<MapTexture>, SleepKind>> maps;
  {
    std::lock_guard lock(registry_mutex);
    for (auto& [handle, texture] : Registry()) {
      maps.emplace_back(texture, SleepKindLocked(handle, texture->engine()));
    }
  }
  for (auto& [texture, kind] : maps) texture->SetSleep(kind);
}
// The maximum size in bytes of the tile cache for maps created next, or -1 if
// Dart hasn't set one; guarded by registry_mutex.
int64_t maximum_cache_size = -1;

int32_t StatusCode(mln_status status) {
  if (status == MLN_STATUS_OK) return MAP_TEXTURE_OK;
  return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
}

std::shared_ptr<MapTexture> Find(int64_t handle) {
  std::lock_guard lock(registry_mutex);
  auto it = Registry().find(handle);
  return it == Registry().end() ? nullptr : it->second;
}

}  // namespace

namespace map_texture {

void SetAllPaused(bool paused) {
  std::lock_guard lock(registry_mutex);
  all_paused = paused;
  for (auto& [handle, texture] : Registry()) texture->SetPaused(paused);
}

void SetAllAsleep(bool asleep) {
  {
    std::lock_guard lock(registry_mutex);
    all_asleep = asleep;
  }
  ApplySleepStates();
}

void SetEngineAsleep(int64_t engine, bool asleep) {
  {
    std::lock_guard lock(registry_mutex);
    if (asleep) {
      AsleepEngines().insert(engine);
    } else {
      AsleepEngines().erase(engine);
    }
  }
  ApplySleepStates();
}

void ReduceAllMemoryUse() {
  std::lock_guard lock(registry_mutex);
  for (auto& [handle, texture] : Registry()) texture->ReduceMemoryUse();
}

void DisposeEngineMaps(int64_t engine) {
  std::vector<std::shared_ptr<MapTexture>> textures;
  {
    std::lock_guard lock(registry_mutex);
    AsleepEngines().erase(engine);
    for (auto it = Registry().begin(); it != Registry().end();) {
      if (it->second->engine() == engine) {
        HiddenMaps().erase(it->first);
        textures.push_back(std::move(it->second));
        it = Registry().erase(it);
      } else {
        ++it;
      }
    }
  }
  // Outside the lock, as in map_texture_dispose().
  for (auto& texture : textures) texture->Dispose();
  // The textures are unregistered while the engine is attached, including
  // those of maps that Dart disposed before.
  FinishReleases(
      [engine](const MapTexture& texture) { return texture.engine() == engine; });
}

}  // namespace map_texture

extern "C" {

int64_t map_texture_create(int64_t engine, double pixel_ratio,
                           int32_t copy_free,
                           map_texture_event_callback callback,
                           const char* const* header_strings,
                           const int32_t* header_counts, int32_t rule_count,
                           const map_texture_camera* initial_camera,
                           const map_texture_limits* limits,
                           char** out_error) {
  if (out_error != nullptr) *out_error = nullptr;
  auto fail = [out_error](int64_t error, const std::string& message) {
    if (out_error != nullptr) *out_error = strdup(message.c_str());
    return error;
  };
  if (callback == nullptr) {
    return fail(MAP_TEXTURE_ERROR_INVALID_ARGUMENT, "callback is null");
  }
  std::vector<map_texture::HttpHeaderRule> rules;
  std::string error;
  if (!ReadHeaderRules(header_strings, header_counts, rule_count, &rules,
                       &error)) {
    return fail(MAP_TEXTURE_ERROR_INVALID_ARGUMENT, error);
  }
  std::optional<map_texture::OwnedCamera> owned;
  if (initial_camera != nullptr) {
    auto camera = CameraOf(*initial_camera);
    auto camera_limits =
        limits != nullptr ? LimitsOf(*limits) : std::nullopt;
    if (!camera) {
      return fail(MAP_TEXTURE_ERROR_INVALID_ARGUMENT, "invalid initial camera");
    }
    if (!camera_limits) {
      return fail(MAP_TEXTURE_ERROR_INVALID_ARGUMENT, "invalid camera limits");
    }
    owned = map_texture::OwnedCamera{
        *camera, static_cast<uint32_t>(initial_camera->fields), *camera_limits};
  }
  int64_t handle;
  std::optional<uint64_t> cache_size;
  {
    std::lock_guard lock(registry_mutex);
    handle = next_handle++;
    if (maximum_cache_size >= 0) cache_size = maximum_cache_size;
  }
  auto texture = MapTexture::Create(handle, engine, pixel_ratio, copy_free != 0,
                                    cache_size, std::move(rules), callback,
                                    &error, owned);
  if (!texture) return fail(MAP_TEXTURE_ERROR_CREATE_FAILED, error);
  std::lock_guard lock(registry_mutex);
  // The map can't have rendered yet: its render session is attached by the
  // first resize, which needs the handle returned here.
  if (all_paused) texture->SetPaused(true);
  texture->SetSleep(SleepKindLocked(handle, engine));
  Registry()[handle] = std::move(texture);
  return handle;
}

void map_texture_string_free(char* string) { std::free(string); }

int32_t map_texture_set_maximum_cache_size(int64_t bytes) {
  if (bytes < 0) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  std::lock_guard lock(registry_mutex);
  maximum_cache_size = bytes;
  return MAP_TEXTURE_OK;
}

int32_t map_texture_texture_ids(int64_t handle, int64_t* out_ids,
                                int32_t capacity) {
  if (capacity < 0 || (capacity > 0 && out_ids == nullptr)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  int32_t count = texture->slot_count();
  for (int32_t i = 0; i < count && i < capacity; ++i) {
    out_ids[i] = texture->texture_id(i);
  }
  return count;
}

int32_t map_texture_select_newest(int64_t handle, map_texture_frame* out) {
  if (out == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  int slot = -1;
  map_texture::FrameInfo info;
  if (!texture->SelectNewest(&slot, &info)) return MAP_TEXTURE_NOT_SELECTED;
  out->frame_id = static_cast<int64_t>(info.frame_id);
  out->slot = slot;
  out->seq = info.seq;
  out->latitude = info.camera.latitude;
  out->longitude = info.camera.longitude;
  out->zoom = info.camera.zoom;
  out->bearing = info.camera.bearing;
  out->physical_width = static_cast<int32_t>(info.physical_width);
  out->physical_height = static_cast<int32_t>(info.physical_height);
  out->scale_factor = info.scale_factor;
  map_texture::FillFrameView(info, &out->view);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_load_style_url(int64_t handle, const char* url) {
  if (url == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->LoadStyleUrl(url);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_load_style_json(int64_t handle, const char* json) {
  if (json == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->LoadStyleJson(json);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_set_camera(int64_t handle, double latitude,
                               double longitude, double zoom, double bearing,
                               int64_t seq) {
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  if (texture->owns_camera()) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  texture->SetCamera({latitude, longitude, zoom, bearing}, seq);
  return MAP_TEXTURE_OK;
}

namespace {

// Submits `command` to the map `handle` if it owns its camera.
int32_t SubmitCameraCommand(int64_t handle,
                            const map_texture::CameraCommand& command) {
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  if (!texture->owns_camera()) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  texture->SubmitCameraCommand(command);
  return MAP_TEXTURE_OK;
}

}  // namespace

int32_t map_texture_camera_command(int64_t handle, int64_t request_id,
                                   int32_t mode,
                                   const map_texture_camera* camera,
                                   double duration_ms) {
  if (camera == nullptr || !ValidMode(mode) || !ValidDuration(duration_ms)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto target = CameraOf(*camera);
  if (!target) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  map_texture::CameraCommand command;
  command.type = map_texture::CameraCommand::Type::kUpdate;
  command.request_id = request_id;
  command.mode = static_cast<uint32_t>(mode);
  command.fields = static_cast<uint32_t>(camera->fields);
  command.camera = *target;
  command.duration_ms = duration_ms;
  return SubmitCameraCommand(handle, command);
}

int32_t map_texture_fit_bounds(int64_t handle, int64_t request_id, int32_t mode,
                               const map_texture_fit* fit, double duration_ms) {
  if (fit == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto command =
      map_texture::abi::FitCommandOf(request_id, mode, *fit, duration_ms);
  if (!command) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  return SubmitCameraCommand(handle, *command);
}

int32_t map_texture_cancel_transitions(int64_t handle) {
  map_texture::CameraCommand command;
  command.type = map_texture::CameraCommand::Type::kCancel;
  return SubmitCameraCommand(handle, command);
}

int32_t map_texture_set_limits(int64_t handle,
                               const map_texture_limits* limits) {
  auto camera_limits = limits != nullptr ? LimitsOf(*limits) : std::nullopt;
  if (!camera_limits) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  map_texture::CameraCommand command;
  command.type = map_texture::CameraCommand::Type::kLimits;
  command.limits = *camera_limits;
  return SubmitCameraCommand(handle, command);
}

int32_t map_texture_gesture_create(int64_t handle,
                                   const map_texture_gesture_options* options) {
  if (options == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  mln_gesture_options gesture_options = GestureOptionsOf(*options);
  return StatusCode(texture->GestureCreate(gesture_options, nullptr));
}

int32_t map_texture_gesture_set_options(
    int64_t handle, const map_texture_gesture_options* options) {
  if (options == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  mln_gesture_options gesture_options = GestureOptionsOf(*options);
  return StatusCode(texture->GestureSetOptions(gesture_options));
}

int32_t map_texture_gesture_handle(int64_t handle,
                                   const map_texture_gesture_input* input,
                                   double time_ms,
                                   map_texture_gesture_result* out_result) {
  if (input == nullptr || out_result == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  mln_gesture_result result{};
  result.size = sizeof(result);
  mln_status status =
      texture->GestureHandle(GestureInputOf(*input), time_ms, &result);
  if (status != MLN_STATUS_OK) return StatusCode(status);
  GestureResultOf(result, out_result);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_gesture_tick(int64_t handle, double time_ms,
                                 map_texture_gesture_result* out_result) {
  if (out_result == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  mln_gesture_result result{};
  result.size = sizeof(result);
  mln_status status = texture->GestureTick(time_ms, &result);
  if (status != MLN_STATUS_OK) return StatusCode(status);
  GestureResultOf(result, out_result);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_query_rendered_features(int64_t handle,
                                            int64_t request_id,
                                            const double* world_corners,
                                            const char* const* layer_ids,
                                            int32_t layer_id_count,
                                            const char* filter_json) {
  if (world_corners == nullptr || layer_id_count < 0 ||
      (layer_ids == nullptr && layer_id_count > 0)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  map_texture::RenderedQuery query;
  query.request_id = request_id;
  for (int i = 0; i < 4; ++i) {
    double x = world_corners[2 * i];
    double y = world_corners[2 * i + 1];
    if (!std::isfinite(x) || !std::isfinite(y)) {
      return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
    }
    query.corners[i] = {x, y};
  }
  if (layer_ids != nullptr) {
    std::vector<std::string> ids;
    for (int32_t i = 0; i < layer_id_count; ++i) {
      if (layer_ids[i] == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
      ids.emplace_back(layer_ids[i]);
    }
    query.layer_ids = std::move(ids);
  }
  if (filter_json != nullptr) query.filter = filter_json;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->QueryRenderedFeatures(std::move(query));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_set_feature_state(int64_t handle, const char* source_id,
                                      const char* source_layer_id,
                                      const char* feature_id,
                                      const char* state_json) {
  if (source_id == nullptr || source_id[0] == '\0' || feature_id == nullptr ||
      state_json == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->SetFeatureState(
      {source_id, Optional(source_layer_id), feature_id, std::nullopt},
      state_json);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_remove_feature_state(int64_t handle, const char* source_id,
                                         const char* source_layer_id,
                                         const char* feature_id,
                                         const char* key) {
  if (source_id == nullptr || source_id[0] == '\0' ||
      (key != nullptr && feature_id == nullptr)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->RemoveFeatureState({source_id, Optional(source_layer_id),
                               Optional(feature_id), Optional(key)});
  return MAP_TEXTURE_OK;
}

namespace {

// Whether a style call on `target` has the arguments it needs.
bool ValidStyleCall(int32_t target, const char* layer_id, const char* name) {
  switch (target) {
    case MAP_TEXTURE_STYLE_ROOT:
      return name != nullptr;
    case MAP_TEXTURE_STYLE_LAYER:
      return layer_id != nullptr && name != nullptr;
    case MAP_TEXTURE_STYLE_GLOBAL_STATE:
      return true;
    default:
      return false;
  }
}

}  // namespace

int32_t map_texture_style_set(int64_t handle, int64_t request_id,
                              int32_t target, const char* layer_id,
                              const char* name, const char* value_json) {
  if (!ValidStyleCall(target, layer_id, name) || name == nullptr ||
      value_json == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->StyleProperty(
      true, {request_id, target, layer_id == nullptr ? "" : layer_id, name,
             value_json});
  return MAP_TEXTURE_OK;
}

int32_t map_texture_style_get(int64_t handle, int64_t request_id,
                              int32_t target, const char* layer_id,
                              const char* name) {
  if (!ValidStyleCall(target, layer_id, name)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->StyleProperty(
      false, {request_id, target, layer_id == nullptr ? "" : layer_id,
              name == nullptr ? "" : name, ""});
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_set_source(int64_t handle, int64_t overlay_id,
                                       int32_t source_index,
                                       int32_t source_options,
                                       const uint8_t* geojson, int64_t length,
                                       char** out_error) {
  if (out_error != nullptr) *out_error = nullptr;
  const char* invalid = nullptr;
  if (source_index < 0) {
    invalid = "the source index is negative";
  } else if ((source_options & ~map_texture::kSourceOptionsMask) != 0) {
    invalid = "unknown source options";
  } else if (geojson == nullptr || length <= 0) {
    invalid = "the GeoJSON is empty";
  }
  if (invalid != nullptr) {
    if (out_error != nullptr) *out_error = strdup(invalid);
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlaySetSource(
      overlay_id, source_index, source_options,
      std::make_shared<const std::string>(reinterpret_cast<const char*>(geojson),
                                          static_cast<size_t>(length)));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_remove_source(int64_t handle, int64_t overlay_id,
                                          int32_t source_index) {
  if (source_index < 0) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayRemoveSource(overlay_id, source_index);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_set_layers(int64_t handle, int64_t overlay_id,
                                       const char* layers_json,
                                       int32_t placement_kind,
                                       const char* below_layer_id,
                                       int64_t order_child, int64_t order_seq) {
  auto layers = map_texture::abi::OverlayLayersOf(overlay_id, layers_json,
                                                  placement_kind, below_layer_id);
  if (!layers) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlaySetLayers(overlay_id, std::move(layers->layers),
                            std::move(layers->sources),
                            std::move(layers->placement),
                            {order_child, order_seq});
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_remove(int64_t handle, int64_t overlay_id) {
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayRemove(overlay_id);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_resize(int64_t handle, double logical_width,
                           double logical_height, double pixel_ratio) {
  if (!(logical_width > 0) || !(logical_height > 0) || !(pixel_ratio > 0)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->Resize({logical_width, logical_height, pixel_ratio});
  return MAP_TEXTURE_OK;
}

int32_t map_texture_set_display_refresh_rate(int64_t handle, double hz) {
  if (!(hz >= 0)) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->SetDisplayRefreshRate(hz);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_set_hidden(int64_t handle, int32_t hidden) {
  std::shared_ptr<MapTexture> texture;
  SleepKind kind;
  {
    std::lock_guard lock(registry_mutex);
    auto it = Registry().find(handle);
    if (it == Registry().end()) return MAP_TEXTURE_ERROR_DISPOSED;
    texture = it->second;
    if (hidden != 0) {
      HiddenMaps().insert(handle);
    } else {
      HiddenMaps().erase(handle);
    }
    kind = SleepKindLocked(handle, texture->engine());
  }
  texture->SetSleep(kind);
  return MAP_TEXTURE_OK;
}

int32_t map_texture_get_stats(int64_t handle, map_texture_stats* out_stats) {
  if (out_stats == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  *out_stats = texture->stats();
  return MAP_TEXTURE_OK;
}

int64_t map_texture_set_markers(int64_t handle, int64_t list,
                                const double* lat_lngs, int32_t count) {
  if (count < 0 || (count > 0 && lat_lngs == nullptr)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  return texture->ground().SetMarkers(list, lat_lngs, count);
}

int32_t map_texture_marker_positions(int64_t handle, int64_t frame_id,
                                     int64_t list, double* out,
                                     int32_t capacity, int32_t* out_count,
                                     int64_t* out_version) {
  if (out_count == nullptr || out_version == nullptr ||
      (capacity > 0 && out == nullptr) || frame_id <= 0) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  int count = 0;
  int64_t version = 0;
  if (!texture->ground().MarkerPositions(static_cast<uint64_t>(frame_id), list,
                                         out, capacity, &count, &version)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  *out_count = count;
  *out_version = version;
  return MAP_TEXTURE_OK;
}

int32_t map_texture_frame_project(int64_t handle, int64_t frame_id,
                                  double latitude, double longitude,
                                  double* out_x, double* out_y,
                                  double* out_elevation) {
  if (out_x == nullptr || out_y == nullptr || out_elevation == nullptr ||
      frame_id <= 0) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  map_texture::GroundPoint point;
  if (!texture->ground().Project(static_cast<uint64_t>(frame_id), latitude,
                                 longitude, &point)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  *out_x = point.x;
  *out_y = point.y;
  *out_elevation = point.elevation;
  return MAP_TEXTURE_OK;
}

int32_t map_texture_frame_unproject(int64_t handle, int64_t frame_id, double x,
                                    double y, double* out_latitude,
                                    double* out_longitude) {
  if (out_latitude == nullptr || out_longitude == nullptr || frame_id <= 0) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  if (!texture->ground().Unproject(static_cast<uint64_t>(frame_id), x, y,
                                   out_latitude, out_longitude)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  return MAP_TEXTURE_OK;
}

int32_t map_texture_project_for_testing(int64_t handle, double latitude,
                                        double longitude, double* out_x,
                                        double* out_y) {
  if (out_x == nullptr || out_y == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  auto point = texture->ProjectForTesting(latitude, longitude);
  if (!point) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  *out_x = point->x;
  *out_y = point->y;
  return MAP_TEXTURE_OK;
}

int32_t map_texture_at_rest_for_testing(int64_t handle) {
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  return texture->AtRestForTesting() ? 1 : 0;
}

int32_t map_texture_dispose(int64_t handle) {
  std::shared_ptr<MapTexture> texture;
  {
    std::lock_guard lock(registry_mutex);
    auto it = Registry().find(handle);
    if (it == Registry().end()) return MAP_TEXTURE_ERROR_DISPOSED;
    texture = std::move(it->second);
    Registry().erase(it);
    HiddenMaps().erase(handle);
  }
  texture->Dispose();
  return MAP_TEXTURE_OK;
}

int32_t map_texture_wait_for_releases_for_testing(int64_t timeout_ms) {
  return map_texture::FinishAllReleasesForTesting(timeout_ms) ? 1 : 0;
}

void map_texture_set_paused_for_testing(int32_t paused) {
  map_texture::SetAllPaused(paused != 0);
}

void map_texture_set_asleep_for_testing(int32_t asleep) {
  map_texture::SetAllAsleep(asleep != 0);
}

void map_texture_set_render_ahead_for_testing(int32_t mode) {
  using map_texture::RenderAheadMode;
  map_texture::SetRenderAheadModeForTesting(
      mode < 0 ? RenderAheadMode::kNever
               : mode > 0 ? RenderAheadMode::kAlways : RenderAheadMode::kAuto);
}

void map_texture_set_wake_full_frame_timeout_for_testing(int64_t timeout_ms) {
  map_texture::SetWakeFullFrameTimeoutForTesting(timeout_ms);
}

void map_texture_reduce_memory_use_for_testing(void) {
  map_texture::ReduceAllMemoryUse();
}

void map_texture_event_free(map_texture_event* event) {
  if (event == nullptr) return;
  std::free(event->message);
  std::free(event);
}

}  // extern "C"
