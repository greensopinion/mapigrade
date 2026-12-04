// One map rendered into a Flutter texture: the map thread that owns the
// MapLibre runtime, map and render session, the command queue from Dart, and
// for a buffer target, the buffer state shared with Flutter's raster thread.
#pragma once

#include <atomic>
#include <condition_variable>
#include <cstdint>
#include <functional>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include <map>
#include <set>

#include "abi_conversion.h"
#include "buffer_state.h"
#include "command_queue.h"
#include "feature_state.h"
#include "frame_ground.h"
#include "map_texture_api.h"
#include "mln.h"
#include "overlay.h"
#include "projection.h"
#include "render_gate.h"
#include "render_target.h"

namespace map_texture {

// One entry of mln_map_list_style_layers(), for tests.
struct StyleLayerInfo {
  std::string id;
  std::string type;
  std::string source;
};

// A rendered feature query: the corners of the queried area, and the options.
struct RenderedQuery {
  int64_t request_id = 0;
  WorldPoint corners[4];
  // Nothing for every style layer.
  std::optional<std::vector<std::string>> layer_ids;
  std::optional<std::string> filter;
};

// The start of a map that owns its camera (design D235): the fields of
// `camera` that `fields` sets, as mln_camera_option_field bits, and the
// limits.
struct OwnedCamera {
  Camera camera;
  uint32_t fields = 0;
  CameraLimits limits;
};

class MapTexture : public std::enable_shared_from_this<MapTexture> {
 public:
  // Creates the platform render target with the textures of the engine of
  // the token `engine`, starts the map thread, and waits until the thread has
  // created the runtime and map. With `copy_free`, the session renders
  // directly into the display buffers. With `maximum_cache_size`, the maximum
  // size in bytes of the runtime's tile cache is that value; otherwise it is
  // MapLibre's default. With `owned_camera`, the map owns its camera and
  // starts at it; otherwise Dart owns the camera.
  // Returns null on failure and sets `out_error`.
  static std::shared_ptr<MapTexture> Create(
      int64_t handle, int64_t engine, double pixel_ratio, bool copy_free,
      std::optional<uint64_t> maximum_cache_size,
      std::vector<HttpHeaderRule> header_rules,
      map_texture_event_callback callback, std::string* out_error,
      std::optional<OwnedCamera> owned_camera = std::nullopt);

  ~MapTexture();

  // The token of the engine whose textures the map registered with.
  int64_t engine() const { return engine_; }

  // The display slots and the Flutter texture id of each.
  int slot_count() const;
  int64_t texture_id(int slot) const;

  // Whether the map owns its camera (design D235).
  bool owns_camera() const { return owned_camera_.has_value(); }

  // Commands. Any thread; they queue work and wake the map thread.
  void LoadStyleUrl(std::string url);
  // A camera command of a map that owns its camera (design D236).
  void SubmitCameraCommand(const CameraCommand& command);
  void LoadStyleJson(std::string json);
  // `seq` is the camera's sequence number.
  void SetCamera(const Camera& camera, int64_t seq);
  void Resize(const Viewport& viewport);
  // The display's refresh rate in Hz, or 0 if unknown.
  void SetDisplayRefreshRate(double hz);
  // Asks the renderer to release cached resources it can rebuild.
  void ReduceMemoryUse();
  // Queues `query` for the map thread, which reports its result as a
  // MAP_TEXTURE_EVENT_QUERY_RESULT event.
  void QueryRenderedFeatures(RenderedQuery query);
  // `state` is a JSON object whose keys are set on the feature.
  void SetFeatureState(FeatureStateTarget feature, std::string state);
  void RemoveFeatureState(FeatureStateTarget feature);
  // A set (with `set`) or read of a style property, whose result the map
  // thread reports as a MAP_TEXTURE_EVENT_STYLE_RESULT event.
  void StyleProperty(bool set, StyleCommand style);
  // Overlays (design D198): the map keeps each overlay's sources, style
  // layers, placement and order key, and installs it in the loaded style and
  // again in every style loaded later (D201).
  void OverlaySetSource(int64_t id, int32_t source_index, int32_t source_options,
                        GeoJsonText data);
  void OverlayRemoveSource(int64_t id, int32_t source_index);
  // `layers` are JSON objects with the IDs OverlayLayerId(id, n), in order;
  // `layer_sources` are the indexes of the overlay's sources they name.
  void OverlaySetLayers(int64_t id, std::vector<std::string> layers,
                        std::vector<int32_t> layer_sources, Placement placement,
                        OrderKey order);
  void OverlayRemove(int64_t id);

