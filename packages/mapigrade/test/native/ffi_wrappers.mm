// The wrappers that ffi_redirect.h directs the core's calls to. This file
// isn't compiled with ffi_redirect.h, so its calls reach the real FFI.
#include "ffi_wrappers.h"

#include <cstdio>
#include <mutex>
#include <optional>

namespace ffi_wrappers {
namespace {

std::mutex mutex;
std::vector<Call> calls;
int source_list_calls = 0;
mln_status cache_size_status = MLN_STATUS_OK;
mln_status runtime_create_status = MLN_STATUS_OK;
std::string runtime_create_message;
mln_resource_transform resource_transform{};
// The request that HeadersFor() passes to the core's transform, and the
// headers that the core answers it with, on the same thread.
constexpr mln_resource_transform_request kTestRequest = UINT64_MAX;
std::vector<Header> test_request_headers;
std::string last_asset_path = "<null>";
std::string last_user_agent = "<null>";
std::optional<uint64_t> last_drape_memory_limit;
std::function<mln_status(const std::string&)> feature_state_hook;
std::vector<uint32_t> event_types;
std::vector<uint32_t> demand_flags;
mln_status service_failure = MLN_STATUS_OK;
int service_failures_left = 0;
std::vector<std::string> session_end_calls;
mln_status detach_status = MLN_STATUS_OK;
mln_status detach_completion_status = MLN_STATUS_OK;
bool fail_service_after_detach = false;
bool target_lost = false;
std::vector<std::string> frame_log;
std::optional<mln_gpu_sync_kind> producer_sync_kind;
std::function<void(mln_acquired_frame)> release_hook;
std::vector<mln_frame_transform> rendered_transforms;
int partial_frames_left = 0;
bool partial_frames_need_repaint = false;
int partial_frames_reported = 0;
// The copy of the last drained batch whose results report partial frames. The
// core reads the batch's view before it drains again.
std::vector<char> altered_results;

// The core's event handler, which RecordEvents forwards each batch to.
struct EventHandler {
  mln_runtime_event_callback callback;
  void* user_data;
};

void RecordEvents(void* user_data, const mln_event_batch_view* events) {
  {
    std::lock_guard lock(mutex);
    const auto* base = reinterpret_cast<const char*>(events->events);
    for (size_t i = 0; i < events->event_count; ++i) {
      event_types.push_back(reinterpret_cast<const mln_runtime_event*>(
                                base + i * events->event_size)
                                ->type);
    }
  }
  auto* handler = static_cast<EventHandler*>(user_data);
  handler->callback(handler->user_data, events);
}

void Record(std::string name, uint64_t size = 0) {
  std::lock_guard lock(mutex);
  calls.push_back({std::move(name), size, {}, {}});
}

std::string Text(const mln_buffer_view& view) {
  return view.data == nullptr
             ? std::string()
             : std::string(static_cast<const char*>(view.data), view.size);
}

void RecordStyleCall(std::string name, const mln_buffer_view& id,
                     const mln_buffer_view& before = {}) {
  std::lock_guard lock(mutex);
  calls.push_back({std::move(name), 0, Text(id), Text(before)});
}

// The id member of a layer JSON object, as the test's layers write it.
std::string LayerJsonId(const mln_buffer_view& json) {
  std::string text = Text(json);
  size_t key = text.find("\"id\"");
  if (key == std::string::npos) return {};
  size_t open = text.find('"', text.find(':', key) + 1);
  size_t close = text.find('"', open + 1);
  if (open == std::string::npos || close == std::string::npos) return {};
  return text.substr(open + 1, close - open - 1);
}

void SetDiagnostic(mln_diagnostic* diagnostic, const std::string& message) {
  if (diagnostic == nullptr) return;
  std::snprintf(diagnostic->message, sizeof(diagnostic->message), "%s",
                message.c_str());
}

}  // namespace

void Reset() {
  std::lock_guard lock(mutex);
  calls.clear();
  source_list_calls = 0;
  cache_size_status = MLN_STATUS_OK;
  runtime_create_status = MLN_STATUS_OK;
  runtime_create_message.clear();
  resource_transform = {};
  last_asset_path = "<null>";
  last_user_agent = "<null>";
  last_drape_memory_limit.reset();
  feature_state_hook = nullptr;
  event_types.clear();
  demand_flags.clear();
  service_failures_left = 0;
  session_end_calls.clear();
  detach_status = MLN_STATUS_OK;
  detach_completion_status = MLN_STATUS_OK;
  fail_service_after_detach = false;
  target_lost = false;
  frame_log.clear();
  producer_sync_kind.reset();
  release_hook = nullptr;
  rendered_transforms.clear();
  partial_frames_left = 0;
  partial_frames_reported = 0;
}

std::vector<std::string> SessionEndCalls() {
  std::lock_guard lock(mutex);
  return session_end_calls;
}

void SetDetachStatus(mln_status status) {
  std::lock_guard lock(mutex);
  detach_status = status;
}

void SetDetachCompletionStatus(mln_status status) {
  std::lock_guard lock(mutex);
  detach_completion_status = status;
}

void LoseTarget() {
  std::lock_guard lock(mutex);
  target_lost = true;
}

void FailServiceAfterDetach(bool fail) {
  std::lock_guard lock(mutex);
  fail_service_after_detach = fail;
}

void FailServiceCalls(mln_status status, int count) {
  std::lock_guard lock(mutex);
  service_failure = status;
  service_failures_left = count;
}

void ReportPartialFrames(int count, bool needs_repaint) {
  std::lock_guard lock(mutex);
  partial_frames_left = count;
  partial_frames_need_repaint = needs_repaint;
}

int PartialFramesReported() {
  std::lock_guard lock(mutex);
  return partial_frames_reported;
}

std::vector<std::string> FrameLog() {
  std::lock_guard lock(mutex);
  return frame_log;
}

void Note(std::string step) {
  std::lock_guard lock(mutex);
  frame_log.push_back(std::move(step));
}

void SetProducerSyncKind(mln_gpu_sync_kind kind) {
  std::lock_guard lock(mutex);
  producer_sync_kind = kind;
}

void SetReleaseHook(std::function<void(mln_acquired_frame)> hook) {
  std::lock_guard lock(mutex);
  release_hook = std::move(hook);
}

std::vector<mln_frame_transform> RenderedTransforms() {
  std::lock_guard lock(mutex);
  return rendered_transforms;
}

std::vector<uint32_t> DemandFlags() {
  std::lock_guard lock(mutex);
  return demand_flags;
}

std::vector<uint32_t> EventTypes() {
  std::lock_guard lock(mutex);
  return event_types;
}

std::vector<Call> Calls() {
  std::lock_guard lock(mutex);
  return calls;
}

int SourceListCalls() {
  std::lock_guard lock(mutex);
  return source_list_calls;
}

std::vector<std::string> CallNames(const std::string& prefix) {
  std::lock_guard lock(mutex);
  std::vector<std::string> names;
  for (const Call& call : calls) {
    if (call.name.starts_with(prefix)) names.push_back(call.name);
  }
  return names;
}

void SetMaximumCacheSizeStatus(mln_status status) {
  std::lock_guard lock(mutex);
  cache_size_status = status;
}

void SetRuntimeCreateResult(mln_status status, std::string message) {
  std::lock_guard lock(mutex);
  runtime_create_status = status;
  runtime_create_message = std::move(message);
}

void SetFeatureStateHook(
    std::function<mln_status(const std::string& feature_id)> hook) {
  std::lock_guard lock(mutex);
  feature_state_hook = std::move(hook);
}

std::vector<Header> HeadersFor(const std::string& url) {
  mln_resource_transform transform;
  {
    std::lock_guard lock(mutex);
    transform = resource_transform;
  }
  test_request_headers.clear();
  if (transform.callback == nullptr) return {};
  transform.callback(transform.user_data, MLN_RESOURCE_KIND_TILE,
                     {url.data(), url.size()}, kTestRequest);
  return test_request_headers;
}

std::string LastAssetPath() {
  std::lock_guard lock(mutex);
  return last_asset_path;
}

std::string LastUserAgent() {
  std::lock_guard lock(mutex);
  return last_user_agent;
}

std::optional<uint64_t> LastDrapeMemoryLimit() {
  std::lock_guard lock(mutex);
  return last_drape_memory_limit;
}

}  // namespace ffi_wrappers

