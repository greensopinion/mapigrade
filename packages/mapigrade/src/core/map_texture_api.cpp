#include "map_texture_api.h"

#include <cmath>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <vector>

#include "abi_conversion.h"
#include "event_trace.h"
#include "map_registry.h"
#include "map_texture.h"

namespace {

std::optional<std::string> Optional(const char* text) {
  if (text == nullptr) return std::nullopt;
  return std::string(text);
}

using map_texture::MapTexture;
using map_texture::MapRegistry;
using map_texture::abi::CameraOf;
using map_texture::abi::DrapeMemoryLimitOf;
using map_texture::abi::GestureInputOf;
using map_texture::abi::GestureResultOf;
using map_texture::abi::LimitsOf;
using map_texture::abi::ReadHeaderRules;
using map_texture::abi::ValidDuration;
using map_texture::abi::ValidGestureOptions;
using map_texture::abi::ValidMode;

MapRegistry<MapTexture>& Registry() {
  static auto* registry = new MapRegistry<MapTexture>();
  return *registry;
}

int32_t StatusCode(mln_status status) {
  if (status == MLN_STATUS_OK) return MAP_TEXTURE_OK;
  return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
}

std::shared_ptr<MapTexture> Find(int64_t handle) {
  return Registry().Find(handle);
}

}  // namespace

namespace map_texture {

void SetAllPaused(bool paused) { Registry().SetAllPaused(paused); }

void SetAllAsleep(bool asleep) { Registry().SetAllAsleep(asleep); }

void SetEngineAsleep(int64_t engine, bool asleep) {
  Registry().SetEngineAsleep(engine, asleep);
}

void ReduceAllMemoryUse() { Registry().ReduceAllMemoryUse(); }

constexpr int64_t kDisposeEngineMapsTimeoutMs = 1'000;

void DisposeEngineMaps(int64_t engine) {
  std::vector<std::shared_ptr<MapTexture>> textures =
      Registry().RemoveEngine(engine);
  // Outside the lock, as in map_texture_dispose().
  for (auto& texture : textures) texture->Dispose();
  // The textures are unregistered while the engine is attached, including
  // those of maps that Dart disposed before, unless a map thread doesn't stop
  // in time (design D477 of the limit-session-waits change).
  FinishReleases(
      [engine](const MapTexture& texture) { return texture.engine() == engine; },
      kDisposeEngineMapsTimeoutMs);
}

}  // namespace map_texture

static_assert(sizeof(void*) != 8 || sizeof(map_texture_dart_cobject) == 48,
              "map_texture_dart_cobject must have Dart_CObject's size");