  // The gesture recognizer (designs D237 and D240), on any thread. Each
  // returns the FFI's status. Create fails with MLN_STATUS_INVALID_STATE when
  // the map has a recognizer, or doesn't own its camera; the others fail with
  // it when the map has none.
  mln_status GestureCreate(const mln_gesture_options& options,
                           std::string* out_error);
  mln_status GestureSetOptions(const mln_gesture_options& options);
  mln_status GestureHandle(const mln_gesture_input& input, double time_ms,
                           mln_gesture_result* out_result);
  mln_status GestureTick(double time_ms, mln_gesture_result* out_result);

  // For tests, any thread: the map's camera as of the last command that ran.
  std::optional<Camera> CameraForTesting();

  // Any thread except the map thread. While paused, the map thread submits no
  // GPU work; pausing returns after a render in progress has ended. Resuming
  // renders a pending frame with the latest camera.
  void SetPaused(bool paused);

  // The platform thread. Puts the map to sleep or wakes it (design D289 of
  // the sleep-maps-when-hidden change). Going to sleep returns after a render
  // in progress has ended, so no GPU work is submitted afterwards; the map
  // thread then releases the render session and the display buffers, and
  // the target releases what the platform holds. With kKeepDisplayed, the
  // map keeps the frame Dart displays, so that Flutter displays it until Dart
  // chooses a frame rendered after the wake (design D297 of the
  // light-sleep-when-covered change). A map that keeps nothing stays so when
  // asked to keep its displayed frame, because it has none. Waking restores
  // what the sleep released, and the map thread attaches a new session and
  // renders the latest camera. Repeated calls with the same value do nothing.
  void SetSleep(SleepKind kind);

  // Work of a surface target on the map thread: `session` is the render
  // session (MLN_HANDLE_NULL while the map has none) and `size` the size the
  // map renders at.
  using TargetTask =
      std::function<void(mln_render_session session, const TargetSize& size)>;

  // Any thread except the map thread. Runs `task` on the map thread, ordered
  // with the other commands, and then renders the pending frame with the latest
  // camera once the target can present. With `wait`, returns after the task has
  // run, or after the map thread has stopped if it stops first.
  void RunTargetTask(TargetTask task, bool wait);

  // Any thread. Reports a render error to Dart, for errors of the platform
  // render target.
  void ReportRenderError(const std::string& message);

  // Asks the map thread to stop and returns without waiting for it. No events
  // are delivered after this returns. The release thread waits for the map
  // thread to destroy the session, map and runtime and to stop; the textures
  // are then unregistered on the platform thread (see FinishReleases).
  void Dispose();

  bool disposed() const { return disposed_.load(); }

  // The release thread: waits until the map thread has stopped.
  void JoinMapThread();

  // The platform thread, after the map thread has stopped: unregisters the
  // textures, unless an earlier call has.
  void UnregisterOnce();

  // Any thread except the map thread, for a surface target: marks every slot
  // free, so that Dart's choice of a frame from before the call is refused.
  // The target releases the slots' images in SlotFreed.
  void ResetSlots();

  // The platform thread: Dart chooses the newest finished frame for the Flutter
  // frame it builds. If a frame is finished that Dart hasn't chosen, records
  // the choice, marks the slot's texture available, sets `out_slot` and
  // `out_info`, and returns true; otherwise returns false and records nothing.
  // For a surface target, the choice gives the frame's image to Flutter and
  // reports a frame-displayed event without a display time.
  bool SelectNewest(int* out_slot, FrameInfo* out_info);

  // The thread that receives a surface target's images: the image of the
  // frame `frame_id` arrived. If a slot queues the frame, publishes it, runs
  // `on_published(slot)` under the BufferState lock so that the target can
  // keep the image for the slot, reports a frame-ready event and returns
  // true. Otherwise returns false, and the caller releases the image.
  bool OnFrameImage(uint64_t frame_id,
                    const std::function<void(int slot)>& on_published);

  // Flutter's raster thread, for a buffer target. Presents `slot` and returns
  // its buffer, retained, through BufferRenderTarget::CopyBufferLocked, or
  // the fallback if Dart hasn't chosen the slot's frame.
  // Reports a frame-displayed event with the display time when the frame is
  // new.
  void* Present(int slot);

  map_texture_stats stats();

  // Any thread: reports the end of the camera command `request_id`, as a
  // MAP_TEXTURE_EVENT_CAMERA_TRANSITION_ENDED with the MAP_TEXTURE_OUTCOME_*
  // `outcome`. The commands' end handlers call it.
  void ReportTransitionEnded(int64_t request_id, int32_t outcome);

