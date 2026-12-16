// The test side of the wrappers that ffi_redirect.h directs the core's calls
// to (design D187 of the adopt-ffi-core-executor change): what the core
// passed to the FFI, and failures that a test makes the next calls return.
// Every other call goes to the real FFI.
#pragma once

#include <cstdint>
#include <functional>
#include <optional>
#include <string>
#include <vector>

#include <MaplibreNativeC/maplibre_native_c.h>

namespace ffi_wrappers {

// Clears the recorded calls and the failures.
void Reset();

// The redirected calls since the last Reset(), in order. For
// mln_runtime_set_maximum_ambient_cache_size, `size` is the size. For the
// style source, layer and image commands, `id` is the source, layer or image
// ID (for mln_map_add_style_layer_json, the layer JSON's id member) and
// `before` the layer the layer goes before (for
// mln_map_set_style_layer_property, the property's name).
struct Call {
  std::string name;
  uint64_t size = 0;
  std::string id;
  std::string before;
};
std::vector<Call> Calls();
// The names of Calls() that start with `prefix`, in order.
std::vector<std::string> CallNames(const std::string& prefix = "");

// The mln_map_list_style_sources calls since the last Reset(), which Calls()
// leaves out.
int SourceListCalls();

// Makes the next mln_runtime_set_maximum_ambient_cache_size calls return
// `status` without calling the FFI, until set back to MLN_STATUS_OK.
void SetMaximumCacheSizeStatus(mln_status status);

// Makes the next mln_runtime_create calls fail with `status` and the
// diagnostic `message`, until set back to MLN_STATUS_OK.
void SetRuntimeCreateResult(mln_status status, std::string message);

// Makes the next mln_map_set_feature_state calls call `hook` with the
// selector's feature ID, or "" for none, on the calling thread. A status other
// than MLN_STATUS_OK is returned without calling the FFI. An empty hook, and
// Reset(), remove it.
void SetFeatureStateHook(
    std::function<mln_status(const std::string& feature_id)> hook);

struct Header {
  std::string name;
  std::string value;
  bool operator==(const Header&) const = default;
};
// The headers that the resource transform of the last map adds to a request
// for `url`. Call it while the map exists.
std::vector<Header> HeadersFor(const std::string& url);

// The types of the runtime events that the FFI delivered to the core's event
// handler since the last Reset(), in order.
std::vector<uint32_t> EventTypes();

// The flags of the frame demands that the core requested since the last
// Reset(), in order.
std::vector<uint32_t> DemandFlags();

// Makes the next `count` mln_map_service_driver_work calls return
// `status` without calling the FFI, until Reset().
void FailServiceCalls(mln_status status, int count);

// The calls that end a render session since the last Reset(), in order:
// "detach", "abandon", "service" for the first mln_map_service_driver_work call
// after an abandon, and "drain" for the first mln_map_drain_frame_results call
// after the session ended.
std::vector<std::string> SessionEndCalls();

// Makes the next mln_map_detach_target calls return `status` without calling
// the FFI, until set back to MLN_STATUS_OK.
void SetDetachStatus(mln_status status);

// Makes the next detaches complete with `status` in place of their own
// status, until set back to MLN_STATUS_OK.
void SetDetachCompletionStatus(mln_status status);

// Makes the map look as if its GPU device was lost, until the next detach: a
// frame demand returns MLN_STATUS_TARGET_LOST, and the render snapshot reports
// the failure.
void LoseTarget();

// While set, the service call that follows a detach fails as
// FailServiceCalls() makes it, so the detach doesn't complete.
void FailServiceAfterDetach(bool fail);

// The steps of the frame path since the last Reset(), in order:
// "producer_sync" for each producer sync that the core read, "release" for
// each frame that it released, and the steps that the test adds with Note().
std::vector<std::string> FrameLog();
void Note(std::string step);

// Makes mln_acquired_frame_get_producer_sync report a sync of `kind` in place
// of the session's, until Reset().
void SetProducerSyncKind(mln_gpu_sync_kind kind);

// Calls `hook` with each frame that the core releases, before the release,
// until Reset().
void SetReleaseHook(std::function<void(mln_acquired_frame)> hook);

// The frame transforms of the rendered frame results that the core drained
// since the last Reset(), in order.
std::vector<mln_frame_transform> RenderedTransforms();

// Makes mln_map_drain_frame_results report the next `count`
// rendered frames as MLN_RENDER_MODE_PARTIAL, until Reset(), and with
// `needs_repaint` as asking for another frame, as MapLibre does while tiles
// load.
void ReportPartialFrames(int count, bool needs_repaint = false);
// The rendered frames reported as partial since the last Reset().
int PartialFramesReported();

// The asset path of the last runtime created, or "<null>" for none.
std::string LastAssetPath();
// The User-Agent option of the last runtime created, or "<null>" for none.
std::string LastUserAgent();
// The terrain drape memory limit of the last map created, or nothing when its
// options didn't set one.
std::optional<uint64_t> LastDrapeMemoryLimit();

}  // namespace ffi_wrappers