extern "C" {

int64_t map_texture_create(int64_t engine, double pixel_ratio,
                           int32_t copy_free,
                           int64_t event_port,
                           map_texture_post_cobject post_cobject,
                           const char* const* header_strings,
                           const int32_t* header_counts, int32_t rule_count,
                           const char* user_agent,
                           const map_texture_camera* initial_camera,
                           const map_texture_limits* limits,
                           int64_t terrain_drape_memory_limit,
                           char** out_error) {
  if (out_error != nullptr) *out_error = nullptr;
  auto fail = [out_error](int64_t error, const std::string& message) {
    if (out_error != nullptr) *out_error = strdup(message.c_str());
    return error;
  };
  if (post_cobject == nullptr) {
    return fail(MAP_TEXTURE_ERROR_INVALID_ARGUMENT, "post_cobject is null");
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
  auto reservation = Registry().Reserve();
  int64_t handle = reservation.handle;
  auto texture = MapTexture::Create(handle, engine, pixel_ratio, copy_free != 0,
                                    reservation.cache_size, std::move(rules),
                                    user_agent != nullptr ? user_agent : "",
                                    map_texture::EventSink{event_port, post_cobject}, &error, owned,
                                    DrapeMemoryLimitOf(terrain_drape_memory_limit));
  if (!texture) return fail(MAP_TEXTURE_ERROR_CREATE_FAILED, error);
  Registry().Add(handle, std::move(texture));
  return handle;
}

void map_texture_string_free(char* string) { std::free(string); }

int32_t map_texture_set_maximum_cache_size(int64_t bytes) {
  if (bytes < 0) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  Registry().SetMaximumCacheSize(bytes);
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
  map_texture::FillFrame(info, out);
  out->slot = slot;
  out->displayed = texture->ChoiceDisplaysFrame() ? 1 : 0;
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
  if (options == nullptr || !ValidGestureOptions(*options)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  return StatusCode(texture->GestureCreate(*options, nullptr));
}

int32_t map_texture_gesture_set_options(
    int64_t handle, const map_texture_gesture_options* options) {
  if (options == nullptr || !ValidGestureOptions(*options)) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  return StatusCode(texture->GestureSetOptions(*options));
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
                                       const char* source_id, int32_t kind,
                                       const char* source_json,
                                       const uint8_t* geojson, int64_t length,
                                       char** out_error) {
  if (out_error != nullptr) *out_error = nullptr;
  if (const char* invalid = map_texture::abi::InvalidOverlaySource(
          source_id, kind, source_json, geojson, length)) {
    if (out_error != nullptr) *out_error = strdup(invalid);
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  map_texture::GeoJsonText data;
  if (geojson != nullptr) {
    data = std::make_shared<const std::string>(
        reinterpret_cast<const char*>(geojson), static_cast<size_t>(length));
  }
  texture->OverlayCommand(map_texture::Command::OverlaySetSource(
      overlay_id, source_id, static_cast<map_texture::SourceKind>(kind),
      source_json, std::move(data)));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_remove_source(int64_t handle, int64_t overlay_id,
                                          const char* source_id) {
  if (source_id == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayCommand(map_texture::Command::OverlayRemoveSource(overlay_id, source_id));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_set_layers(int64_t handle, int64_t overlay_id,
                                       const char* layers_json,
                                       int32_t placement_kind,
                                       const char* below_layer_id,
                                       int64_t order_child, int64_t order_seq) {
  auto layers = map_texture::abi::OverlayLayersOf(layers_json, placement_kind,
                                                  below_layer_id);
  if (!layers) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayCommand(map_texture::Command::OverlaySetLayers(
      overlay_id, std::move(layers->layers), std::move(layers->placement),
      {order_child, order_seq}));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_set_layer_properties(int64_t handle,
                                                 int64_t overlay_id,
                                                 const char* layer_id,
                                                 const char* layer_json,
                                                 const char* properties_json) {
  auto properties = map_texture::abi::OverlayLayerPropertiesOf(properties_json);
  if (!properties || layer_id == nullptr || layer_json == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayCommand(map_texture::Command::OverlaySetLayerProperties(
      overlay_id, layer_id, layer_json, std::move(*properties)));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_set_image(int64_t handle, int64_t overlay_id,
                                      const char* image_id,
                                      const uint8_t* pixels, int64_t length,
                                      int32_t width, int32_t height,
                                      double pixel_ratio, int32_t sdf) {
  if (image_id == nullptr || image_id[0] == '\0') {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  auto image = map_texture::abi::OverlayImageOf(pixels, length, width, height,
                                                pixel_ratio, sdf);
  if (!image) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayCommand(
      map_texture::Command::OverlaySetImage(overlay_id, image_id, std::move(*image)));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_remove_image(int64_t handle, int64_t overlay_id,
                                         const char* image_id) {
  if (image_id == nullptr) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayCommand(map_texture::Command::OverlayRemoveImage(overlay_id, image_id));
  return MAP_TEXTURE_OK;
}

int32_t map_texture_overlay_remove(int64_t handle, int64_t overlay_id) {
  auto texture = Find(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
  texture->OverlayCommand(map_texture::Command::OverlayRemove(overlay_id));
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
  if (!Registry().SetHidden(handle, hidden != 0)) {
    return MAP_TEXTURE_ERROR_DISPOSED;
  }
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

void map_texture_set_trace_for_testing(int32_t enabled) {
  map_texture::Events().SetEnabled(enabled != 0);
}

void map_texture_add_trace_for_testing(const char* event) {
  if (event != nullptr) map_texture::Events().Add(event);
}

char* map_texture_trace_for_testing(void) {
  return strdup(map_texture::Events().Read().c_str());
}

int32_t map_texture_dispose(int64_t handle) {
  std::shared_ptr<MapTexture> texture = Registry().Remove(handle);
  if (!texture) return MAP_TEXTURE_ERROR_DISPOSED;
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
  std::free(event->id);
  std::free(event);
}

}  // extern "C"