  // For tests: the view of the last frame the session rendered, or nothing
  // before the first.
  std::optional<RenderedView> LastRenderedViewForTesting();
  // For tests, any thread: the position at which MapLibre's projection of the
  // last rendered frame's view places the coordinate, or nothing.
  std::optional<ScreenPoint> ProjectForTesting(double latitude,
                                               double longitude);
  // Any thread.
  FrameGround& ground() { return ground_; }
  // For tests: the frame in `slot`, or the last frame that was in it.
  FrameInfo SlotFrameForTesting(int slot) { return buffers_.info(slot); }
  // For tests, any thread: the style's layers in style order, as
  // mln_map_list_style_layers() reports them after every command accepted so
  // far, or nothing if the query doesn't complete within five seconds.
  std::optional<std::vector<StyleLayerInfo>> ListStyleLayersForTesting();

  // For tests, any thread except the map thread: whether the map is at rest at
  // the end of the map thread's next loop iteration, so that it renders no
  // other frame without new input: nothing is queued, every requested resource
  // has loaded, no camera transition runs, and the last frame drew the latest
  // map update and needed no repaint. False if the map thread doesn't answer
  // within a second.
  bool AtRestForTesting();

 private:
  MapTexture(int64_t handle, int64_t engine, double pixel_ratio,
             std::optional<uint64_t> maximum_cache_size,
             std::vector<HttpHeaderRule> header_rules,
             map_texture_event_callback callback,
             std::optional<OwnedCamera> owned_camera);

  bool Start(bool copy_free, std::string* out_error);
  void Run();
  // One iteration of the map thread's loop; returns true to stop.
  bool RunOnce();
  // Map thread, at the end of a loop iteration: whether the map is at rest.
  bool AtRest();
  // Map thread: answers the rest probes taken in this loop iteration.
  void AnswerRestProbes();
  // Whether the map thread should arm a frame demand now rather than park.
  bool RenderWanted();
  // Parks the map thread until Signal() or `timeout_ms` passes.
  void WaitForWake(int64_t timeout_ms);
  // Services the session's driver work until `done` returns true, for the
  // completions of attach, detach and target replacement.
  void ServiceUntil(const std::function<bool()>& done);
  void ApplyReduceMemoryUse();
  // Map thread: submits the set or remove of a kSetFeatureState or
  // kRemoveFeatureState command, reports a failure as a render error, and
  // stores the net state of the accepted commands in feature_states_.
  void ApplyFeatureState(const Command& command);
  // Map thread: submits the set of `state`, or without it the removal, of the
  // state of `feature`, counted for the queries that wait for feature state.
  // With `restore`, a source that the style doesn't have isn't reported.
  // Returns whether the FFI accepted the call.
  bool SubmitFeatureState(const FeatureStateTarget& feature,
                          const std::string* state, bool restore);
  // Map thread, after a style load: sets the stored state of every feature
  // again (design D249).
  void RestoreFeatureStates();
  // Map thread: submits the FFI call of a kStyleSet or kStyleGet command.
  void ApplyStyleCommand(const Command& command);
  // Map thread: updates the overlay state from a kOverlay* command.
  void ApplyOverlayCommand(Command& command);
  // Map thread: notes a style load, reconciles the overlays with a layer list
  // that has arrived, and queries the list when the overlays changed
  // (designs D199 and D201).
  void SyncOverlays();
  void RequestLayerList();
  // Map thread: submits the commands that install the overlays in the style,
  // whose layers are `layers`.
  void ReconcileOverlays(const std::vector<StyleLayer>& layers);
  // A completion for an overlay command on `target` (a source or layer ID)
  // that reports a failure as a render error naming `what` (design D203).
  // With `ignore_not_found`, MLN_STATUS_NOT_FOUND isn't reported: removing
  // what a style load removed already, or updating a source it removed, is
  // no failure.
  mln_completion OverlayCompletion(const char* what, const std::string& target,
                                   bool ignore_not_found,
                                   std::function<void()> on_failure = nullptr);
  struct RejectedLayers {
    int64_t id;
    uint64_t version;
    uint64_t style_loads;
  };
  // Records that MapLibre rejected a layer of overlay `rejected.id`; on any
  // thread.
  void RejectOverlayLayers(const RejectedLayers& rejected);
  void RemoveOverlayLayer(const std::string& id);
  void RemoveOverlaySource(const std::string& id);
  struct Overlay;
  struct OverlaySource;
  // Map thread: adds the source `index` of the overlay `id` with its options
  // and sends its GeoJSON text, after removing it when it is submitted.
  void AddOverlaySource(int64_t id, int32_t index, OverlaySource& source);
  // Map thread: sends the source's GeoJSON text to its source in the style.
  void SendOverlaySourceData(const std::string& source_id,
                             OverlaySource& source);
  // Map thread: adds every source of the overlay that isn't submitted, and
  // with `readd_changed_options`, which needs the overlay's layers removed
  // from the style, every source whose options changed since it was submitted.
  void AddOverlaySources(int64_t id, Overlay& overlay,
                         bool readd_changed_options);
  void DestroySession();
  // Map thread: attaches a render session to the map at size_; returns
  // whether the attachment completed.
  bool AttachSession();
  // Map thread, when attach_pending_: attaches a session if the map is
  // awake, has a size and the target can present, after preparing a buffer
  // target's buffers if it has none (design D291).
  void EnsureSession();
  // Map thread: the kSleep and kWake commands (design D289).
  void ApplySleep(bool keep_displayed);
  void ApplyWake();
  // Map thread: detaches the session without releasing the target's buffers
  // or surfaces, so that a new session can be attached.
  void DetachSession();
  // Map thread: a session renders at the scale factor of its map at the
  // attachment, so a new scale factor detaches the session, resizes the map
  // and attaches a new session at size_.
  void ReattachAtNewScale();
  // Map thread: if the session lost its target, replaces it with a new one;
  // returns whether it did.
  bool RecoverLostTarget();
  bool Init();
  void Teardown();
  void Signal();
  // The wake callback of the session's driver-work and frame-result wakes.
  static void OnWake(void* user_data);