using namespace ffi_wrappers;

extern "C" {

mln_status test_mln_runtime_create(const mln_runtime_options* options,
                                   mln_runtime* out_runtime,
                                   mln_diagnostic* out_diagnostic) {
  Record("mln_runtime_create");
  {
    std::lock_guard lock(mutex);
    last_asset_path =
        options == nullptr || options->asset_path.data == nullptr
            ? "<null>"
            : Text(options->asset_path);
    last_user_agent =
        options == nullptr || options->user_agent.data == nullptr
            ? "<null>"
            : Text(options->user_agent);
    if (runtime_create_status != MLN_STATUS_OK) {
      SetDiagnostic(out_diagnostic, runtime_create_message);
      return runtime_create_status;
    }
  }
  return mln_runtime_create(options, out_runtime, out_diagnostic);
}

mln_status test_mln_runtime_set_maximum_ambient_cache_size(
    mln_runtime runtime, uint64_t size, const mln_completion* completion,
    mln_diagnostic* out_diagnostic) {
  Record("mln_runtime_set_maximum_ambient_cache_size", size);
  mln_status status;
  {
    std::lock_guard lock(mutex);
    status = cache_size_status;
  }
  if (status != MLN_STATUS_OK) {
    SetDiagnostic(out_diagnostic, "set by the test");
    return status;
  }
  return mln_runtime_set_maximum_ambient_cache_size(runtime, size, completion,
                                                    out_diagnostic);
}

mln_status test_mln_runtime_set_resource_transform(
    mln_runtime runtime, const mln_resource_transform* transform,
    const mln_completion* completion, mln_diagnostic* out_diagnostic) {
  Record("mln_runtime_set_resource_transform");
  {
    std::lock_guard lock(mutex);
    resource_transform = *transform;
  }
  return mln_runtime_set_resource_transform(runtime, transform, completion,
                                            out_diagnostic);
}

mln_status test_mln_resource_transform_request_complete(
    mln_resource_transform_request request,
    const mln_resource_transform_response* response,
    mln_diagnostic* out_diagnostic) {
  if (request == kTestRequest) {
    for (size_t i = 0; response != nullptr && i < response->header_count; ++i) {
      test_request_headers.push_back({Text(response->headers[i].name),
                                      Text(response->headers[i].value)});
    }
    return MLN_STATUS_OK;
  }
  return mln_resource_transform_request_complete(request, response,
                                                 out_diagnostic);
}

// Interposes RecordEvents for a handler without release_user_data, as the
// core's is; RecordEvents' own user_data is released with the registration.
mln_status test_mln_runtime_set_event_handler(
    mln_runtime runtime, const mln_runtime_event_handler* handler,
    const mln_completion* completion, mln_diagnostic* out_diagnostic) {
  if (handler == nullptr || handler->callback == nullptr ||
      handler->release_user_data != nullptr) {
    return mln_runtime_set_event_handler(runtime, handler, completion,
                                         out_diagnostic);
  }
  mln_runtime_event_handler recording = *handler;
  recording.callback = &RecordEvents;
  recording.user_data = new EventHandler{handler->callback, handler->user_data};
  recording.release_user_data = [](void* user_data) {
    delete static_cast<EventHandler*>(user_data);
  };
  mln_status status = mln_runtime_set_event_handler(
      runtime, &recording, completion, out_diagnostic);
  // A rejected call leaves user_data with the caller.
  if (status != MLN_STATUS_OK) {
    delete static_cast<EventHandler*>(recording.user_data);
  }
  return status;
}

mln_status test_mln_map_demand_frame(mln_map map,
                                     const mln_frame_demand* demand,
                                     mln_diagnostic* out_diagnostic) {
  {
    std::lock_guard lock(mutex);
    if (demand != nullptr) demand_flags.push_back(demand->flags);
    if (target_lost) return MLN_STATUS_TARGET_LOST;
  }
  return mln_map_demand_frame(map, demand, out_diagnostic);
}

mln_status test_mln_map_get_render_snapshot(mln_map map,
                                            mln_render_snapshot* out_snapshot,
                                            mln_diagnostic* out_diagnostic) {
  mln_status status =
      mln_map_get_render_snapshot(map, out_snapshot, out_diagnostic);
  std::lock_guard lock(mutex);
  if (status == MLN_STATUS_OK && target_lost) {
    out_snapshot->state = MLN_RENDER_STATE_FAILED;
    out_snapshot->failure_status = MLN_STATUS_TARGET_LOST;
  }
  return status;
}

// A detach's completion, which completes with the status that the test set.
struct DetachCompletion {
  mln_completion inner;
  mln_status status;
};

mln_status test_mln_map_detach_target(mln_map map,
                                      const mln_completion* completion,
                                      mln_diagnostic* out_diagnostic) {
  mln_status completion_status = MLN_STATUS_OK;
  {
    std::lock_guard lock(mutex);
    session_end_calls.push_back("detach");
    target_lost = false;
    if (detach_status != MLN_STATUS_OK) return detach_status;
    completion_status = detach_completion_status;
    if (fail_service_after_detach) {
      service_failure = MLN_STATUS_NATIVE_ERROR;
      service_failures_left = 1;
    }
  }
  if (completion_status == MLN_STATUS_OK) {
    return mln_map_detach_target(map, completion, out_diagnostic);
  }
  auto* wrapped = new DetachCompletion{*completion, completion_status};
  mln_completion altered = *completion;
  altered.user_data = wrapped;
  altered.callback = [](void* user_data, const mln_completion_result* result) {
    auto* wrapped = static_cast<DetachCompletion*>(user_data);
    mln_completion_result passed = *result;
    passed.status = wrapped->status;
    wrapped->inner.callback(wrapped->inner.user_data, &passed);
  };
  altered.release_user_data = [](void* user_data) {
    auto* wrapped = static_cast<DetachCompletion*>(user_data);
    wrapped->inner.release_user_data(wrapped->inner.user_data);
    delete wrapped;
  };
  mln_status status = mln_map_detach_target(map, &altered, out_diagnostic);
  // The caller releases its own completion's user data.
  if (status != MLN_STATUS_OK) delete wrapped;
  return status;
}

mln_status test_mln_map_abandon_target(mln_map map, bool keep_graphics,
                                       mln_render_abandon_result* out_result,
                                       mln_diagnostic* out_diagnostic) {
  {
    std::lock_guard lock(mutex);
    session_end_calls.push_back("abandon");
  }
  return mln_map_abandon_target(map, keep_graphics, out_result, out_diagnostic);
}

mln_status test_mln_map_service_driver_work(mln_map map,
                                            mln_diagnostic* out_diagnostic) {
  {
    std::lock_guard lock(mutex);
    if (!session_end_calls.empty() && session_end_calls.back() == "abandon") {
      session_end_calls.push_back("service");
    }
    if (service_failures_left > 0) {
      --service_failures_left;
      return service_failure;
    }
  }
  return mln_map_service_driver_work(map, out_diagnostic);
}

mln_status test_mln_map_drain_frame_results(
    mln_map map, mln_render_frame_batch* out_batch,
    mln_render_frame_batch_view* out_view, mln_diagnostic* out_diagnostic) {
  {
    std::lock_guard lock(mutex);
    if (!session_end_calls.empty() && session_end_calls.back() != "drain") {
      session_end_calls.push_back("drain");
    }
  }
  mln_status status =
      mln_map_drain_frame_results(map, out_batch, out_view, out_diagnostic);
  if (status == MLN_STATUS_OK && out_view != nullptr) {
    std::lock_guard lock(mutex);
    const auto* base = reinterpret_cast<const char*>(out_view->results);
    if (partial_frames_left > 0 && out_view->result_count > 0) {
      altered_results.assign(
          base, base + out_view->result_count * out_view->result_size);
      base = altered_results.data();
      out_view->results =
          reinterpret_cast<const mln_render_frame_result*>(base);
    }
    for (size_t i = 0; i < out_view->result_count; ++i) {
      auto& result = *reinterpret_cast<mln_render_frame_result*>(
          const_cast<char*>(base) + i * out_view->result_size);
      if (result.disposition == MLN_RENDER_RESULT_RENDERED) {
        rendered_transforms.push_back(result.frame_transform);
        if (partial_frames_left > 0) {
          --partial_frames_left;
          ++partial_frames_reported;
          result.mode = MLN_RENDER_MODE_PARTIAL;
          if (partial_frames_need_repaint) result.needs_repaint = true;
        }
      }
    }
  }
  return status;
}

mln_status test_mln_acquired_frame_get_producer_sync(
    mln_acquired_frame frame, mln_gpu_sync* out_sync,
    mln_diagnostic* out_diagnostic) {
  mln_status status =
      mln_acquired_frame_get_producer_sync(frame, out_sync, out_diagnostic);
  std::lock_guard lock(mutex);
  frame_log.push_back("producer_sync");
  if (status == MLN_STATUS_OK && producer_sync_kind) {
    out_sync->kind = *producer_sync_kind;
  }
  return status;
}

mln_status test_mln_acquired_frame_release(
    mln_acquired_frame frame, const mln_gpu_sync* consumer_completion,
    mln_diagnostic* out_diagnostic) {
  std::function<void(mln_acquired_frame)> hook;
  {
    std::lock_guard lock(mutex);
    frame_log.push_back("release");
    hook = release_hook;
  }
  if (hook) hook(frame);
  return mln_acquired_frame_release(frame, consumer_completion, out_diagnostic);
}

mln_status test_mln_runtime_create_map(mln_runtime runtime,
                                       const mln_map_create_options* options,
                                       mln_map* out_map,
                                       const mln_completion* completion,
                                       mln_diagnostic* out_diagnostic) {
  Record("mln_runtime_create_map");
  {
    std::lock_guard lock(mutex);
    last_drape_memory_limit.reset();
    if (options != nullptr &&
        (options->fields & MLN_MAP_CREATE_OPTION_TERRAIN_DRAPE_MEMORY_LIMIT) !=
            0) {
      last_drape_memory_limit = options->terrain_drape_memory_limit;
    }
  }
  return mln_runtime_create_map(runtime, options, out_map, completion,
                                out_diagnostic);
}

mln_status test_mln_map_update_camera(mln_map map,
                                      const mln_camera_update* update,
                                      const mln_completion* completion,
                                      mln_diagnostic* out_diagnostic) {
  Record("mln_map_update_camera");
  return mln_map_update_camera(map, update, completion, out_diagnostic);
}

mln_status test_mln_map_set_style(mln_map map, const mln_json_document* style,
                                  const mln_completion* completion,
                                  mln_diagnostic* out_diagnostic) {
  Record(style->kind == MLN_JSON_DOCUMENT_KIND_URL ? "mln_map_set_style (URL)"
                                                   : "mln_map_set_style (text)");
  return mln_map_set_style(map, style, completion, out_diagnostic);
}

mln_status test_mln_map_add_style_source_json(mln_map map,
                                              mln_buffer_view source_id,
                                              mln_buffer_view source_json,
                                              const mln_completion* completion,
                                              mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_add_style_source_json", source_id);
  return mln_map_add_style_source_json(map, source_id, source_json, completion,
                                       out_diagnostic);
}

mln_status test_mln_map_set_style_image(
    mln_map map, mln_buffer_view image_id,
    const mln_premultiplied_rgba8_image* image,
    const mln_style_image_options* options, const mln_completion* completion,
    mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_set_style_image", image_id);
  return mln_map_set_style_image(map, image_id, image, options, completion,
                                 out_diagnostic);
}

mln_status test_mln_map_remove_style_image(mln_map map, mln_buffer_view image_id,
                                           const mln_completion* completion,
                                           mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_remove_style_image", image_id);
  return mln_map_remove_style_image(map, image_id, completion, out_diagnostic);
}

mln_status test_mln_map_set_style_layer_property(
    mln_map map, mln_buffer_view layer_id, mln_buffer_view property_name,
    mln_buffer_view value, const mln_completion* completion,
    mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_set_style_layer_property", layer_id, property_name);
  return mln_map_set_style_layer_property(map, layer_id, property_name, value,
                                          completion, out_diagnostic);
}

mln_status test_mln_map_set_geo_json_source_data(
    mln_map map, mln_buffer_view source_id, const mln_json_document* data,
    const mln_completion* completion, mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_set_geo_json_source_data", source_id);
  return mln_map_set_geo_json_source_data(map, source_id, data, completion,
                                         out_diagnostic);
}

mln_status test_mln_map_list_style_sources(mln_map map,
                                           const mln_completion* completion,
                                           mln_diagnostic* out_diagnostic) {
  {
    std::lock_guard lock(ffi_wrappers::mutex);
    ++ffi_wrappers::source_list_calls;
  }
  return mln_map_list_style_sources(map, completion, out_diagnostic);
}

mln_status test_mln_map_remove_style_source(mln_map map,
                                            mln_buffer_view source_id,
                                            const mln_completion* completion,
                                            mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_remove_style_source", source_id);
  return mln_map_remove_style_source(map, source_id, completion,
                                     out_diagnostic);
}

mln_status test_mln_map_add_style_layer_json(mln_map map,
                                             mln_buffer_view layer_json,
                                             mln_buffer_view before_layer_id,
                                             const mln_completion* completion,
                                             mln_diagnostic* out_diagnostic) {
  std::string id = LayerJsonId(layer_json);
  RecordStyleCall("mln_map_add_style_layer_json", {id.data(), id.size()},
                  before_layer_id);
  return mln_map_add_style_layer_json(map, layer_json, before_layer_id,
                                      completion, out_diagnostic);
}

mln_status test_mln_map_remove_style_layer(mln_map map, mln_buffer_view layer_id,
                                           const mln_completion* completion,
                                           mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_remove_style_layer", layer_id);
  return mln_map_remove_style_layer(map, layer_id, completion, out_diagnostic);
}

mln_status test_mln_map_move_style_layer(mln_map map, mln_buffer_view layer_id,
                                         mln_buffer_view before_layer_id,
                                         const mln_completion* completion,
                                         mln_diagnostic* out_diagnostic) {
  RecordStyleCall("mln_map_move_style_layer", layer_id, before_layer_id);
  return mln_map_move_style_layer(map, layer_id, before_layer_id, completion,
                                  out_diagnostic);
}

mln_status test_mln_map_set_feature_state(
    mln_map map, const mln_feature_state_selector* selector,
    mln_buffer_view state, const mln_completion* completion,
    mln_diagnostic* out_diagnostic) {
  std::function<mln_status(const std::string&)> hook;
  {
    std::lock_guard lock(mutex);
    hook = feature_state_hook;
  }
  if (hook) {
    bool has_id =
        (selector->fields & MLN_FEATURE_STATE_SELECTOR_FEATURE_ID) != 0;
    mln_status status =
        hook(has_id ? Text(selector->feature_id.data.string_value) : "");
    if (status != MLN_STATUS_OK) {
      SetDiagnostic(out_diagnostic, "set by the test");
      return status;
    }
  }
  return mln_map_set_feature_state(map, selector, state, completion,
                                   out_diagnostic);
}

}  // extern "C"