  void ApplyCommands(bool* stop);
  void ApplyResize(const Viewport& viewport);
  // Map thread: ends the demands that haven't started with a barrier, and
  // services the session until it completes.
  void EndDemands();
  void ApplyCamera();
  // Map thread: submits a camera command of a map that owns its camera.
  void ApplyCameraCommand(const CameraCommand& command);
  // Map thread, for a map that owns its camera: applies the initial camera
  // and limits. Returns false and sets init_error_ on failure.
  bool ApplyOwnedCamera();
  // Map thread: after a camera event, reports MAP_TEXTURE_EVENT_CAMERA_SETTLED
  // once nothing moves the camera (design D243).
  void CheckSettled();
  // Map thread: waits until the completion of every submitted camera command
  // has run.
  void WaitForCamera();
  // The runtime's event handler, on the runtime's scheduler thread.
  static void OnEvents(void* user_data, const mln_event_batch_view* events);
  void MaybeRender();
  // The copy path.
  void RenderIntoBuffer(BufferRenderTarget& target);
  // A target that renders into the buffers.
  void RenderIntoRing(BufferRenderTarget& target);
  void RenderIntoSurface(SurfaceRenderTarget& target);
  // Map thread: requests a frame that renders into `slot`, or with -1, into
  // the slot the session chooses. Returns false and releases the slot if the
  // session refuses the demand.
  bool ArmDemand(int slot, bool render_ahead);
  // Map thread: services the session's driver work, which renders the
  // armed demand's frame, and handles the frame results.
  void ServiceDriver();
  // Map thread: drains and handles the session's frame results, for a service
  // call that started at `service_start` and took `service_ns`.
  void DrainFrameResults(int64_t service_start, int64_t service_ns);
  void HandleFrameResult(const mln_render_frame_result& result,
                         int64_t service_start, int64_t service_ns);
  // Map thread: publishes the rendered frame in slot `index` to Dart.
  void PublishFrame(int index, const FrameInfo& info);
  // Map thread: keeps the partial frame in slot `index` unpublished while the
  // hold after a wake lasts, in place of the frame kept before (design D304
  // of the full-frame-after-wake change).
  void KeepPartialFrame(int index, const FrameInfo& info);
  // Map thread: releases the kept partial frame and its slot, if there is one.
  void ReleaseKeptPartialFrame();
  // Map thread: at the hold's deadline, ends the hold and publishes the kept
  // partial frame, if there is one.
  void EndHoldAtDeadline();
  // Map thread: runs the queued queries against the last rendered frame, with
  // no frame demand armed, and reports their results in order.
  void RunQueries();
  void EmitQueryResult(int64_t request_id, int32_t status,
                       const std::string& message);
  // An event of `type` with a request's result; `message` may be null.
  void EmitRequestResult(int32_t type, int64_t request_id, int32_t status,
                         const char* message);
  // Map thread, for a buffer target: acquires the newest rendered frame (the
  // session drops older ones) and waits for its producer sync (design D223).
  // Returns the null handle if there is none, or if the wait failed, after
  // releasing it.
  mln_acquired_frame AcquireNewestFrame(BufferRenderTarget& target);
  // Map thread: gives an acquired frame back to the session, if not null.
  void ReleaseFrame(mln_acquired_frame frame);
  // Map thread, for a target that renders into the buffers: acquires the
  // newest rendered frame and holds it while its display slot isn't free.
  // Returns the slot, marked rendering, or -1 if no frame could be held.
  int HoldRenderedFrame(BufferRenderTarget& target);
  // Map thread: releases the held frames of the slots that are free, so that
  // the session may render into them again, or with `all`, every held frame,
  // before a replacement of the ring or a detach.
  void ReleaseHeldFrames(bool all);
  // Map thread, for a target that renders into the buffers: whether a slot is
  // free; otherwise records the skipped render, as AcquireSlot() does.
  bool FreeSlotAvailable();
  // Map thread, for a buffer target: whether the next frame may render now,
  // because Dart has chosen the latest frame or the map renders ahead.
  // Otherwise records the wait. Sets `render_ahead`.
  bool MayRender(bool* render_ahead);
  // Map thread, for a surface target: the time until the next render may
  // start, or 0 if it may start now.
  int64_t IntervalRemainingNs();
  // Map thread: acquires a free slot to render into, or returns -1 and
  // records the skipped render.
  int AcquireSlot();
  // Map thread: records the stats of a render that is about to start.
  void RecordRenderStart(int64_t start, bool render_ahead);
  // Map thread: records the time of a service call that rendered a frame.
  void RecordRender(int64_t start, int64_t elapsed);
  // Map thread: the frame of `result`, with the camera it was rendered with
  // and the sequence number of the newest camera command it includes.
  FrameInfo RenderedFrameInfo(const mln_render_frame_result& result);
  // Before a frame-ready event: counts the camera-to-frame latency of the
  // frame's camera if this is the first frame rendered with it.
  void RecordCameraLatency(const FrameInfo& info);
  // Map thread: whether to render without waiting until Dart has chosen the
  // latest frame.
  bool RenderAhead();
  void MaybeNotifyAfterResize();

  void Emit(int32_t type, const char* message = nullptr,
            const FrameInfo* frame = nullptr, int64_t display_time_us = 0,
            int slot = 0);
  // Any thread. Unless the map is disposed, sends the callback an event of
  // `type` for this map, with the other fields that `fill` sets.
  void Deliver(int32_t type,
               const std::function<void(map_texture_event&)>& fill);
  void ReportStatus(const char* what, mln_status status,
                    const mln_diagnostic* diagnostic = nullptr);
  // ReportStatus() that also sets init_error_.
  void ReportInitStatus(const char* what, mln_status status,
                        const mln_diagnostic* diagnostic = nullptr);
  enum class Report { kRenderError, kInitError };
  // Map thread. Makes the FFI call `call` with `completion` and a new
  // diagnostic. When the FFI refuses the call, releases the completion's user
  // data and reports the status with ReportStatus(), or with kInitError with
  // ReportInitStatus(). Returns the call's status.
  mln_status SubmitOrReport(const char* what, mln_completion completion,
                            const std::function<mln_status(AsyncCall)>& call,
                            Report report = Report::kRenderError);
  // Map thread, during Init(). Makes `call` and waits up to `timeout_ns` for
  // its completion. When the FFI refuses the call, or the completion doesn't
  // run in time or fails, sets init_error_, reports it, and returns false.
  bool AwaitInit(const char* what, int64_t timeout_ns,
                 const std::function<mln_status(AsyncCall)>& call);
  // A completion that reports a failure of `what` as a render error, and
  // otherwise runs `on_success` with the result, on the completing thread.
  // Then it runs `on_done` either way.
  mln_completion ReportingCompletion(
      const char* what,
      std::function<void(const mln_completion_result&)> on_success = nullptr,
      std::function<void()> on_done = nullptr);

  const int64_t handle_;
  const int64_t engine_;
  const double initial_pixel_ratio_;
  const std::optional<uint64_t> maximum_cache_size_;
  const std::optional<OwnedCamera> owned_camera_;

  // Fixed after the constructor. The runtime copies them into its native
  // header rules.
  const std::vector<HttpHeaderRule> header_rules_;

  std::unique_ptr<RenderTarget> target_;
  CommandQueue commands_;
  BufferState buffers_;
  RenderGate gate_;

  std::thread thread_;
  std::mutex init_mutex_;
  std::condition_variable init_cv_;
  bool init_done_ = false;
  bool init_ok_ = false;
  // Why Init() failed; map thread until init_done_.
  std::string init_error_;

  // Wakes the map thread: commands, Dart's frame choices, and the session's
  // driver-work and frame-result wakes signal it.
  std::mutex wake_mutex_;
  std::condition_variable wake_cv_;
  bool woken_ = false;

  // Guards target_tasks_stopped_, which the map thread sets when it stops, so
  // that no target task is queued after that.
  std::mutex target_tasks_mutex_;
  bool target_tasks_stopped_ = false;

  // Guards callback_; cleared at dispose so that no event follows it.
  std::mutex callback_mutex_;
  map_texture_event_callback callback_;

  // The last value of SetSleep(), platform thread.
  std::mutex sleep_mutex_;
  SleepKind sleep_requested_ = SleepKind::kAwake;
  // Set while a sleep is requested: Dart's choices are refused, so that the
  // frame the sleep keeps stays the one Dart displays.
  std::atomic<bool> selection_blocked_{false};
  // The slot Dart chose last, or -1; set on the platform thread.
  std::atomic<int> displayed_slot_{-1};

  std::atomic<bool> disposed_{false};
  std::mutex unregister_mutex_;
  bool unregistered_ = false;

  // Map thread state.
  mln_runtime runtime_ = MLN_HANDLE_NULL;
  mln_map map_ = MLN_HANDLE_NULL;
  FrameGround ground_;
  mln_render_session session_ = MLN_HANDLE_NULL;
  // Whether the map sleeps, as of the last kSleep or kWake command, and
  // whether it keeps the frame Dart displays.
  bool asleep_ = false;
  bool keeps_displayed_ = false;
  // Whether a buffer target has a current buffer set; a sleep releases it.
  bool buffers_ready_ = false;
  // Whether the map thread attaches a session once it can: set by a resize,
  // a wake and a target task, and cleared by an attempt to attach.
  bool attach_pending_ = false;
  // Whether queries wait for the first frame after a wake, because the last
  // rendered view belongs to the released session.
  bool queries_wait_for_frame_ = false;
  // Whether frames that MapLibre reports as partial are kept unpublished,
  // from a wake until the first full frame or the deadline (steady clock, ns)
  // (designs D303 and D304 of the full-frame-after-wake change).
  bool holding_partial_ = false;
  int64_t hold_deadline_ns_ = 0;
  // The slot of the newest partial frame kept during the hold, or -1, and
  // its frame's info.
  int kept_partial_slot_ = -1;
  FrameInfo kept_partial_info_{};
  TargetSize size_{};
  // The map's scale factor, at which its sessions render.
  double map_scale_factor_ = 1;
  Viewport viewport_{};
  uint64_t next_frame_id_ = 1;
  // The view of the last frame the session rendered, published or not: the
  // view that a rendered query reads. Written on the map thread; the mutex is
  // for LastRenderedViewForTesting() and ProjectForTesting().
  std::mutex rendered_view_mutex_;
  std::optional<RenderedView> rendered_view_;
  std::optional<mln_map_view> rendered_mln_view_;
  mln_map rendered_map_ = MLN_HANDLE_NULL;
  // Map thread: frame results with the disposition RENDERED.
  uint64_t rendered_results_ = 0;
  // Queries that the map thread hasn't run yet, in the order of the calls.
  std::mutex queries_mutex_;
  std::vector<RenderedQuery> queries_;
  // A query returns the feature state of the last rendered frame, so queries
  // wait until a frame includes every feature-state command queued before
  // them: the commands queued (any thread), the commands queued before the
  // newest query (queries_mutex_), the commands applied, including the ones
  // the FFI rejected (map thread), the commands submitted (map thread) and
  // completed (any thread), the newest render update generation that a
  // completed one is part of, and the map update generation of the last
  // rendered frame (map thread).
  std::atomic<int64_t> feature_state_queued_{0};
  int64_t feature_state_queued_before_queries_ = 0;
  int64_t feature_state_applied_ = 0;
  int64_t feature_state_submitted_ = 0;
  std::atomic<int64_t> feature_state_completed_{0};
  std::atomic<uint64_t> feature_state_generation_{0};
  uint64_t rendered_update_generation_ = 0;
  // The net feature state of the commands that the FFI accepted, map thread.
  FeatureStateStore feature_states_;

  // The overlays (design D198), map thread. Each is what Dart asked for, and
  // what the map thread last submitted for it: the versions count the
  // changes, and a version equal to its submitted value is installed, or
  // being installed. `submitted` is cleared by a style load, which removes
  // every runtime source.
  struct OverlaySource {
    GeoJsonText data;
    int32_t options = 0;
    uint64_t data_version = 0;
    uint64_t data_submitted = 0;
    bool submitted = false;
    int32_t submitted_options = 0;
  };
  struct Overlay {
    std::map<int32_t, OverlaySource> sources;
    // IDs of sources removed from `sources` that may still be in the style.
    std::vector<std::string> sources_to_remove;
    std::vector<std::string> layers;
    std::vector<int32_t> layer_sources;
    uint64_t layers_version = 0;
    uint64_t layers_submitted = 0;
    // The layers version that MapLibre rejected a layer of since the last
    // style load, or 0. The overlay isn't installed again until its layers
    // change or a style loads, so the rejection is reported once.
    uint64_t layers_rejected = 0;
    Placement placement;
    OrderKey order;
  };
  std::map<int64_t, Overlay> overlays_;
  // Sources of removed overlays that may still be in the style.
  std::vector<std::string> overlay_sources_to_remove_;
  // Whether the overlays changed since the layer list was last queried.
  bool overlays_dirty_ = false;
  // Whether a style has loaded; before that, there is nothing to place the
  // overlays in.
  bool style_loaded_ = false;
  // The kBelowLayer IDs reported missing since the last style load.
  std::set<std::string> missing_anchors_reported_;
  // Style loads the runtime reported (OnEvents) and the map thread has seen.
  std::atomic<uint64_t> style_loads_{0};
  uint64_t style_loads_seen_ = 0;
  // Style commands the map thread submitted.
  uint64_t style_commands_ = 0;
  // The pending layer list query: whether there is one, and the style
  // commands and loads at its submission, so that a list from before a style
  // change is dropped.
  bool layer_list_pending_ = false;
  uint64_t layer_list_style_commands_ = 0;
  uint64_t layer_list_style_loads_ = 0;
  struct LayerList {
    int32_t status = 0;
    std::string diagnostic;
    std::vector<StyleLayer> layers;
  };
  // Written by the query's completion, on any thread.
  std::mutex layer_list_mutex_;
  std::optional<LayerList> layer_list_;
  // The RejectOverlayLayers() calls that the map thread hasn't applied.
  std::mutex rejected_layers_mutex_;
  std::vector<RejectedLayers> rejected_layers_;
  // The sequence number of the newest camera that a rendered frame includes,
  // and when Dart set it.
  int64_t applied_seq_ = 0;
  int64_t applied_set_at_ns_ = 0;
  // The frame demand the map thread armed and hasn't received a result for:
  // its token, the display slot it renders into, whether it renders ahead,
  // and whether a resize reset the slots since it was armed.
  bool demand_outstanding_ = false;
  uint64_t demand_token_ = 0;
  int demand_slot_ = -1;
  bool demand_render_ahead_ = false;
  bool demand_stale_ = false;
  // Whether the last frame asked for another without a map update, as during
  // a paint transition, so the next demand renders unconditionally.
  bool repaint_wanted_ = false;

  // The map snapshot generation that each camera command published, with the
  // camera's sequence number and when Dart set it. Written by the command's
  // completion, on any thread.
  struct CameraGeneration {
    uint64_t generation = 0;
    int64_t seq = 0;
    int64_t set_at_ns = 0;
  };
  std::mutex camera_generations_mutex_;
  std::vector<CameraGeneration> camera_generations_;
  // Camera commands whose completion has run, and camera commands submitted
  // by the map thread.
  std::atomic<int64_t> cameras_completed_{0};
  // Map thread: the rest probes taken in this loop iteration.
  struct RestProbe {
    std::mutex mutex;
    std::condition_variable cv;
    std::optional<bool> at_rest;
  };
  std::vector<std::shared_ptr<RestProbe>> rest_probes_;
  int64_t cameras_submitted_ = 0;
  // When to tell Flutter once more that a frame is available after the last
  // resize (steady clock, ns), or 0 for not pending.
  int64_t notify_after_resize_at_ns_ = 0;
  // Set when a render was deferred because Dart hadn't chosen the latest
  // frame or no slot was free; SelectNewest() and Present() wake the map
  // thread.
  std::atomic<bool> waiting_for_buffer_{false};
  // Timing stats (steady clock, ns): when the last frame was published, when
  // Flutter last took a frame, and when Dart last chose a frame, written by
  // different threads.
  std::atomic<int64_t> published_at_ns_{0};
  std::atomic<int64_t> presented_at_ns_{0};
  std::atomic<int64_t> selected_at_ns_{0};
  // Map thread: when the last render_update started.
  int64_t last_render_start_ns_ = 0;
  // Map thread: the smoothed time of render_update plus the copy, and whether
  // the map currently renders ahead.
  int64_t frame_cost_avg_ns_ = 0;
  bool rendering_ahead_ = false;
  // The display's refresh interval, or 0 if unknown.
  std::atomic<int64_t> display_interval_ns_{0};
  // Map thread: whether the next render waited for Dart to choose the latest
  // frame.
  bool render_waited_for_display_ = false;
  // Map thread, for a surface target: whether the pending render has been
  // counted in interval_waits.
  bool interval_wait_counted_ = false;
  // Whether a frame id arrived that no slot ever queued, which is reported
  // once.
  std::atomic<bool> unknown_frame_reported_{false};

  std::mutex stats_mutex_;
  map_texture_stats stats_{};
  // Guarded by stats_mutex_: the newest camera whose latency was counted.
  int64_t latency_counted_seq_ = 0;
  // Map thread: the acquired frame that each display slot holds, for a target
  // that renders into the buffers.
  std::array<mln_acquired_frame, kMaxBufferCount> held_frames_{};

  // Camera events of a map that owns its camera (design D243): the source of
  // the last camera change the runtime reported (OnEvents), the events
  // reported, the events the map thread has seen, and whether the map thread
  // waits for the camera to settle.
  std::atomic<int32_t> last_camera_source_{0};
  std::atomic<uint64_t> camera_events_{0};
  uint64_t camera_events_seen_ = 0;
  bool settle_pending_ = false;

  // The gesture recognizer, or MLN_HANDLE_NULL.
  std::mutex recognizer_mutex_;
  mln_gesture_recognizer recognizer_ = MLN_HANDLE_NULL;
};

// Writes the camera fields beyond the center, zoom and bearing, the matrix,
// the camera source and the map update generation of `info` to `out`.
void FillFrameView(const FrameInfo& info, map_texture_frame_view* out);

// Writes the fields that map_texture_frame and map_texture_event share: the
// frame id, the camera's center, zoom and bearing, the size, the camera
// update's sequence number, and the frame view.
template <typename Frame>
void FillFrame(const FrameInfo& info, Frame* out) {
  out->frame_id = static_cast<int64_t>(info.frame_id);
  out->seq = info.seq;
  out->latitude = info.camera.latitude;
  out->longitude = info.camera.longitude;
  out->zoom = info.camera.zoom;
  out->bearing = info.camera.bearing;
  out->physical_width = static_cast<int32_t>(info.physical_width);
  out->physical_height = static_cast<int32_t>(info.physical_height);
  out->scale_factor = info.scale_factor;
  FillFrameView(info, &out->view);
}

// For tests: pauses or resumes every live map, and maps created while paused
// start paused. Defined in map_texture_api.cpp.
void SetAllPaused(bool paused);

// The platform thread: puts to sleep or wakes every live map (SetAllAsleep),
// or the maps of the engine with the token `engine` (SetEngineAsleep). A map
// sleeps while all maps or its engine's maps sleep, and maps created then
// start asleep (design D290 of the sleep-maps-when-hidden change). Defined in
// map_texture_api.cpp.
void SetAllAsleep(bool asleep);
void SetEngineAsleep(int64_t engine, bool asleep);

// Queues ReduceMemoryUse() for every live map, for example after an iOS
// memory warning. Defined in map_texture_api.cpp.
void ReduceAllMemoryUse();

// Disposes every live map with the engine token `engine`, as
// map_texture_dispose() does; later calls with their handles return
// MAP_TEXTURE_ERROR_DISPOSED. Returns after the textures of every map of the
// engine are unregistered, including maps disposed before. The platform calls
// this on the platform thread when the engine detaches the plugin. Defined in
// map_texture_api.cpp.
void DisposeEngineMaps(int64_t engine);

// The platform thread: finishes the release of the disposed maps for which
// `which` returns true. Waits until their map threads have stopped, then
// unregisters their textures on the calling thread. With `timeout_ms` >= 0,
// waits at most that long and returns false if a map thread didn't stop in
// time; the maps that stopped are released either way. Defined in
// map_texture.cpp.
bool FinishReleases(const std::function<bool(const MapTexture&)>& which,
                    int64_t timeout_ms = -1);

// For tests, on the platform thread: finishes the release of every disposed
// map as FinishReleases() does, and waits until the release thread has exited.
// Returns false if that takes longer than `timeout_ms`.
bool FinishAllReleasesForTesting(int64_t timeout_ms);

// For tests and measurements: when maps render without waiting until Dart has
// chosen the latest frame. kAuto (the default) renders ahead while a frame
// takes longer than a display refresh interval.
enum class RenderAheadMode { kAuto, kNever, kAlways };
void SetRenderAheadModeForTesting(RenderAheadMode mode);

// For tests: how long after a wake maps keep partial frames unpublished at
// most, in milliseconds, or a negative value for the default of 2 s (design
// D306 of the full-frame-after-wake change).
void SetWakeFullFrameTimeoutForTesting(int64_t timeout_ms);

// For tests: the clock the map thread paces renders by and records render
// starts with, in nanoseconds, or null for the steady clock.
void SetClockForTesting(int64_t (*now_ns)());

}  // namespace map_texture
