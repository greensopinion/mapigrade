#include "map_texture.h"

#if defined(__ANDROID__)
#include <android/log.h>
#endif

#include <algorithm>
#include <chrono>
#include <condition_variable>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <string_view>
#include <thread>

namespace map_texture {

namespace {
std::atomic<RenderAheadMode> render_ahead_mode{RenderAheadMode::kAuto};
std::atomic<int64_t (*)()> test_clock{nullptr};
// The default of 2 s is longer than the wake to the first full frame on the
// reference devices (design D306 of the full-frame-after-wake change).
constexpr int64_t kWakeFullFrameTimeoutMs = 2'000;
std::atomic<int64_t> wake_full_frame_timeout_ms{-1};
}  // namespace

void SetRenderAheadModeForTesting(RenderAheadMode mode) {
  render_ahead_mode.store(mode);
}

void SetWakeFullFrameTimeoutForTesting(int64_t timeout_ms) {
  wake_full_frame_timeout_ms.store(timeout_ms);
}

void SetClockForTesting(int64_t (*now_ns)()) { test_clock.store(now_ns); }

namespace {

// The FFI has no render-update-available event: an armed frame demand waits
// for the map's next update instead.
constexpr mln_runtime_event_flags kMapEventMask =
    MLN_RUNTIME_EVENT_FLAG_MAP_STYLE_LOADED |
    MLN_RUNTIME_EVENT_FLAG_MAP_LOADING_FAILED |
    MLN_RUNTIME_EVENT_FLAG_MAP_RENDER_ERROR | MLN_RUNTIME_EVENT_FLAG_MAP_IDLE |
    MLN_RUNTIME_EVENT_FLAG_MAP_GLYPHS_ERROR;
// A map that owns its camera also follows its camera changes (design D243).
constexpr mln_runtime_event_flags kOwnedCameraEventMask =
    kMapEventMask | MLN_RUNTIME_EVENT_FLAG_MAP_CAMERA_WILL_CHANGE |
    MLN_RUNTIME_EVENT_FLAG_MAP_CAMERA_DID_CHANGE;
// While the map thread waits for the camera to settle, it checks at least
// this often, for a gesture that ends without a camera event.
constexpr int64_t kSettleCheckMs = 50;

// Park bound with nothing to do. Wakes come from the session's wakes and from
// commands, so this only bounds a missed wake.
constexpr int64_t kIdleWaitMs = 250;
// The refresh interval a surface target paces by until the display's refresh
// rate is set: 60 Hz.
constexpr int64_t kDefaultIntervalNs = 1'000'000'000 / 60;
// Delay after the last resize before Flutter is told once more that a frame
// is available. Longer than the default maximum texture age (1 s) of a
// CVMetalTextureCache; see MaybeNotifyAfterResize().
constexpr int64_t kResizeSettledNs = 1'100'000'000;

int64_t NowNs() {
  if (auto clock = test_clock.load()) return clock();
  return std::chrono::duration_cast<std::chrono::nanoseconds>(
             std::chrono::steady_clock::now().time_since_epoch())
      .count();
}

uint32_t RoundToPixels(double value) {
  return static_cast<uint32_t>(std::max(1.0, std::round(value)));
}

// The size the map renders at for `viewport`, or false for an empty viewport.
bool SizeForViewport(const Viewport& viewport, TargetSize* size) {
  if (!(viewport.logical_width > 0) || !(viewport.logical_height > 0) ||
      !(viewport.pixel_ratio > 0)) {
    return false;
  }
  size->physical_width =
      RoundToPixels(viewport.logical_width * viewport.pixel_ratio);
  size->physical_height =
      RoundToPixels(viewport.logical_height * viewport.pixel_ratio);
  size->extent.width = RoundToPixels(viewport.logical_width);
  size->extent.height = RoundToPixels(viewport.logical_height);
  size->extent.scale_factor = viewport.pixel_ratio;
  return true;
}

// Completion of a target task that a caller waits for.
struct TaskDone {
  std::mutex mutex;
  std::condition_variable cv;
  bool done = false;

  void Set() {
    {
      std::lock_guard lock(mutex);
      done = true;
    }
    cv.notify_all();
  }
};

mln_diagnostic NewDiagnostic() {
  mln_diagnostic diagnostic{};
  diagnostic.size = sizeof(diagnostic);
  return diagnostic;
}

// The result of an asynchronous FFI call that the map thread waits for.
struct Waiter {
  std::mutex mutex;
  std::condition_variable cv;
  bool done = false;
  int32_t status = MLN_STATUS_OK;
  std::string diagnostic;
  // The first element of the result's value, if any.
  std::vector<uint8_t> value;

  // A completion that records its result in `waiter`.
  static mln_completion For(const std::shared_ptr<Waiter>& waiter) {
    mln_completion completion{};
    completion.size = sizeof(completion);
    completion.callback = &Waiter::OnComplete;
    completion.user_data = new std::shared_ptr<Waiter>(waiter);
    completion.release_user_data = &Waiter::Release;
    return completion;
  }

  // Frees the user data of a completion that its call rejected.
  static void Discard(const mln_completion& completion) {
    Release(completion.user_data);
  }

  bool Done() {
    std::lock_guard lock(mutex);
    return done;
  }

  // Waits until the completion has run, at most `timeout_ns`.
  bool WaitFor(int64_t timeout_ns) {
    std::unique_lock lock(mutex);
    return cv.wait_for(lock, std::chrono::nanoseconds(timeout_ns),
                       [this] { return done; });
  }

 private:
  static void OnComplete(void* user_data, const mln_completion_result* result) {
    auto& waiter = **static_cast<std::shared_ptr<Waiter>*>(user_data);
    {
      std::lock_guard lock(waiter.mutex);
      waiter.status = result->status;
      if (result->diagnostic.size > 0) {
        waiter.diagnostic.assign(
            static_cast<const char*>(result->diagnostic.data),
            result->diagnostic.size);
      }
      if (result->value != nullptr && result->value_size > 0) {
        const auto* bytes = static_cast<const uint8_t*>(result->value);
        waiter.value.assign(bytes, bytes + result->value_size);
      }
      waiter.done = true;
    }
    waiter.cv.notify_all();
  }

  static void Release(void* user_data) {
    delete static_cast<std::shared_ptr<Waiter>*>(user_data);
  }
};

// A completion that runs a function on the completing thread.
using CompletionFunction = std::function<void(const mln_completion_result&)>;

void RunCompletionFunction(void* user_data,
                           const mln_completion_result* result) {
  (*static_cast<CompletionFunction*>(user_data))(*result);
}

void DeleteCompletionFunction(void* user_data) {
  delete static_cast<CompletionFunction*>(user_data);
}

mln_completion FunctionCompletion(CompletionFunction function) {
  mln_completion completion{};
  completion.size = sizeof(completion);
  completion.callback = &RunCompletionFunction;
  completion.user_data = new CompletionFunction(std::move(function));
  completion.release_user_data = &DeleteCompletionFunction;
  return completion;
}

// Frees the user data of a FunctionCompletion() that its call rejected.
void DiscardFunctionCompletion(const mln_completion& completion) {
  DeleteCompletionFunction(completion.user_data);
}

mln_buffer_view View(const std::string& text) {
  return mln_buffer_view{text.data(), text.size()};
}

std::string_view ViewOf(const mln_buffer_view& view) {
  return {static_cast<const char*>(view.data), view.size};
}

std::string StatusMessage(const char* what, mln_status status,
                          const char* detail) {
  std::string message = std::string(what) + " failed with status " +
                        std::to_string(static_cast<int>(status));
  if (detail != nullptr && detail[0] != '\0') {
    message += ": ";
    message += detail;
  }
  return message;
}

}  // namespace

std::shared_ptr<MapTexture> MapTexture::Create(
    int64_t handle, int64_t engine, double pixel_ratio, bool copy_free,
    std::optional<uint64_t> maximum_cache_size,
    std::vector<HttpHeaderRule> header_rules,
    map_texture_event_callback callback, std::string* out_error,
    std::optional<OwnedCamera> owned_camera) {
  if (!(pixel_ratio > 0) || !std::isfinite(pixel_ratio)) {
    *out_error = "invalid pixel ratio";
    return nullptr;
  }
  std::shared_ptr<MapTexture> texture(
      new MapTexture(handle, engine, pixel_ratio, maximum_cache_size,
                     std::move(header_rules), callback, owned_camera));
  if (!texture->Start(copy_free, out_error)) return nullptr;
  return texture;
}

MapTexture::MapTexture(int64_t handle, int64_t engine, double pixel_ratio,
                       std::optional<uint64_t> maximum_cache_size,
                       std::vector<HttpHeaderRule> header_rules,
                       map_texture_event_callback callback,
                       std::optional<OwnedCamera> owned_camera)
    : handle_(handle),
      engine_(engine),
      initial_pixel_ratio_(pixel_ratio),
      maximum_cache_size_(maximum_cache_size),
      owned_camera_(owned_camera),
      header_rules_(std::move(header_rules)),
      callback_(callback) {
  map_scale_factor_ = pixel_ratio;
}

namespace {

// A disposed map whose release hasn't finished.
struct PendingRelease {
  std::shared_ptr<MapTexture> map;
  // Whether the release thread has joined the map thread.
  bool stopped = false;
};

// The disposed maps whose release hasn't finished, in dispose order. A map
// stays here until its textures are unregistered, so that the platform thread
// drops the last reference to it: Android destroys a target on the main
// thread only.
std::mutex releases_mutex;
std::condition_variable releases_cv;
std::vector<PendingRelease>& Releases() {
  static auto* releases = new std::vector<PendingRelease>();
  return *releases;
}
// Runs while a map in Releases() hasn't stopped; guarded by releases_mutex.
std::thread* release_thread = nullptr;
bool release_thread_running = false;

PendingRelease* FindRelease(const MapTexture* map) {
  for (PendingRelease& release : Releases()) {
    if (release.map.get() == map) return &release;
  }
  return nullptr;
}

// The platform thread, after the map thread of `map` has stopped.
void FinishRelease(const std::shared_ptr<MapTexture>& map) {
  map->UnregisterOnce();
  std::lock_guard lock(releases_mutex);
  auto& releases = Releases();
  releases.erase(std::remove_if(releases.begin(), releases.end(),
                                [&](const PendingRelease& release) {
                                  return release.map == map;
                                }),
                 releases.end());
  releases_cv.notify_all();
}

// The release thread: joins the map thread of each map in Releases() that
// hasn't stopped, and exits when none is left.
void RunReleases() {
  std::unique_lock lock(releases_mutex);
  while (true) {
    std::shared_ptr<MapTexture> map;
    for (const PendingRelease& release : Releases()) {
      if (!release.stopped) {
        map = release.map;
        break;
      }
    }
    if (!map) {
      release_thread_running = false;
      releases_cv.notify_all();
      return;
    }
    lock.unlock();
    map->JoinMapThread();
    lock.lock();
    // Only FinishRelease() and FinishReleases() remove a map, after it has
    // stopped.
    FindRelease(map.get())->stopped = true;
    releases_cv.notify_all();
    lock.unlock();
    PostToPlatformThread([map = std::move(map)] { FinishRelease(map); });
    lock.lock();
  }
}

// Called with releases_mutex held. Joins a release thread that has exited.
void StartReleaseThreadLocked() {
  if (release_thread_running) return;
  if (release_thread != nullptr) {
    release_thread->join();
    delete release_thread;
  }
  release_thread_running = true;
  release_thread = new std::thread(RunReleases);
}

void QueueRelease(std::shared_ptr<MapTexture> map) {
  std::lock_guard lock(releases_mutex);
  Releases().push_back({std::move(map), false});
  StartReleaseThreadLocked();
}

}  // namespace

bool FinishReleases(const std::function<bool(const MapTexture&)>& which,
                    int64_t timeout_ms) {
  std::vector<std::shared_ptr<MapTexture>> stopped;
  bool all_stopped = true;
  {
    std::unique_lock lock(releases_mutex);
    auto done = [&] {
      for (const PendingRelease& release : Releases()) {
        if (!release.stopped && which(*release.map)) return false;
      }
      return true;
    };
    if (timeout_ms < 0) {
      releases_cv.wait(lock, done);
    } else {
      all_stopped = releases_cv.wait_for(
          lock, std::chrono::milliseconds(timeout_ms), done);
    }
    auto& releases = Releases();
    for (auto it = releases.begin(); it != releases.end();) {
      if (it->stopped && which(*it->map)) {
        stopped.push_back(std::move(it->map));
        it = releases.erase(it);
      } else {
        ++it;
      }
    }
  }
  for (auto& map : stopped) map->UnregisterOnce();
  return all_stopped;
}

bool FinishAllReleasesForTesting(int64_t timeout_ms) {
  auto deadline =
      std::chrono::steady_clock::now() + std::chrono::milliseconds(timeout_ms);
  if (!FinishReleases([](const MapTexture&) { return true; }, timeout_ms)) {
    return false;
  }
  std::unique_lock lock(releases_mutex);
  if (!releases_cv.wait_until(lock, deadline,
                              [] { return !release_thread_running; })) {
    return false;
  }
  if (release_thread != nullptr) {
    release_thread->join();
    delete release_thread;
    release_thread = nullptr;
  }
  return true;
}

MapTexture::~MapTexture() {
  // The release thread joins the thread after Dispose(); this only covers a
  // failed Start().
  if (thread_.joinable()) {
    commands_.Push(Command::Dispose());
    Signal();
    thread_.join();
  }
}

bool MapTexture::Start(bool copy_free, std::string* out_error) {
  std::string target_error;
  target_ = CreatePlatformRenderTarget(weak_from_this(), copy_free, engine_,
                                       &target_error);
  if (!target_) {
    *out_error = target_error.empty() ? "failed to create the render target"
                                      : target_error;
    return false;
  }
  if (auto* surface = target_->AsSurfaceTarget()) {
    // Flutter doesn't report when it has finished with an image.
    buffers_.Configure(surface->slot_count(),
                       BufferState::ReleaseRule::kLaterChoices);
    buffers_.set_on_freed([surface](int slot) { surface->SlotFreed(slot); });
  }
  thread_ = std::thread([this] { Run(); });
  std::unique_lock lock(init_mutex_);
  init_cv_.wait(lock, [this] { return init_done_; });
  if (!init_ok_) {
    thread_.join();
    target_->Unregister();
    *out_error = init_error_.empty() ? "map creation failed" : init_error_;
    return false;
  }
  return true;
}

int MapTexture::slot_count() const { return target_->slot_count(); }

int64_t MapTexture::texture_id(int slot) const {
  return target_->texture_id(slot);
}

void MapTexture::LoadStyleUrl(std::string url) {
  commands_.Push(Command::StyleUrl(std::move(url)));
  Signal();
}

void MapTexture::LoadStyleJson(std::string json) {
  commands_.Push(Command::StyleJson(std::move(json)));
  Signal();
}

void MapTexture::SetCamera(const Camera& camera, int64_t seq) {
  if (owns_camera()) return;
  commands_.SetCamera(camera, seq, NowNs());
  Signal();
}

void MapTexture::SubmitCameraCommand(const CameraCommand& command) {
  if (!owns_camera()) return;
  commands_.Push(Command::ForCamera(command));
  Signal();
}

mln_status MapTexture::GestureCreate(const mln_gesture_options& options,
                                     std::string* out_error) {
  std::lock_guard lock(recognizer_mutex_);
  if (!owns_camera() || recognizer_ != MLN_HANDLE_NULL || disposed()) {
    if (out_error != nullptr) {
      *out_error = "the map has a recognizer or doesn't own its camera";
    }
    return MLN_STATUS_INVALID_STATE;
  }
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_gesture_recognizer_create(map_, &options, &recognizer_, &diagnostic);
  if (status != MLN_STATUS_OK) {
    recognizer_ = MLN_HANDLE_NULL;
    if (out_error != nullptr) *out_error = diagnostic.message;
  }
  return status;
}

mln_status MapTexture::GestureSetOptions(const mln_gesture_options& options) {
  std::lock_guard lock(recognizer_mutex_);
  if (recognizer_ == MLN_HANDLE_NULL) return MLN_STATUS_INVALID_STATE;
  return mln_gesture_recognizer_set_options(recognizer_, &options, nullptr);
}

mln_status MapTexture::GestureHandle(const mln_gesture_input& input,
                                     double time_ms,
                                     mln_gesture_result* out_result) {
  std::lock_guard lock(recognizer_mutex_);
  if (recognizer_ == MLN_HANDLE_NULL) return MLN_STATUS_INVALID_STATE;
  return mln_gesture_recognizer_handle(recognizer_, &input, time_ms,
                                       out_result, nullptr);
}

mln_status MapTexture::GestureTick(double time_ms,
                                   mln_gesture_result* out_result) {
  std::lock_guard lock(recognizer_mutex_);
  if (recognizer_ == MLN_HANDLE_NULL) return MLN_STATUS_INVALID_STATE;
  return mln_gesture_recognizer_tick(recognizer_, time_ms, out_result, nullptr);
}

namespace {

FrameProjection ProjectionOf(const mln_frame_projection& projection) {
  FrameProjection out;
  const mln_vec4* columns[] = {&projection.matrix.x, &projection.matrix.y,
                               &projection.matrix.z, &projection.matrix.w};
  for (int c = 0; c < 4; ++c) {
    out.matrix[c * 4 + 0] = columns[c]->x;
    out.matrix[c * 4 + 1] = columns[c]->y;
    out.matrix[c * 4 + 2] = columns[c]->z;
    out.matrix[c * 4 + 3] = columns[c]->w;
  }
  out.clip_depth_range = static_cast<uint32_t>(projection.clip_depth_range);
  out.near_distance = projection.near_distance;
  out.far_distance = projection.far_distance;
  out.far_depth = projection.far_depth;
  out.globe = projection.globe;
  return out;
}


Camera CameraOf(const mln_camera& camera) {
  return {camera.center.latitude,
          camera.center.longitude,
          camera.zoom,
          camera.bearing,
          camera.pitch,
          camera.center_altitude,
          {camera.padding.top, camera.padding.left, camera.padding.bottom,
           camera.padding.right},
          camera.roll,
          camera.field_of_view};
}

}  // namespace

std::optional<Camera> MapTexture::CameraForTesting() {
  mln_map_snapshot snapshot{};
  snapshot.size = sizeof(snapshot);
  if (mln_map_get_snapshot(map_, &snapshot, nullptr) != MLN_STATUS_OK) {
    return std::nullopt;
  }
  return CameraOf(snapshot.view.camera);
}

void MapTexture::Resize(const Viewport& viewport) {
  TargetSize size;
  if (SizeForViewport(viewport, &size)) target_->WillResize(size);
  commands_.Push(Command::Resize(viewport));
  Signal();
}

void MapTexture::SetDisplayRefreshRate(double hz) {
  display_interval_ns_.store(
      hz > 0 && std::isfinite(hz) ? static_cast<int64_t>(1e9 / hz) : 0);
}

void MapTexture::ReduceMemoryUse() {
  commands_.Push(Command::ReduceMemoryUse());
  Signal();
}

void MapTexture::SetFeatureState(FeatureStateTarget feature,
                                 std::string state) {
  commands_.Push(Command::SetFeatureState(std::move(feature), std::move(state)));
  feature_state_queued_.fetch_add(1);
  Signal();
}

void MapTexture::RemoveFeatureState(FeatureStateTarget feature) {
  commands_.Push(Command::RemoveFeatureState(std::move(feature)));
  feature_state_queued_.fetch_add(1);
  Signal();
}

void MapTexture::StyleProperty(bool set, StyleCommand style) {
  commands_.Push(Command::ForStyle(
      set ? Command::Kind::kStyleSet : Command::Kind::kStyleGet,
      std::move(style)));
  Signal();
}

void MapTexture::OverlaySetSource(int64_t id, int32_t source_index,
                                  int32_t source_options,
                                  GeoJsonText data) {
  commands_.Push(
      Command::OverlaySetSource(id, source_index, source_options, std::move(data)));
  Signal();
}

void MapTexture::OverlayRemoveSource(int64_t id, int32_t source_index) {
  commands_.Push(Command::OverlayRemoveSource(id, source_index));
  Signal();
}

void MapTexture::OverlaySetLayers(int64_t id, std::vector<std::string> layers,
                                  std::vector<int32_t> layer_sources,
                                  Placement placement, OrderKey order) {
  commands_.Push(Command::OverlaySetLayers(id, std::move(layers),
                                           std::move(layer_sources),
                                           std::move(placement), order));
  Signal();
}

void MapTexture::OverlayRemove(int64_t id) {
  commands_.Push(Command::OverlayRemove(id));
  Signal();
}

void MapTexture::QueryRenderedFeatures(RenderedQuery query) {
  {
    std::lock_guard lock(queries_mutex_);
    queries_.push_back(std::move(query));
    feature_state_queued_before_queries_ = feature_state_queued_.load();
  }
  Signal();
}

void MapTexture::SetPaused(bool paused) {
  gate_.SetPaused(paused);
  if (!paused) Signal();
}

void MapTexture::SetSleep(SleepKind kind) {
  std::lock_guard lock(sleep_mutex_);
  if (kind == sleep_requested_ || disposed_.load()) return;
  SleepKind previous = sleep_requested_;
  if (kind == SleepKind::kKeepDisplayed &&
      previous == SleepKind::kKeepNothing) {
    return;
  }
  sleep_requested_ = kind;
  if (kind == SleepKind::kAwake) {
    target_->WillWake();
    commands_.Push(Command::Wake());
    gate_.SetAsleep(false);
    selection_blocked_.store(false);
    Signal();
    return;
  }
  if (previous == SleepKind::kAwake) {
    selection_blocked_.store(true);
    gate_.SetAsleep(true);
  }
  commands_.Push(Command::Sleep(kind == SleepKind::kKeepDisplayed));
  Signal();
  target_->WillSleep(kind, displayed_slot_.load());
}

void MapTexture::RunTargetTask(TargetTask task, bool wait) {
  auto done = wait ? std::make_shared<TaskDone>() : nullptr;
  // The command runs the task on the map thread. If the map thread stops
  // first, destroying the command (with the queue, or in Teardown) still
  // ends the wait.
  struct Completion {
    std::shared_ptr<TaskDone> done;
    ~Completion() {
      if (done) done->Set();
    }
  };
  auto completion = std::make_shared<Completion>();
  completion->done = done;
  {
    std::lock_guard lock(target_tasks_mutex_);
    if (target_tasks_stopped_) return;
    commands_.Push(Command::TargetTask(
        [this, task = std::move(task), completion = std::move(completion)] {
          // A replacement of the target doesn't end an outstanding demand,
          // which would otherwise render into the replacement, such as the
          // surface that a removed window is parked on.
          if (session_ != MLN_HANDLE_NULL && demand_outstanding_) {
            int64_t start = NowNs();
            EndDemands();
            DrainFrameResults(start, NowNs() - start);
          }
          task(session_, size_);
          // A task replaces or removes the surface, so the images of frames
          // queued on the previous one may never arrive; their slots are
          // freed, and the pending render no longer waits for them.
          buffers_.ReleaseQueued();
          waiting_for_buffer_.store(false);
          // The next demand renders the pending frame unconditionally.
          repaint_wanted_ = true;
        }));
  }
  Signal();
  if (!done) return;
  std::unique_lock lock(done->mutex);
  done->cv.wait(lock, [&] { return done->done; });
}

void MapTexture::ReportRenderError(const std::string& message) {
  Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, message.c_str());
}

void MapTexture::Dispose() {
  {
    std::lock_guard lock(callback_mutex_);
    callback_ = nullptr;
  }
  {
    std::lock_guard lock(recognizer_mutex_);
    if (recognizer_ != MLN_HANDLE_NULL) {
      mln_gesture_recognizer_release(recognizer_);
      recognizer_ = MLN_HANDLE_NULL;
    }
  }
  disposed_ = true;
  commands_.Push(Command::Dispose());
  Signal();
  QueueRelease(shared_from_this());
}

void MapTexture::JoinMapThread() {
  if (thread_.joinable()) thread_.join();
}

void MapTexture::UnregisterOnce() {
  std::lock_guard lock(unregister_mutex_);
  if (unregistered_) return;
  unregistered_ = true;
  target_->Unregister();
}

void MapTexture::Signal() {
  {
    std::lock_guard lock(wake_mutex_);
    woken_ = true;
  }
  wake_cv_.notify_one();
}

// The FFI requires that a wake callback returns without waiting for another
// thread. wake_mutex_ is held only briefly, and never while calling the FFI.
void MapTexture::OnWake(void* user_data) {
  static_cast<MapTexture*>(user_data)->Signal();
}

void MapTexture::WaitForWake(int64_t timeout_ms) {
  std::unique_lock lock(wake_mutex_);
  wake_cv_.wait_for(lock, std::chrono::milliseconds(timeout_ms),
                    [this] { return woken_; });
  woken_ = false;
}

bool MapTexture::SelectNewest(int* out_slot, FrameInfo* out_info) {
  if (selection_blocked_.load()) return false;
  if (auto* surface = target_->AsSurfaceTarget()) {
    int slot = buffers_.SelectNewest([&](int index, const FrameInfo& info) {
      *out_info = info;
      surface->FrameAvailable(index);
    });
    if (slot < 0) return false;
    *out_slot = slot;
    displayed_slot_ = slot;
    int64_t now = NowNs();
    selected_at_ns_.store(now);
    int64_t published = published_at_ns_.load();
    {
      std::lock_guard lock(stats_mutex_);
      ++stats_.presented_frames;
      if (published != 0) {
        ++stats_.pickup_wait_count;
        stats_.pickup_wait_total_ns += now - published;
      }
    }
    Emit(MAP_TEXTURE_EVENT_FRAME_DISPLAYED, nullptr, out_info, -1, slot);
    if (waiting_for_buffer_.exchange(false)) Signal();
    return true;
  }
  auto* target = target_->AsBufferTarget();
  // The first choice of a frame of a new set releases the frame kept from
  // before the resize.
  int slot = buffers_.SelectNewest([&](int, const FrameInfo& info) {
    *out_info = info;
    target->ReleaseFallbackLocked();
  });
  if (slot < 0) return false;
  *out_slot = slot;
  displayed_slot_ = slot;
  selected_at_ns_.store(NowNs());
  target->FrameAvailable(slot);
  if (waiting_for_buffer_.exchange(false)) Signal();
  return true;
}

void MapTexture::ResetSlots() {
  buffers_.WithLock([this](int) { buffers_.ResetLocked(); });
}

bool MapTexture::OnFrameImage(
    uint64_t frame_id, const std::function<void(int slot)>& on_published) {
  FrameInfo info;
  bool known = false;
  int slot = -1;
  switch (buffers_.OnImage(frame_id, &slot, &info, &known, on_published)) {
    case BufferState::ImageResult::kPublished:
      published_at_ns_.store(NowNs());
      RecordCameraLatency(info);
      Emit(MAP_TEXTURE_EVENT_FRAME_READY, nullptr, &info, 0, slot);
      // Publishing frees the slots of the replaced ready and queued frames.
      if (waiting_for_buffer_.exchange(false)) Signal();
      return true;
    case BufferState::ImageResult::kEarly:
      // The map thread publishes the frame when its render returns.
      return true;
    case BufferState::ImageResult::kUnknown:
      break;
  }
  // An image of a frame that was replaced or reset is expected; one that no
  // slot ever expected means that the frame id didn't reach the image.
  if (!known && !unknown_frame_reported_.exchange(true)) {
    ReportRenderError("received an image of unknown frame " +
                      std::to_string(frame_id));
  }
  return false;
}

void* MapTexture::Present(int slot) {
  auto* target = target_->AsBufferTarget();
  if (target == nullptr) return nullptr;
  void* buffer = nullptr;
  auto presented = buffers_.Present(slot, [&](const BufferState::Presented& p) {
    buffer = target->CopyBufferLocked(p.index);
  });
  if (presented.is_new) {
    int64_t now = NowNs();
    presented_at_ns_.store(now);
    int64_t published = published_at_ns_.load();
    {
      std::lock_guard lock(stats_mutex_);
      ++stats_.presented_frames;
      if (published != 0) {
        ++stats_.pickup_wait_count;
        stats_.pickup_wait_total_ns += now - published;
      }
    }
    Emit(MAP_TEXTURE_EVENT_FRAME_DISPLAYED, nullptr, &presented.info,
         presented.display_time_us, presented.index);
  }
  if (waiting_for_buffer_.exchange(false)) Signal();
  return buffer;
}

void MapTexture::RecordCameraLatency(const FrameInfo& info) {
  if (info.camera_set_at_ns == 0) return;
  int64_t latency = NowNs() - info.camera_set_at_ns;
  std::lock_guard lock(stats_mutex_);
  if (info.seq <= latency_counted_seq_) return;
  latency_counted_seq_ = info.seq;
  ++stats_.camera_latency_count;
  stats_.camera_latency_total_ns += latency;
  stats_.camera_latency_max_ns =
      std::max(stats_.camera_latency_max_ns, latency);
}

std::optional<RenderedView> MapTexture::LastRenderedViewForTesting() {
  std::lock_guard lock(rendered_view_mutex_);
  return rendered_view_;
}

std::optional<ScreenPoint> MapTexture::ProjectForTesting(double latitude,
                                                         double longitude) {
  std::optional<mln_map_view> view;
  mln_map map = MLN_HANDLE_NULL;
  {
    std::lock_guard lock(rendered_view_mutex_);
    view = rendered_mln_view_;
    map = rendered_map_;
  }
  if (!view) return std::nullopt;
  mln_map_projection projection = MLN_HANDLE_NULL;
  if (mln_map_projection_create(map, &*view, &projection, nullptr) !=
      MLN_STATUS_OK) {
    return std::nullopt;
  }
  mln_screen_point point{};
  mln_status status = mln_map_projection_pixel_for_lat_lng(
      projection, {latitude, longitude}, &point, nullptr);
  mln_map_projection_release(projection);
  if (status != MLN_STATUS_OK) return std::nullopt;
  return ScreenPoint{point.x, point.y};
}

map_texture_stats MapTexture::stats() {
  int max_in_use = buffers_.max_in_use();
  std::lock_guard lock(stats_mutex_);
  map_texture_stats stats = stats_;
  stats.max_slots_in_use = max_in_use;
  return stats;
}

// Map thread.

void MapTexture::Run() {
  bool ok = false;
  RunInPlatformScope([&] { ok = Init(); });
  {
    std::lock_guard lock(init_mutex_);
    init_done_ = true;
    init_ok_ = ok;
  }
  init_cv_.notify_all();
  if (!ok) {
    RunInPlatformScope([&] { Teardown(); });
    return;
  }

  bool stop = false;
  while (!stop) {
    RunInPlatformScope([&] { stop = RunOnce(); });
  }
  RunInPlatformScope([&] { Teardown(); });
}

// The map thread arms one frame demand at a time. The demand waits for the
// map's next update, so a slot is taken for it as soon as one may be rendered.
bool MapTexture::RenderWanted() {
  if (demand_outstanding_ || session_ == MLN_HANDLE_NULL || gate_.paused()) {
    return false;
  }
  if (auto* surface = target_->AsSurfaceTarget()) {
    if (!surface->CanPresent()) return false;
  }
  return !waiting_for_buffer_.load();
}

bool MapTexture::RunOnce() {
  bool render_now = RenderWanted();
  int64_t timeout_ms = render_now ? 0 : kIdleWaitMs;
  // A surface target's render waits for the end of the refresh interval, and
  // so does a buffer target's while it keeps a partial frame after a wake,
  // which Dart doesn't choose.
  if (render_now &&
      (target_->AsSurfaceTarget() != nullptr || kept_partial_slot_ >= 0)) {
    // The wait parks in whole milliseconds, so the part of the wait below one
    // millisecond is slept here.
    int64_t remaining = IntervalRemainingNs();
    if (remaining > 0 && remaining < 1'000'000) {
      std::this_thread::sleep_for(std::chrono::nanoseconds(remaining));
    } else {
      timeout_ms = remaining / 1'000'000;
    }
  }
  if (notify_after_resize_at_ns_ != 0) {
    int64_t until_ms = (notify_after_resize_at_ns_ - NowNs()) / 1'000'000;
    timeout_ms = std::clamp<int64_t>(until_ms, 0, timeout_ms);
  }
  if (settle_pending_) timeout_ms = std::min(timeout_ms, kSettleCheckMs);
  if (holding_partial_) {
    int64_t until_ms = (hold_deadline_ns_ - NowNs() + 999'999) / 1'000'000;
    timeout_ms = std::clamp<int64_t>(until_ms, 0, timeout_ms);
  }
  WaitForWake(timeout_ms);
  bool stop = false;
  ApplyCommands(&stop);
  if (stop) return true;
  if (attach_pending_) EnsureSession();
  SyncOverlays();
  ApplyCamera();
  WaitForCamera();
  ServiceDriver();
  EndHoldAtDeadline();
  RunQueries();
  // A layer list that arrived while the camera was waited for or the driver
  // serviced is reconciled before the frame is requested.
  SyncOverlays();
  MaybeRender();
  // A newly armed demand renders at once if the map has an update.
  ServiceDriver();
  MaybeNotifyAfterResize();
  CheckSettled();
  AnswerRestProbes();
  return false;
}

void MapTexture::CheckSettled() {
  if (!owns_camera()) return;
  uint64_t events = camera_events_.load();
  if (events != camera_events_seen_) {
    camera_events_seen_ = events;
    settle_pending_ = true;
  }
  if (!settle_pending_) return;
  mln_map_snapshot snapshot{};
  snapshot.size = sizeof(snapshot);
  if (mln_map_get_snapshot(map_, &snapshot, nullptr) != MLN_STATUS_OK ||
      snapshot.transition_in_progress || snapshot.gesture_in_progress) {
    return;
  }
  settle_pending_ = false;
  FrameInfo info;
  info.map_update_generation = snapshot.latest_render_update_generation;
  std::lock_guard lock(callback_mutex_);
  if (callback_ == nullptr) return;
  auto* event =
      static_cast<map_texture_event*>(std::calloc(1, sizeof(map_texture_event)));
  event->handle = handle_;
  event->type = MAP_TEXTURE_EVENT_CAMERA_SETTLED;
  event->view.map_update_generation =
      static_cast<int64_t>(snapshot.latest_render_update_generation);
  callback_(event);
}

bool MapTexture::AtRestForTesting() {
  auto probe = std::make_shared<RestProbe>();
  commands_.Push(Command::RestProbe(
      [this, probe] { rest_probes_.push_back(probe); }));
  Signal();
  std::unique_lock lock(probe->mutex);
  if (!probe->cv.wait_for(lock, std::chrono::seconds(1),
                          [&] { return probe->at_rest.has_value(); })) {
    return false;
  }
  return *probe->at_rest;
}

void MapTexture::AnswerRestProbes() {
  if (rest_probes_.empty()) return;
  bool at_rest = AtRest();
  for (auto& probe : rest_probes_) {
    {
      std::lock_guard lock(probe->mutex);
      probe->at_rest = at_rest;
    }
    probe->cv.notify_all();
  }
  rest_probes_.clear();
}

bool MapTexture::AtRest() {
  // overlays_dirty_ stays set while there are no overlays to install.
  bool overlay_work = !overlays_.empty() || !overlay_sources_to_remove_.empty();
  bool queued = commands_.HasWork() ||
                cameras_completed_.load() < cameras_submitted_ ||
                feature_state_applied_ < feature_state_queued_.load() ||
                feature_state_completed_.load() < feature_state_submitted_ ||
                (overlays_dirty_ && style_loaded_ && overlay_work) ||
                layer_list_pending_ || style_loads_.load() != style_loads_seen_;
  {
    std::lock_guard lock(layer_list_mutex_);
    if (layer_list_) queued = true;
  }
  for (const auto& [id, overlay] : overlays_) {
    if (overlay.layers_submitted != overlay.layers_version) queued = true;
  }
  {
    std::lock_guard lock(queries_mutex_);
    if (!queries_.empty()) queued = true;
  }
  if (queued) return false;

  mln_map_snapshot snapshot{};
  snapshot.size = sizeof(snapshot);
  if (mln_map_get_snapshot(map_, &snapshot, nullptr) != MLN_STATUS_OK) {
    return false;
  }
  return snapshot.fully_loaded && !snapshot.transition_in_progress &&
         !snapshot.gesture_in_progress && !repaint_wanted_ &&
         rendered_update_generation_ >= snapshot.latest_render_update_generation;
}

// Workaround for Flutter's Darwin embedders (see
// docs/flutter-texture-cache-followup.md): Flutter wraps each pixel buffer it
// displays through its own CVMetalTextureCache and never flushes it per frame.
// The cache frees an entry only when it creates another texture after the
// entry's maximum age has passed, so after a series of resizes it keeps the
// replaced buffers alive until the next new frame, which on an idle map can be
// much later. Telling Flutter once more that a frame is available for each
// slot's texture, after the maximum age, makes it create a texture and free
// them.
void MapTexture::MaybeNotifyAfterResize() {
  if (notify_after_resize_at_ns_ == 0 || NowNs() < notify_after_resize_at_ns_ ||
      gate_.paused()) {
    return;
  }
  notify_after_resize_at_ns_ = 0;
  target_->AsBufferTarget()->FrameAvailable();
}

bool MapTexture::Init() {
  std::string cache_path = PlatformCachePath();
  // Without a path, MapLibre's default root makes asset:// URLs fail.
  std::string asset_path = PlatformAssetPath();
  mln_runtime_options runtime_options{};
  runtime_options.size = sizeof(runtime_options);
  if (!cache_path.empty()) runtime_options.cache_path = View(cache_path);
  if (!asset_path.empty()) runtime_options.asset_path = View(asset_path);

  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_runtime_create(&runtime_options, &runtime_, &diagnostic);
  if (status != MLN_STATUS_OK) {
    ReportInitStatus("mln_runtime_create", status, &diagnostic);
    return false;
  }

  // Before the map, so that the handler receives its first events. The
  // runtime calls it on its scheduler thread.
  mln_runtime_event_handler handler{};
  handler.size = sizeof(handler);
  handler.callback = &MapTexture::OnEvents;
  handler.user_data = this;
  mln_completion handler_done =
      ReportingCompletion("mln_runtime_set_event_handler");
  status = mln_runtime_set_event_handler(runtime_, &handler, &handler_done,
                                         &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(handler_done);
    ReportInitStatus("mln_runtime_set_event_handler", status, &diagnostic);
    return false;
  }

  // Runtime operations run in order, so the maximum size is in effect before
  // the first resource request or write of the style load. If the call fails,
  // the map uses MapLibre's default and continues to render.
  if (maximum_cache_size_) {
    mln_completion size_done =
        ReportingCompletion("mln_runtime_set_maximum_ambient_cache_size");
    status = mln_runtime_set_maximum_ambient_cache_size(
        runtime_, *maximum_cache_size_, &size_done, &diagnostic);
    if (status != MLN_STATUS_OK) {
      DiscardFunctionCompletion(size_done);
      ReportStatus("mln_runtime_set_maximum_ambient_cache_size", status,
                   &diagnostic);
    }
  }

  // Before the map, so that style requests carry the headers. The runtime
  // applies the rules in native code; the call copies them.
  if (!header_rules_.empty()) {
    std::vector<mln_http_header> headers;
    for (const auto& rule : header_rules_) {
      for (const auto& [name, value] : rule.headers) {
        headers.push_back({View(name), View(value)});
      }
    }
    std::vector<mln_http_header_rule> rules;
    size_t first_header = 0;
    for (const auto& rule : header_rules_) {
      mln_http_header_rule transform_rule{};
      transform_rule.size = sizeof(transform_rule);
      transform_rule.kinds = MLN_RESOURCE_KIND_FLAG_ALL;
      transform_rule.flags = MLN_URL_MATCH_GLOB;
      transform_rule.url = View(rule.url);
      transform_rule.headers =
          rule.headers.empty() ? nullptr : headers.data() + first_header;
      transform_rule.header_count = rule.headers.size();
      rules.push_back(transform_rule);
      first_header += rule.headers.size();
    }
    mln_http_header_transform transform{};
    transform.size = sizeof(transform);
    transform.rules = rules.data();
    transform.rule_count = rules.size();
    mln_completion transform_done =
        ReportingCompletion("mln_runtime_set_http_header_transform");
    status = mln_runtime_set_http_header_transform(runtime_, &transform,
                                                   &transform_done, &diagnostic);
    if (status != MLN_STATUS_OK) {
      DiscardFunctionCompletion(transform_done);
      ReportInitStatus("mln_runtime_set_http_header_transform", status,
                       &diagnostic);
      return false;
    }
  }

  mln_map_options map_options{};
  map_options.size = sizeof(map_options);
  map_options.initial_extent.width = 256;
  map_options.initial_extent.height = 256;
  map_options.initial_extent.scale_factor = initial_pixel_ratio_;
  // Without the field bit, the map queues every event type.
  map_options.fields = MLN_MAP_OPTION_EVENT_MASK;
  map_options.event_mask = owns_camera() ? kOwnedCameraEventMask : kMapEventMask;
  auto created = std::make_shared<Waiter>();
  mln_completion create_done = Waiter::For(created);
  // An accepted creation writes the map before it completes; Teardown()
  // releases it whether or not creation succeeds.
  status = mln_runtime_create_map(runtime_, &map_options, &map_, &create_done,
                                  &diagnostic);
  if (status != MLN_STATUS_OK) {
    Waiter::Discard(create_done);
    ReportInitStatus("mln_runtime_create_map", status, &diagnostic);
    return false;
  }
  created->WaitFor(30'000'000'000);
  if (!created->Done() || created->status != MLN_STATUS_OK) {
    init_error_ = "mln_runtime_create_map failed: " + created->diagnostic;
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, init_error_.c_str());
    return false;
  }
  return !owns_camera() || ApplyOwnedCamera();
}

namespace {

mln_bound_options BoundOptions(const CameraLimits& limits) {
  mln_bound_options options{};
  options.size = sizeof(options);
  options.fields = MLN_BOUND_OPTION_MIN_ZOOM | MLN_BOUND_OPTION_MAX_ZOOM |
                   MLN_BOUND_OPTION_MIN_PITCH | MLN_BOUND_OPTION_MAX_PITCH;
  options.fields |=
      limits.has_bounds ? MLN_BOUND_OPTION_BOUNDS : MLN_BOUND_OPTION_UNBOUNDED;
  options.min_zoom = limits.min_zoom;
  options.max_zoom = limits.max_zoom;
  options.min_pitch = limits.min_pitch;
  options.max_pitch = limits.max_pitch;
  options.bounds = {{limits.south, limits.west}, {limits.north, limits.east}};
  return options;
}

mln_camera_options CameraOptionsOf(const Camera& camera, uint32_t fields) {
  mln_camera_options options{};
  options.size = sizeof(options);
  options.fields = fields;
  options.center = {camera.latitude, camera.longitude};
  options.center_altitude = camera.center_altitude;
  options.padding = {camera.padding.top, camera.padding.left,
                     camera.padding.bottom, camera.padding.right};
  options.zoom = camera.zoom;
  options.bearing = camera.bearing;
  options.pitch = camera.pitch;
  options.roll = camera.roll;
  options.field_of_view = camera.field_of_view;
  return options;
}

// The end handler of a camera command, which reports its outcome with the
// command's request id.
struct TransitionEnd {
  std::weak_ptr<MapTexture> map;
  int64_t request_id = 0;

  static void OnEnd(void* user_data, const mln_camera_transition_end* end) {
    auto* self = static_cast<TransitionEnd*>(user_data);
    if (auto map = self->map.lock()) {
      map->ReportTransitionEnded(self->request_id,
                                 static_cast<int32_t>(end->outcome));
    }
  }
  static void Release(void* user_data) {
    delete static_cast<TransitionEnd*>(user_data);
  }
};

}  // namespace

bool MapTexture::ApplyOwnedCamera() {
  const OwnedCamera& start = *owned_camera_;
  mln_bound_options bounds = BoundOptions(start.limits);
  auto bounded = std::make_shared<Waiter>();
  mln_completion bounds_done = Waiter::For(bounded);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_map_set_bounds(map_, &bounds, &bounds_done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    Waiter::Discard(bounds_done);
    ReportInitStatus("mln_map_set_bounds", status, &diagnostic);
    return false;
  }
  bounded->WaitFor(5'000'000'000);
  if (!bounded->Done() || bounded->status != MLN_STATUS_OK) {
    init_error_ = "mln_map_set_bounds failed: " + bounded->diagnostic;
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, init_error_.c_str());
    return false;
  }
  if (start.fields == 0) return true;
  mln_camera_update update{};
  update.size = sizeof(update);
  update.mode = MLN_CAMERA_UPDATE_MODE_JUMP;
  update.camera = CameraOptionsOf(start.camera, start.fields);
  auto jumped = std::make_shared<Waiter>();
  mln_completion jump_done = Waiter::For(jumped);
  status = mln_map_update_camera(map_, &update, &jump_done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    Waiter::Discard(jump_done);
    ReportInitStatus("mln_map_update_camera", status, &diagnostic);
    return false;
  }
  jumped->WaitFor(5'000'000'000);
  if (!jumped->Done() || jumped->status != MLN_STATUS_OK) {
    init_error_ = "mln_map_update_camera failed: " + jumped->diagnostic;
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, init_error_.c_str());
    return false;
  }
  return true;
}

void MapTexture::ApplyCameraCommand(const CameraCommand& command) {
  mln_diagnostic diagnostic = NewDiagnostic();
  if (command.type == CameraCommand::Type::kCancel) {
    mln_status status =
        mln_map_cancel_camera_transitions(map_, nullptr, &diagnostic);
    if (status != MLN_STATUS_OK) {
      ReportStatus("mln_map_cancel_camera_transitions", status, &diagnostic);
    }
    return;
  }
  if (command.type == CameraCommand::Type::kLimits) {
    mln_bound_options bounds = BoundOptions(command.limits);
    mln_completion done = ReportingCompletion("mln_map_set_bounds");
    mln_status status = mln_map_set_bounds(map_, &bounds, &done, &diagnostic);
    if (status != MLN_STATUS_OK) {
      DiscardFunctionCompletion(done);
      ReportStatus("mln_map_set_bounds", status, &diagnostic);
    }
    return;
  }
  mln_animation_options animation{};
  if (command.duration_ms >= 0) {
    animation.fields |= MLN_ANIMATION_OPTION_DURATION;
    animation.duration_ms = command.duration_ms;
  }
  auto* end = new TransitionEnd{weak_from_this(), command.request_id};
  animation.end_handler.callback = &TransitionEnd::OnEnd;
  animation.end_handler.user_data = end;
  animation.end_handler.release_user_data = &TransitionEnd::Release;
  mln_status status;
  const char* what;
  if (command.type == CameraCommand::Type::kUpdate) {
    mln_camera_update update{};
    update.size = sizeof(update);
    update.mode = static_cast<mln_camera_update_mode>(command.mode);
    update.camera = CameraOptionsOf(command.camera, command.fields);
    update.animation = animation;
    what = "mln_map_update_camera";
    status = mln_map_update_camera(map_, &update, nullptr, &diagnostic);
  } else {
    mln_camera_fit_update update{};
    update.size = sizeof(update);
    update.mode = static_cast<mln_camera_update_mode>(command.mode);
    update.fit.size = sizeof(update.fit);
    update.fit.fields = command.fields;
    const EdgeInsets& padding = command.camera.padding;
    update.fit.padding = {padding.top, padding.left, padding.bottom,
                          padding.right};
    update.fit.bearing = command.camera.bearing;
    update.fit.pitch = command.camera.pitch;
    update.animation = animation;
    mln_lat_lng_bounds bounds{{command.south, command.west},
                              {command.north, command.east}};
    what = "mln_map_fit_camera_to_lat_lng_bounds";
    status = mln_map_fit_camera_to_lat_lng_bounds(map_, bounds, &update,
                                                  nullptr, &diagnostic);
  }
  if (status != MLN_STATUS_OK) {
    // A refused command gives the end handler's user data back.
    TransitionEnd::Release(end);
    ReportStatus(what, status, &diagnostic);
    ReportTransitionEnded(command.request_id, MAP_TEXTURE_OUTCOME_CANCELLED);
  }
}

void FillFrameView(const FrameInfo& info, map_texture_frame_view* out) {
  const Camera& camera = info.camera;
  out->pitch = camera.pitch;
  out->center_altitude = camera.center_altitude;
  out->padding_top = camera.padding.top;
  out->padding_left = camera.padding.left;
  out->padding_bottom = camera.padding.bottom;
  out->padding_right = camera.padding.right;
  out->roll = camera.roll;
  out->field_of_view = camera.field_of_view;
  for (int i = 0; i < 16; ++i) out->matrix[i] = info.projection.matrix[i];
  out->clip_depth_range = static_cast<int32_t>(info.projection.clip_depth_range);
  out->camera_source = info.camera_source;
  out->map_update_generation = static_cast<int64_t>(info.map_update_generation);
}

void MapTexture::ReportTransitionEnded(int64_t request_id, int32_t outcome) {
  std::lock_guard lock(callback_mutex_);
  if (callback_ == nullptr) return;
  auto* event =
      static_cast<map_texture_event*>(std::calloc(1, sizeof(map_texture_event)));
  event->handle = handle_;
  event->type = MAP_TEXTURE_EVENT_CAMERA_TRANSITION_ENDED;
  event->request_id = request_id;
  event->status = outcome;
  callback_(event);
}

void MapTexture::ServiceUntil(const std::function<bool()>& done) {
  while (!done()) {
    if (session_ != MLN_HANDLE_NULL) {
      // Any service call can render the armed demand's frame, for example
      // after a replacement resumes a demand that waits for an update, so a
      // surface target gets the frame's id before this one too.
      if (auto* surface = target_->AsSurfaceTarget();
          surface != nullptr && demand_outstanding_ && !demand_stale_) {
        surface->WillRender(next_frame_id_);
      }
      mln_status status =
          mln_render_session_service_driver_work(session_, nullptr);
      if (status != MLN_STATUS_OK && status != MLN_STATUS_BUSY) break;
    }
    if (done()) break;
    WaitForWake(1);
  }
}

// A failed session refuses the detach, so it is abandoned instead.
void MapTexture::DetachSession() {
  if (session_ == MLN_HANDLE_NULL) return;
  ReleaseKeptPartialFrame();
  // A detach is refused while a frame is acquired.
  ReleaseHeldFrames(true);
  auto detached = std::make_shared<Waiter>();
  mln_completion detach_done = Waiter::For(detached);
  if (mln_render_session_detach(session_, &detach_done, nullptr) ==
      MLN_STATUS_OK) {
    ServiceUntil([&] { return detached->Done(); });
  } else {
    Waiter::Discard(detach_done);
    mln_render_abandon_result abandoned{};
    abandoned.size = sizeof(abandoned);
    mln_render_session_abandon(session_, &abandoned, nullptr);
  }
  mln_render_session_dispose(session_, nullptr);
  session_ = MLN_HANDLE_NULL;
  if (demand_outstanding_ && !demand_stale_ && demand_slot_ >= 0) {
    buffers_.Release(demand_slot_);
  }
  demand_outstanding_ = false;
  demand_slot_ = -1;
  demand_stale_ = false;
  repaint_wanted_ = true;
}

void MapTexture::DestroySession() {
  DetachSession();
  if (auto* surface = target_->AsSurfaceTarget()) {
    surface->ReleaseSurfaces();
    return;
  }
  buffers_.WithLock([this](int) {
    target_->AsBufferTarget()->ReleaseBuffersLocked(false, -1);
    buffers_.ResetLocked();
  });
}

void MapTexture::Teardown() {
  // Commands queued after the dispose don't run; dropping them ends the wait
  // of a target task.
  {
    std::lock_guard lock(target_tasks_mutex_);
    target_tasks_stopped_ = true;
    commands_.TakeAll();
  }
  DestroySession();
  ground_.Clear();
  // Waiting for each release completion ensures that no completion or event
  // callback runs into this object afterwards.
  if (map_ != MLN_HANDLE_NULL) {
    auto released = std::make_shared<Waiter>();
    mln_completion release_done = Waiter::For(released);
    if (mln_map_release(map_, &release_done, nullptr) == MLN_STATUS_OK) {
      released->WaitFor(30'000'000'000);
    } else {
      Waiter::Discard(release_done);
      mln_map_dispose(map_, nullptr);
    }
    map_ = MLN_HANDLE_NULL;
  }
  if (runtime_ != MLN_HANDLE_NULL) {
    auto released = std::make_shared<Waiter>();
    mln_completion release_done = Waiter::For(released);
    if (mln_runtime_release(runtime_, &release_done, nullptr) ==
        MLN_STATUS_OK) {
      released->WaitFor(30'000'000'000);
    } else {
      Waiter::Discard(release_done);
      mln_runtime_dispose(runtime_, nullptr);
    }
    runtime_ = MLN_HANDLE_NULL;
  }
}

void MapTexture::ApplyCommands(bool* stop) {
  for (auto& command : commands_.TakeAll()) {
    switch (command.kind) {
      // Commands with a discarded completion: a style that fails to load
      // queues a loading-failed event, which carries the message.
      case Command::Kind::kStyleUrl: {
        mln_diagnostic diagnostic = NewDiagnostic();
        mln_status status = mln_map_set_style_url(map_, View(command.text),
                                                  nullptr, &diagnostic);
        if (status != MLN_STATUS_OK) {
          ReportStatus("mln_map_set_style_url", status, &diagnostic);
        }
        ++style_commands_;
        break;
      }
      case Command::Kind::kStyleJson: {
        mln_diagnostic diagnostic = NewDiagnostic();
        mln_status status = mln_map_set_style_json(map_, View(command.text),
                                                   nullptr, &diagnostic);
        if (status != MLN_STATUS_OK) {
          ReportStatus("mln_map_set_style_json", status, &diagnostic);
        }
        ++style_commands_;
        break;
      }
      case Command::Kind::kResize:
        ApplyResize(command.viewport);
        break;
      case Command::Kind::kReduceMemoryUse:
        ApplyReduceMemoryUse();
        break;
      case Command::Kind::kSetFeatureState:
      case Command::Kind::kRemoveFeatureState:
        ApplyFeatureState(command);
        break;
      case Command::Kind::kOverlaySetSource:
      case Command::Kind::kOverlayRemoveSource:
      case Command::Kind::kOverlaySetLayers:
      case Command::Kind::kOverlayRemove:
        ApplyOverlayCommand(command);
        break;
      case Command::Kind::kCamera:
        ApplyCameraCommand(command.camera);
        break;
      case Command::Kind::kStyleSet:
      case Command::Kind::kStyleGet:
        ApplyStyleCommand(command);
        break;
      case Command::Kind::kTargetTask:
        command.task();
        // The task may have given a surface target its window.
        attach_pending_ = true;
        break;
      case Command::Kind::kRestProbe:
        command.task();
        break;
      case Command::Kind::kSleep:
        ApplySleep(command.keep_displayed);
        break;
      case Command::Kind::kWake:
        ApplyWake();
        break;
      case Command::Kind::kDispose:
        *stop = true;
        return;
    }
  }
}

void MapTexture::ApplyFeatureState(const Command& command) {
  ++feature_state_applied_;
  const FeatureStateTarget& feature = command.feature;
  bool set = command.kind == Command::Kind::kSetFeatureState;
  if (!SubmitFeatureState(feature, set ? &command.text : nullptr, false)) {
    return;
  }
  if (set) {
    feature_states_.Set({feature.source_id, feature.source_layer_id.value_or(""),
                         feature.feature_id.value_or("")},
                        command.text);
  } else {
    feature_states_.Remove(feature.source_id, feature.source_layer_id,
                           feature.feature_id, feature.key);
  }
}

void MapTexture::RestoreFeatureStates() {
  for (const auto& [feature, state] : feature_states_.Entries()) {
    FeatureStateTarget target{
        feature.source_id,
        feature.source_layer_id.empty()
            ? std::nullopt
            : std::optional<std::string>(feature.source_layer_id),
        feature.feature_id, std::nullopt};
    SubmitFeatureState(target, &state, true);
  }
}

bool MapTexture::SubmitFeatureState(const FeatureStateTarget& feature,
                                    const std::string* state, bool restore) {
  mln_feature_state_selector selector{};
  selector.size = sizeof(selector);
  selector.source_id = View(feature.source_id);
  if (feature.source_layer_id) {
    selector.source_layer_id = View(*feature.source_layer_id);
  }
  if (feature.feature_id) {
    // The map compares feature IDs as text, so a string names a numeric ID
    // too.
    selector.fields |= MLN_FEATURE_STATE_SELECTOR_FEATURE_ID;
    selector.feature_id.type = MLN_FEATURE_ID_TYPE_STRING;
    selector.feature_id.data.string_value = View(*feature.feature_id);
  }
  if (feature.key) selector.state_key = View(*feature.key);
  const char* what = state != nullptr ? "mln_map_set_feature_state"
                                      : "mln_map_remove_feature_state";
  mln_completion done = FunctionCompletion(
      [this, what, restore](const mln_completion_result& result) {
        if (result.status == MLN_STATUS_OK) {
          uint64_t generation = result.render_update_generation;
          uint64_t newest = feature_state_generation_.load();
          while (generation > newest &&
                 !feature_state_generation_.compare_exchange_weak(
                     newest, generation)) {
          }
        } else if (!restore || result.status != MLN_STATUS_NOT_FOUND) {
          Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
               StatusMessage(what, static_cast<mln_status>(result.status),
                             std::string(ViewOf(result.diagnostic)).c_str())
                   .c_str());
        }
        feature_state_completed_.fetch_add(1);
        Signal();
      });
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      state != nullptr
          ? mln_map_set_feature_state(map_, &selector, View(*state), &done,
                                      &diagnostic)
          : mln_map_remove_feature_state(map_, &selector, &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    if (!restore || status != MLN_STATUS_NOT_FOUND) {
      ReportStatus(what, status, &diagnostic);
    }
    return false;
  }
  ++feature_state_submitted_;
  return true;
}

void MapTexture::ApplyStyleCommand(const Command& command) {
  const StyleCommand& style = command.style;
  bool set = command.kind == Command::Kind::kStyleSet;
  int64_t id = style.request_id;
  mln_completion done = FunctionCompletion(
      [this, id, set](const mln_completion_result& result) {
        if (result.status != MLN_STATUS_OK) {
          std::string diagnostic(ViewOf(result.diagnostic));
          if (diagnostic.empty()) {
            diagnostic = StatusMessage(
                "the style call", static_cast<mln_status>(result.status), "");
          }
          EmitRequestResult(MAP_TEXTURE_EVENT_STYLE_RESULT, id, result.status,
                            diagnostic.c_str());
          return;
        }
        if (set) {
          EmitRequestResult(MAP_TEXTURE_EVENT_STYLE_RESULT, id, MLN_STATUS_OK,
                            nullptr);
          Signal();
          return;
        }
        if (result.value == nullptr || result.value_count == 0) {
          EmitRequestResult(MAP_TEXTURE_EVENT_STYLE_RESULT, id, MLN_STATUS_OK,
                            nullptr);
          return;
        }
        std::string value(
            ViewOf(*static_cast<const mln_buffer_view*>(result.value)));
        EmitRequestResult(MAP_TEXTURE_EVENT_STYLE_RESULT, id, MLN_STATUS_OK,
                          value.c_str());
      });
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_buffer_view name = View(style.name);
  mln_buffer_view layer = View(style.layer_id);
  mln_buffer_view value = View(style.value);
  const char* what = nullptr;
  mln_status status = MLN_STATUS_INVALID_ARGUMENT;
  switch (style.target) {
    case MAP_TEXTURE_STYLE_ROOT:
      what = set ? "mln_map_set_style_root_property"
                 : "mln_map_get_style_root_property";
      status = set ? mln_map_set_style_root_property(map_, name, value, &done,
                                                     &diagnostic)
                   : mln_map_get_style_root_property(map_, name, &done,
                                                     &diagnostic);
      break;
    case MAP_TEXTURE_STYLE_LAYER:
      what = set ? "mln_map_set_style_layer_property"
                 : "mln_map_get_style_layer_property";
      status = set ? mln_map_set_style_layer_property(map_, layer, name, value,
                                                      &done, &diagnostic)
                   : mln_map_get_style_layer_property(map_, layer, name, &done,
                                                      &diagnostic);
      break;
    case MAP_TEXTURE_STYLE_GLOBAL_STATE:
      what = set ? "mln_map_set_global_state_property"
                 : "mln_map_get_global_state";
      status = set ? mln_map_set_global_state_property(map_, name, value, &done,
                                                       &diagnostic)
                   : mln_map_get_global_state(map_, &done, &diagnostic);
      break;
    default:
      what = "the style call";
      break;
  }
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    std::string message =
        diagnostic.message[0] != '\0' ? std::string(diagnostic.message)
            : StatusMessage(what, status, "");
    EmitRequestResult(MAP_TEXTURE_EVENT_STYLE_RESULT, id, status,
                      message.c_str());
  }
}

void MapTexture::ApplyOverlayCommand(Command& command) {
  OverlayCommand& update = command.overlay;
  overlays_dirty_ = true;
  if (command.kind == Command::Kind::kOverlayRemove) {
    auto it = overlays_.find(update.id);
    if (it == overlays_.end()) return;
    Overlay& overlay = it->second;
    for (auto& [index, source] : overlay.sources) {
      if (source.submitted) {
        overlay_sources_to_remove_.push_back(OverlaySourceId(update.id, index));
      }
    }
    overlay_sources_to_remove_.insert(overlay_sources_to_remove_.end(),
                                      overlay.sources_to_remove.begin(),
                                      overlay.sources_to_remove.end());
    overlays_.erase(it);
    return;
  }
  if (command.kind == Command::Kind::kOverlayRemoveSource) {
    auto it = overlays_.find(update.id);
    if (it == overlays_.end()) return;
    auto source = it->second.sources.find(update.source_index);
    if (source == it->second.sources.end()) return;
    if (source->second.submitted) {
      it->second.sources_to_remove.push_back(
          OverlaySourceId(update.id, update.source_index));
    }
    it->second.sources.erase(source);
    return;
  }
  Overlay& overlay = overlays_[update.id];
  if (command.kind == Command::Kind::kOverlaySetSource) {
    OverlaySource& source = overlay.sources[update.source_index];
    source.data = std::move(update.data);
    source.options = update.source_options;
    ++source.data_version;
    return;
  }
  // Unchanged layers with a new placement or order are moved, not added again.
  if (overlay.layers != update.layers) {
    overlay.layers = std::move(update.layers);
    overlay.layer_sources = std::move(update.layer_sources);
    ++overlay.layers_version;
  }
  overlay.placement = std::move(update.placement);
  overlay.order = update.order;
}

namespace {

// The layer IDs and types of a completed mln_map_list_style_layers().
std::vector<StyleLayer> LayersOf(const mln_completion_result& result) {
  std::vector<StyleLayer> layers;
  const auto* base = static_cast<const char*>(result.value);
  for (size_t i = 0; i < result.value_count; ++i) {
    const auto& info = *reinterpret_cast<const mln_style_layer_info*>(
        base + i * result.value_size);
    layers.push_back({std::string(ViewOf(info.id)), std::string(ViewOf(info.type))});
  }
  return layers;
}

}  // namespace

void MapTexture::SyncOverlays() {
  uint64_t loads = style_loads_.load();
  if (loads != style_loads_seen_) {
    style_loads_seen_ = loads;
    style_loaded_ = true;
    missing_anchors_reported_.clear();
    for (auto& [id, overlay] : overlays_) {
      for (auto& [index, source] : overlay.sources) source.submitted = false;
      overlay.sources_to_remove.clear();
      overlay.layers_rejected = 0;
    }
    overlay_sources_to_remove_.clear();
    overlays_dirty_ = true;
    // The style load removed every feature's state (design D249).
    RestoreFeatureStates();
  }
  // Before the layer list, which MapLibre completed after the rejected adds.
  std::vector<RejectedLayers> rejected;
  {
    std::lock_guard lock(rejected_layers_mutex_);
    rejected.swap(rejected_layers_);
  }
  for (const RejectedLayers& layers : rejected) {
    auto it = overlays_.find(layers.id);
    if (it == overlays_.end() || it->second.layers_version != layers.version ||
        layers.style_loads != style_loads_seen_) {
      continue;
    }
    it->second.layers_rejected = layers.version;
    overlays_dirty_ = true;
  }
  std::optional<LayerList> list;
  {
    std::lock_guard lock(layer_list_mutex_);
    list = std::exchange(layer_list_, std::nullopt);
  }
  if (list) {
    layer_list_pending_ = false;
    if (layer_list_style_commands_ != style_commands_ ||
        layer_list_style_loads_ != style_loads_seen_) {
      overlays_dirty_ = true;
    } else if (list->status != MLN_STATUS_OK) {
      Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
           StatusMessage("mln_map_list_style_layers",
                         static_cast<mln_status>(list->status),
                         list->diagnostic.c_str())
               .c_str());
    } else {
      ReconcileOverlays(list->layers);
    }
  }
  bool work = !overlays_.empty() || !overlay_sources_to_remove_.empty();
  if (overlays_dirty_ && !layer_list_pending_ && style_loaded_ && work) {
    overlays_dirty_ = false;
    RequestLayerList();
  }
}

void MapTexture::RequestLayerList() {
  mln_completion done =
      FunctionCompletion([this](const mln_completion_result& result) {
        LayerList list;
        list.status = result.status;
        if (result.status == MLN_STATUS_OK) {
          list.layers = LayersOf(result);
        } else {
          list.diagnostic = std::string(ViewOf(result.diagnostic));
        }
        {
          std::lock_guard lock(layer_list_mutex_);
          layer_list_ = std::move(list);
        }
        Signal();
      });
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status = mln_map_list_style_layers(map_, &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_map_list_style_layers", status, &diagnostic);
    return;
  }
  layer_list_pending_ = true;
  layer_list_style_commands_ = style_commands_;
  layer_list_style_loads_ = style_loads_seen_;
}

void MapTexture::ReconcileOverlays(const std::vector<StyleLayer>& layers) {
  std::vector<OverlayLayout> layouts;
  for (auto& [id, overlay] : overlays_) {
    // Its layers in the style are removed as stale.
    if (overlay.layers_rejected != 0 &&
        overlay.layers_rejected == overlay.layers_version) {
      continue;
    }
    bool shown = !overlay.layers.empty();
    for (int32_t index : overlay.layer_sources) {
      shown = shown && overlay.sources.count(index) > 0;
    }
    if (shown) {
      // Layers are added again when they changed, and when a submitted
      // source needs adding again, which needs the layers that name it
      // removed.
      bool readd = overlay.layers_version != overlay.layers_submitted;
      for (auto& [index, source] : overlay.sources) {
        readd = readd || (source.submitted &&
                          source.submitted_options != source.options);
      }
      OverlayLayout layout{id, overlay.order, overlay.placement, {}, readd};
      for (size_t i = 0; i < overlay.layers.size(); ++i) {
        layout.layer_ids.push_back(OverlayLayerId(id, i));
      }
      layouts.push_back(std::move(layout));
    } else {
      for (auto& [index, source] : overlay.sources) {
        if (!source.submitted) continue;
        overlay_sources_to_remove_.push_back(OverlaySourceId(id, index));
        source.submitted = false;
      }
      overlay_sources_to_remove_.insert(overlay_sources_to_remove_.end(),
                                        overlay.sources_to_remove.begin(),
                                        overlay.sources_to_remove.end());
      overlay.sources_to_remove.clear();
    }
  }
  LayerPlan plan = PlanLayers(layers, layouts);

  // Layers first: a source with a layer can't be removed.
  for (const std::string& id : plan.remove_stale) RemoveOverlayLayer(id);
  for (const std::string& id : overlay_sources_to_remove_) RemoveOverlaySource(id);
  overlay_sources_to_remove_.clear();

  for (const std::string& id : plan.missing_layer_ids) {
    if (missing_anchors_reported_.insert(id).second) {
      Emit(MAP_TEXTURE_EVENT_LOADING_FAILED,
           ("the style has no layer \"" + id + "\" to place an overlay below")
               .c_str());
    }
  }

  // New sources before the layers that name them.
  for (const OverlayLayout& layout : layouts) {
    AddOverlaySources(layout.id, overlays_.at(layout.id), false);
  }

  for (const OverlayStep& step : plan.steps) {
    Overlay& overlay = overlays_.at(step.id);
    for (const std::string& id : step.remove_first) RemoveOverlayLayer(id);
    // The overlay's layers aren't in the style after an install or a
    // replacement, so a source whose options changed can be added again.
    if (step.action != OverlayAction::kMove) {
      AddOverlaySources(step.id, overlay, true);
    }
    for (size_t i = 0; i < overlay.layers.size(); ++i) {
      std::string layer_id = OverlayLayerId(step.id, i);
      bool move = step.action == OverlayAction::kMove;
      const char* what =
          move ? "mln_map_move_style_layer" : "mln_map_add_style_layer_json";
      std::function<void()> on_failure;
      if (!move) {
        on_failure = [this, rejected = RejectedLayers{step.id,
                                                      overlay.layers_version,
                                                      style_loads_seen_}] {
          RejectOverlayLayers(rejected);
        };
      }
      mln_completion done = OverlayCompletion(what, layer_id, false, on_failure);
      mln_diagnostic diagnostic = NewDiagnostic();
      mln_status status =
          move ? mln_map_move_style_layer(map_, View(layer_id), View(step.before),
                                          &done, &diagnostic)
               : mln_map_add_style_layer_json(map_, View(overlay.layers[i]),
                                              View(step.before), &done,
                                              &diagnostic);
      if (status != MLN_STATUS_OK) {
        DiscardFunctionCompletion(done);
        ReportStatus(what, status, &diagnostic);
        if (on_failure) on_failure();
      }
    }
    overlay.layers_submitted = overlay.layers_version;
  }

  // Sources that no layer names any more, after the layers that named them
  // were removed above, and data of the sources that stay.
  for (const OverlayLayout& layout : layouts) {
    Overlay& overlay = overlays_.at(layout.id);
    for (const std::string& id : overlay.sources_to_remove) RemoveOverlaySource(id);
    overlay.sources_to_remove.clear();
    for (auto& [index, source] : overlay.sources) {
      if (source.data_version == source.data_submitted) continue;
      SendOverlaySourceData(OverlaySourceId(layout.id, index), source);
    }
  }
}

void MapTexture::AddOverlaySources(int64_t id, Overlay& overlay,
                                   bool readd_changed_options) {
  for (auto& [index, source] : overlay.sources) {
    bool again =
        readd_changed_options && source.submitted_options != source.options;
    if (!source.submitted || again) AddOverlaySource(id, index, source);
  }
}

void MapTexture::AddOverlaySource(int64_t id, int32_t index,
                                  OverlaySource& source) {
  std::string source_id = OverlaySourceId(id, index);
  if (source.submitted) RemoveOverlaySource(source_id);
  mln_geo_json_source_options options{};
  options.size = sizeof(options);
  options.fields |= MLN_GEO_JSON_SOURCE_OPTION_LINE_METRICS;
  options.line_metrics = (source.options & kSourceOptionLineMetrics) != 0;
  mln_completion done =
      OverlayCompletion("mln_map_add_geo_json_source", source_id, false);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status = mln_map_add_geo_json_source(
      map_, View(source_id), &options, {}, &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_map_add_geo_json_source", status, &diagnostic);
  }
  source.submitted = true;
  source.submitted_options = source.options;
  SendOverlaySourceData(source_id, source);
}

// The FFI prepares the data in the background, after the commands that follow
// (design D224).
void MapTexture::SendOverlaySourceData(const std::string& source_id,
                                       OverlaySource& source) {
  mln_completion done =
      OverlayCompletion("mln_map_set_geo_json_source_data", source_id, true);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status = mln_map_set_geo_json_source_data(
      map_, View(source_id), View(*source.data), &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_map_set_geo_json_source_data", status, &diagnostic);
  }
  source.data_submitted = source.data_version;
}

mln_completion MapTexture::OverlayCompletion(const char* what,
                                             const std::string& target,
                                             bool ignore_not_found,
                                             std::function<void()> on_failure) {
  std::string operation = std::string(what) + " (" + target + ")";
  // A command that a later one replaced, such as data replaced by newer data
  // or by a style load, completes with MLN_STATUS_CANCELLED.
  return FunctionCompletion([this, operation = std::move(operation),
                             ignore_not_found, on_failure = std::move(on_failure)](
                                const mln_completion_result& result) {
    if (result.status == MLN_STATUS_OK ||
        result.status == MLN_STATUS_CANCELLED ||
        (ignore_not_found && result.status == MLN_STATUS_NOT_FOUND)) {
      return;
    }
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
         StatusMessage(operation.c_str(), static_cast<mln_status>(result.status),
                       std::string(ViewOf(result.diagnostic)).c_str())
             .c_str());
    if (on_failure) on_failure();
  });
}

void MapTexture::RejectOverlayLayers(const RejectedLayers& rejected) {
  {
    std::lock_guard lock(rejected_layers_mutex_);
    rejected_layers_.push_back(rejected);
  }
  Signal();
}

void MapTexture::RemoveOverlayLayer(const std::string& id) {
  mln_completion done = OverlayCompletion("mln_map_remove_style_layer", id, true);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status = mln_map_remove_style_layer(map_, View(id), &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_map_remove_style_layer", status, &diagnostic);
  }
}

void MapTexture::RemoveOverlaySource(const std::string& id) {
  mln_completion done = OverlayCompletion("mln_map_remove_style_source", id, true);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_map_remove_style_source(map_, View(id), &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_map_remove_style_source", status, &diagnostic);
  }
}

std::optional<std::vector<StyleLayerInfo>>
MapTexture::ListStyleLayersForTesting() {
  struct Result {
    std::mutex mutex;
    std::condition_variable cv;
    bool done = false;
    std::optional<std::vector<StyleLayerInfo>> layers;
  };
  auto result = std::make_shared<Result>();
  mln_completion done =
      FunctionCompletion([result](const mln_completion_result& completed) {
        std::vector<StyleLayerInfo> layers;
        const auto* base = static_cast<const char*>(completed.value);
        for (size_t i = 0; i < completed.value_count; ++i) {
          const auto& info = *reinterpret_cast<const mln_style_layer_info*>(
              base + i * completed.value_size);
          layers.push_back({std::string(ViewOf(info.id)),
                            std::string(ViewOf(info.type)),
                            std::string(ViewOf(info.source_id))});
        }
        {
          std::lock_guard lock(result->mutex);
          if (completed.status == MLN_STATUS_OK) result->layers = std::move(layers);
          result->done = true;
        }
        result->cv.notify_all();
      });
  if (mln_map_list_style_layers(map_, &done, nullptr) != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    return std::nullopt;
  }
  std::unique_lock lock(result->mutex);
  result->cv.wait_for(lock, std::chrono::seconds(5), [&] { return result->done; });
  return result->layers;
}

void MapTexture::ApplyReduceMemoryUse() {
  if (session_ == MLN_HANDLE_NULL) return;
  // This releases cached tiles and images. It is driver work, which the map
  // thread services, also while rendering is paused.
  mln_completion done = FunctionCompletion(
      [this](const mln_completion_result& result) {
        if (result.status == MLN_STATUS_OK) {
          std::lock_guard lock(stats_mutex_);
          ++stats_.memory_reductions;
        }
      });
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_render_session_reduce_memory_use(session_, &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_render_session_reduce_memory_use", status, &diagnostic);
  }
}

void MapTexture::ApplyResize(const Viewport& viewport) {
  TargetSize size;
  if (!SizeForViewport(viewport, &size)) return;
  viewport_ = viewport;
  // A sleeping map has no buffers or session; the wake prepares them at the
  // latest size.
  if (asleep_) {
    size_ = size;
    return;
  }
  if (session_ != MLN_HANDLE_NULL &&
      size.physical_width == size_.physical_width &&
      size.physical_height == size_.physical_height &&
      size.extent.scale_factor == size_.extent.scale_factor) {
    return;
  }
  // A kept partial frame has the previous size.
  ReleaseKeptPartialFrame();

  if (auto* buffer_target = target_->AsBufferTarget()) {
    if (!buffer_target->PrepareBuffers(size)) {
      Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, "failed to allocate texture buffers");
      return;
    }
    // A demand armed before the resize could render into the replaced set
    // after its buffers are freed, so the barrier ends it first. A
    // replacement is refused while a frame is acquired, and the frames are
    // released while their textures exist. The map thread requests no frame
    // before the replacement, so the session renders no frame into the
    // replaced set.
    if (session_ != MLN_HANDLE_NULL && demand_outstanding_) EndDemands();
    ReleaseHeldFrames(true);
    buffers_.WithLock([buffer_target, this](int chosen) {
      buffer_target->SwapBuffersLocked(chosen);
      buffers_.ResetLocked();
    });
    notify_after_resize_at_ns_ = NowNs() + kResizeSettledNs;
    buffers_ready_ = true;
    // The armed demand's slot belongs to the replaced set.
    if (demand_outstanding_) demand_stale_ = true;
  }
  size_ = size;

  mln_diagnostic diagnostic = NewDiagnostic();
  if (session_ == MLN_HANDLE_NULL) {
    attach_pending_ = true;
    EnsureSession();
  } else if (size_.extent.scale_factor != map_scale_factor_) {
    ReattachAtNewScale();
  } else {
    // The previous textures are released already, so the replacement must
    // run before the session renders again.
    auto replaced = std::make_shared<Waiter>();
    mln_completion replace_done = Waiter::For(replaced);
    mln_status status =
        target_->SetTarget(session_, size_, {&replace_done, &diagnostic});
    if (status != MLN_STATUS_OK) {
      Waiter::Discard(replace_done);
      ReportStatus("set_target", status, &diagnostic);
      return;
    }
    ServiceUntil([&] { return replaced->Done(); });
    if (replaced->status != MLN_STATUS_OK) {
      Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
           ("set_target failed: " + replaced->diagnostic).c_str());
    }
  }
}

void MapTexture::EndDemands() {
  auto ended = std::make_shared<Waiter>();
  mln_completion barrier_done = Waiter::For(ended);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_render_session_barrier(session_, &barrier_done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    Waiter::Discard(barrier_done);
    ReportStatus("mln_render_session_barrier", status, &diagnostic);
    return;
  }
  ServiceUntil([&] { return ended->Done(); });
}

bool MapTexture::AttachSession() {
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_render_session_attach_options options{};
  options.size = sizeof(options);
  options.driver = MLN_RENDER_DRIVER_CALLER_GRAPHICS_THREAD;
  if (auto* buffer_target = target_->AsBufferTarget()) {
    options.producer_sync_kinds = buffer_target->ProducerSyncKinds();
  }
  const mln_wake wake{&MapTexture::OnWake, this, nullptr, MLN_HANDLE_NULL};
  options.frame_wake = wake;
  options.driver_work_wake = wake;
  auto attached = std::make_shared<Waiter>();
  mln_completion attach_done = Waiter::For(attached);
  mln_status status = target_->Attach(map_, size_, options, &session_,
                                      {&attach_done, &diagnostic});
  if (status != MLN_STATUS_OK) {
    Waiter::Discard(attach_done);
    session_ = MLN_HANDLE_NULL;
    ReportStatus("attach", status, &diagnostic);
    return false;
  }
  // A caller-graphics-thread session completes its attachment in driver
  // work that the map thread services.
  ServiceUntil([&] { return attached->Done(); });
  if (attached->status != MLN_STATUS_OK) {
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
         ("attach failed: " + attached->diagnostic).c_str());
    return false;
  }
  std::lock_guard lock(stats_mutex_);
  ++stats_.session_attachments;
  return true;
}

void MapTexture::EnsureSession() {
  if (session_ != MLN_HANDLE_NULL || asleep_ || size_.physical_width == 0) {
    attach_pending_ = false;
    return;
  }
  // A target task that gives the surface its window sets attach_pending_
  // again.
  if (auto* surface = target_->AsSurfaceTarget();
      surface != nullptr && !surface->CanPresent()) {
    return;
  }
  attach_pending_ = false;
  if (auto* buffer_target = target_->AsBufferTarget();
      buffer_target != nullptr && !buffers_ready_) {
    if (!buffer_target->PrepareBuffers(size_)) {
      Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, "failed to allocate texture buffers");
      return;
    }
    buffers_.WithLock([buffer_target, this](int) {
      buffer_target->SwapBuffersLocked(-1);
      buffers_.ResetLocked();
    });
    buffers_ready_ = true;
  }
  if (size_.extent.scale_factor != map_scale_factor_) {
    ReattachAtNewScale();
  } else {
    AttachSession();
  }
}

// The session's GPU memory and the display buffers are released; the map
// keeps its style, sources, overlays, feature state and camera (design D289).
// With `keep_displayed`, the frame Dart displays stays displayable (design
// D297 of the light-sleep-when-covered change). A sleep that keeps nothing
// after one that kept the displayed frame releases that frame.
void MapTexture::ApplySleep(bool keep_displayed) {
  if (asleep_) {
    if (keeps_displayed_ && !keep_displayed) {
      keeps_displayed_ = false;
      if (auto* buffer_target = target_->AsBufferTarget()) {
        buffers_.WithLock(
            [buffer_target](int) { buffer_target->ReleaseFallbackLocked(); });
      }
    }
    return;
  }
  asleep_ = true;
  keeps_displayed_ = keep_displayed;
  attach_pending_ = false;
  queries_wait_for_frame_ = true;
  holding_partial_ = false;
  DetachSession();
  if (auto* buffer_target = target_->AsBufferTarget()) {
    buffers_.WithLock([buffer_target, keep_displayed, this](int chosen) {
      buffer_target->ReleaseBuffersLocked(keep_displayed, chosen);
      buffers_.ResetLocked();
    });
    buffers_ready_ = false;
  } else {
    auto* surface = target_->AsSurfaceTarget();
    buffers_.WithLock([surface, keep_displayed, this](int chosen) {
      if (keep_displayed && chosen >= 0) surface->KeepImageLocked(chosen);
      buffers_.ResetLocked();
    });
  }
  notify_after_resize_at_ns_ = 0;
  waiting_for_buffer_.store(false);
  std::lock_guard lock(stats_mutex_);
  ++stats_.sleeps;
}

void MapTexture::ApplyWake() {
  if (!asleep_) return;
  asleep_ = false;
  keeps_displayed_ = false;
  attach_pending_ = true;
  // The new session lays out every source again; frames drawn before it has
  // are kept from Dart until the first full frame or the deadline (designs
  // D303 and D304 of the full-frame-after-wake change).
  int64_t timeout_ms = wake_full_frame_timeout_ms.load();
  if (timeout_ms < 0) timeout_ms = kWakeFullFrameTimeoutMs;
  holding_partial_ = true;
  hold_deadline_ns_ = NowNs() + timeout_ms * 1'000'000;
  EnsureSession();
}

// A session that lost its target fails, and stays failed after a target
// replacement, so the map thread detaches it and attaches a new one.
bool MapTexture::RecoverLostTarget() {
  if (session_ == MLN_HANDLE_NULL) return false;
  mln_render_session_snapshot snapshot{};
  snapshot.size = sizeof(snapshot);
  if (mln_render_session_get_snapshot(session_, &snapshot, nullptr) !=
          MLN_STATUS_OK ||
      snapshot.state != MLN_RENDER_SESSION_STATE_FAILED ||
      snapshot.failure_status != MLN_STATUS_TARGET_LOST) {
    return false;
  }
  DetachSession();
  return AttachSession();
}

void MapTexture::ReattachAtNewScale() {
  DetachSession();
  auto resized = std::make_shared<Waiter>();
  mln_completion resize_done = Waiter::For(resized);
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_map_resize(map_, size_.extent, &resize_done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    Waiter::Discard(resize_done);
    ReportStatus("mln_map_resize", status, &diagnostic);
  } else {
    resized->WaitFor(5'000'000'000);
    if (!resized->Done() || resized->status != MLN_STATUS_OK) {
      Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
           ("mln_map_resize failed: " + resized->diagnostic).c_str());
    }
  }
  map_scale_factor_ = size_.extent.scale_factor;
  attach_pending_ = true;
  EnsureSession();
}

void MapTexture::ApplyCamera() {
  auto update = commands_.TakeCamera();
  if (!update) return;
  const Camera& camera = update->camera;
  mln_camera_update camera_update{};
  camera_update.size = sizeof(camera_update);
  camera_update.mode = MLN_CAMERA_UPDATE_MODE_JUMP;
  camera_update.camera.size = sizeof(camera_update.camera);
  camera_update.camera.fields =
      MLN_CAMERA_OPTION_CENTER | MLN_CAMERA_OPTION_ZOOM | MLN_CAMERA_OPTION_BEARING;
  camera_update.camera.center = {camera.latitude, camera.longitude};
  camera_update.camera.zoom = camera.zoom;
  camera_update.camera.bearing = camera.bearing;
  // The completion reports the render update that includes the camera, which
  // a frame result's map_update_generation counts.
  int64_t seq = update->seq;
  int64_t set_at_ns = update->set_at_ns;
  mln_completion done = FunctionCompletion(
      [this, seq, set_at_ns](const mln_completion_result& result) {
        if (result.status == MLN_STATUS_OK) {
          std::lock_guard lock(camera_generations_mutex_);
          camera_generations_.push_back(
              {result.render_update_generation, seq, set_at_ns});
        }
        // After the generation is recorded, so that a frame that the waiting
        // map thread renders next is matched to this camera.
        cameras_completed_.fetch_add(1);
        Signal();
      });
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_map_update_camera(map_, &camera_update, &done, &diagnostic);
  if (status != MLN_STATUS_OK) {
    DiscardFunctionCompletion(done);
    ReportStatus("mln_map_update_camera", status, &diagnostic);
    return;
  }
  ++cameras_submitted_;
}

// A render before the camera's update is published renders the previous
// camera; on the iPhone that added one display frame of lag.
// The completion signals the wake, so the map thread waits without spinning.
// Every command completes, and a dispose also signals the wake.
void MapTexture::WaitForCamera() {
  bool waited = false;
  while (cameras_completed_.load() < cameras_submitted_ &&
         !commands_.DisposeQueued()) {
    WaitForWake(kIdleWaitMs);
    waited = true;
  }
  // The wait may have consumed a wake for other work, which the next
  // iteration of the loop then handles without waiting.
  if (waited) Signal();
}

namespace {

// The load failure of a glyph range, which stays the same for each failed
// attempt at the range, so that Dart reports it once.
std::string GlyphFailureMessage(const mln_runtime_event_glyphs& glyphs,
                                const std::string& error) {
  std::string fonts;
  for (size_t i = 0; i < glyphs.font_count; ++i) {
    if (i > 0) fonts += ", ";
    fonts += ViewOf(glyphs.font_stack[i]);
  }
  std::string message =
      glyphs.font_face
          ? "Failed to load the font file for font stack " + fonts
          : "Failed to load glyph range " + std::to_string(glyphs.first) +
                "-" + std::to_string(glyphs.last) + " for font stack " + fonts;
  return message + ": " + (error.empty() ? "unknown error" : error);
}

}  // namespace

void MapTexture::OnEvents(void* user_data, const mln_event_batch_view* events) {
  auto* self = static_cast<MapTexture*>(user_data);
  const auto* base = reinterpret_cast<const char*>(events->events);
  for (size_t i = 0; i < events->event_count; ++i) {
    const auto* event =
        reinterpret_cast<const mln_runtime_event*>(base + i * events->event_size);
    std::string message;
    if (event->message.size > 0) {
      message.assign(static_cast<const char*>(event->message.data),
                     event->message.size);
    }
    switch (event->type) {
      case MLN_RUNTIME_EVENT_MAP_STYLE_LOADED:
        // The map thread installs the overlays in the new style (design
        // D201) before it renders.
        self->style_loads_.fetch_add(1);
        self->Signal();
        self->Emit(MAP_TEXTURE_EVENT_STYLE_LOADED);
        break;
      case MLN_RUNTIME_EVENT_MAP_LOADING_FAILED:
        self->Emit(MAP_TEXTURE_EVENT_LOADING_FAILED,
                   message.empty() ? "map loading failed" : message.c_str());
        break;
      case MLN_RUNTIME_EVENT_MAP_RENDER_ERROR:
        self->Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
                   message.empty() ? "render error" : message.c_str());
        break;
      case MLN_RUNTIME_EVENT_MAP_IDLE:
        self->Emit(MAP_TEXTURE_EVENT_IDLE);
        break;
      case MLN_RUNTIME_EVENT_MAP_GLYPHS_ERROR:
        if (event->payload_type == MLN_RUNTIME_EVENT_PAYLOAD_GLYPHS) {
          self->Emit(MAP_TEXTURE_EVENT_LOADING_FAILED,
                     GlyphFailureMessage(event->payload.glyphs, message)
                         .c_str());
        }
        break;
      case MLN_RUNTIME_EVENT_MAP_CAMERA_WILL_CHANGE:
      case MLN_RUNTIME_EVENT_MAP_CAMERA_DID_CHANGE:
        if (event->payload_type == MLN_RUNTIME_EVENT_PAYLOAD_CAMERA_CHANGE) {
          self->last_camera_source_.store(
              static_cast<int32_t>(event->payload.camera_change.source));
        }
        self->camera_events_.fetch_add(1);
        self->Signal();
        break;
      default:
        break;
    }
  }
}

void MapTexture::MaybeRender() {
  if (demand_outstanding_ || session_ == MLN_HANDLE_NULL) return;

  // While paused, no demand is armed and ServiceDriver() renders nothing;
  // SetPaused(false) wakes the map thread to arm one.
  if (gate_.paused()) {
    std::lock_guard lock(stats_mutex_);
    ++stats_.paused_renders;
    return;
  }

  if (auto* surface = target_->AsSurfaceTarget()) {
    RenderIntoSurface(*surface);
    return;
  }
  if (kept_partial_slot_ >= 0 && IntervalRemainingNs() > 0) return;
  if (target_->AsBufferTarget()->RendersIntoBuffers()) {
    RenderIntoRing(*target_->AsBufferTarget());
  } else {
    RenderIntoBuffer(*target_->AsBufferTarget());
  }
}

// Normally the next frame renders only after Dart has chosen the latest one,
// and SelectNewest() signals the wake source to retry the render. While a
// frame takes longer than a display refresh interval, waiting would cost a
// whole refresh interval per frame, so the next frame renders right away; a
// frame Dart hasn't chosen yet is then replaced.
bool MapTexture::MayRender(bool* render_ahead) {
  bool latest_chosen = buffers_.LatestReadyChosen();
  *render_ahead = !latest_chosen && RenderAhead();
  if (latest_chosen || *render_ahead) return true;
  render_waited_for_display_ = true;
  {
    std::lock_guard lock(stats_mutex_);
    ++stats_.waits_for_display;
  }
  waiting_for_buffer_.store(true);
  // SelectNewest() may have run between the check and the store, and found no
  // wait to end.
  if (buffers_.LatestReadyChosen() && waiting_for_buffer_.exchange(false)) {
    Signal();
  }
  return false;
}

// Present() and SelectNewest() free held slots and then wake the map thread.
int MapTexture::AcquireSlot() {
  int index = buffers_.AcquireFree(-1);
  if (index < 0) {
    {
      std::lock_guard lock(stats_mutex_);
      ++stats_.skipped_renders;
    }
    waiting_for_buffer_.store(true);
  }
  return index;
}

void MapTexture::RecordRenderStart(int64_t start, bool render_ahead) {
  {
    std::lock_guard lock(stats_mutex_);
    if (render_ahead) ++stats_.render_ahead_frames;
    int64_t selected = selected_at_ns_.load();
    if (render_waited_for_display_ && selected != 0 && selected <= start) {
      ++stats_.present_to_render_count;
      stats_.present_to_render_total_ns += start - selected;
    }
  }
  render_waited_for_display_ = false;
}

// The slot is taken and made the session's target when the demand is armed,
// and the frame is published when its result arrives (HandleFrameResult).
void MapTexture::RenderIntoBuffer(BufferRenderTarget& target) {
  bool render_ahead = false;
  if (!MayRender(&render_ahead)) return;
  int index = AcquireSlot();
  if (index < 0) return;

  ArmDemand(index, render_ahead);
}

// The session chooses the slot among those whose frames the map thread
// doesn't hold, so the slot is known when the frame is acquired
// (HandleFrameResult).
void MapTexture::RenderIntoRing(BufferRenderTarget& target) {
  bool render_ahead = false;
  if (!MayRender(&render_ahead)) return;
  ReleaseHeldFrames(false);
  if (!FreeSlotAvailable()) return;
  ArmDemand(-1, render_ahead);
}

bool MapTexture::FreeSlotAvailable() {
  for (int i = 0; i < target_->slot_count(); ++i) {
    if (buffers_.slot(i) == BufferState::Slot::kFree) return true;
  }
  {
    std::lock_guard lock(stats_mutex_);
    ++stats_.skipped_renders;
  }
  waiting_for_buffer_.store(true);
  // Present() or SelectNewest() may have freed a slot between the check and
  // the store, and found no wait to end.
  for (int i = 0; i < target_->slot_count(); ++i) {
    if (buffers_.slot(i) == BufferState::Slot::kFree &&
        waiting_for_buffer_.exchange(false)) {
      Signal();
      break;
    }
  }
  return false;
}

// A surface target's session queues each frame on the surface, and the frame
// is published when its image arrives. Renders are paced to one per display
// refresh interval, not by Dart's choice: on Android a frame reaches Dart only
// after its image arrives, and Dart chooses it in the next Flutter frame, so
// waiting for the choice would cost a refresh interval per frame. A ready
// frame that Dart hasn't chosen is replaced.
void MapTexture::RenderIntoSurface(SurfaceRenderTarget& target) {
  if (!target.CanPresent()) return;
  if (IntervalRemainingNs() > 0) {
    if (!interval_wait_counted_) {
      interval_wait_counted_ = true;
      std::lock_guard lock(stats_mutex_);
      ++stats_.interval_waits;
    }
    return;
  }
  interval_wait_counted_ = false;
  int index = AcquireSlot();
  if (index < 0) return;
  buffers_.Expect(index, next_frame_id_);
  ArmDemand(index, false);
}

bool MapTexture::ArmDemand(int slot, bool render_ahead) {
  mln_frame_demand demand{};
  demand.size = sizeof(demand);
  // After a frame that asked for another without a map update, as during a
  // paint transition, the next frame renders unconditionally.
  // A surface target's session presents every frame it renders.
  demand.flags = repaint_wanted_ ? MLN_FRAME_DEMAND_FORCE
                                 : MLN_FRAME_DEMAND_WAIT_FOR_UPDATE;
  demand.token = ++demand_token_;
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_render_session_demand_frame(session_, &demand, &diagnostic);
  if (status != MLN_STATUS_OK) {
    if (slot >= 0) buffers_.Release(slot);
    if (!RecoverLostTarget()) {
      ReportStatus("mln_render_session_demand_frame", status, &diagnostic);
    }
    return false;
  }
  demand_outstanding_ = true;
  demand_slot_ = slot;
  demand_render_ahead_ = render_ahead;
  demand_stale_ = false;
  return true;
}

void MapTexture::ServiceDriver() {
  if (session_ == MLN_HANDLE_NULL) return;
  // While paused, the map thread submits no GPU work; the driver work waits
  // until rendering resumes. An armed frame demand that waits counts as a
  // render that the pause deferred.
  if (!gate_.TryBeginRender()) {
    if (demand_outstanding_) {
      std::lock_guard lock(stats_mutex_);
      ++stats_.paused_renders;
    }
    return;
  }
  RenderGateScope gate_scope(gate_);

  if (auto* surface = target_->AsSurfaceTarget()) {
    // The id goes with the next frame the session presents.
    if (demand_outstanding_ && !demand_stale_) {
      surface->WillRender(next_frame_id_);
    }
  }
  mln_diagnostic diagnostic = NewDiagnostic();
  int64_t start = NowNs();
  mln_status status =
      mln_render_session_service_driver_work(session_, &diagnostic);
  int64_t elapsed = NowNs() - start;
  if (status != MLN_STATUS_OK && status != MLN_STATUS_BUSY) {
    ReportStatus("mln_render_session_service_driver_work", status, &diagnostic);
  }
  DrainFrameResults(start, elapsed);
}

void MapTexture::DrainFrameResults(int64_t service_start, int64_t service_ns) {
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_render_frame_batch batch = MLN_HANDLE_NULL;
  mln_render_frame_batch_view view{};
  view.size = sizeof(view);
  mln_status status = mln_render_session_drain_frame_results(
      session_, &batch, &view, &diagnostic);
  if (status != MLN_STATUS_OK) {
    ReportStatus("mln_render_session_drain_frame_results", status, &diagnostic);
    return;
  }
  if (batch == MLN_HANDLE_NULL) return;
  const auto* base = reinterpret_cast<const char*>(view.results);
  for (size_t i = 0; i < view.result_count; ++i) {
    HandleFrameResult(*reinterpret_cast<const mln_render_frame_result*>(
                          base + i * view.result_size),
                      service_start, service_ns);
  }
  mln_render_frame_batch_release(batch);
}

namespace {

// Appends `text` to `out` as a JSON string.
void AppendJsonString(std::string& out, std::string_view text) {
  out += '"';
  for (char c : text) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      default:
        if (static_cast<unsigned char>(c) < 0x20) {
          char escaped[7];
          std::snprintf(escaped, sizeof(escaped), "\\u%04x", c);
          out += escaped;
        } else {
          out += c;
        }
    }
  }
  out += '"';
}

// The JSON array that MAP_TEXTURE_EVENT_QUERY_RESULT carries, from the
// features of a query's completion. The FFI's feature and state are JSON
// already, so nothing is parsed.
std::string QueryResultJson(const mln_completion_result& result) {
  std::string json = "[";
  const auto* base = static_cast<const char*>(result.value);
  for (size_t i = 0; i < result.value_count; ++i) {
    const auto& feature = *reinterpret_cast<const mln_rendered_feature*>(
        base + i * result.value_size);
    if (i > 0) json += ',';
    json += "{\"feature\":";
    json += ViewOf(feature.feature);
    // The FFI leaves an absent value empty.
    json += ",\"source\":";
    if (feature.source_id.size > 0) {
      AppendJsonString(json, ViewOf(feature.source_id));
    } else {
      json += "null";
    }
    json += ",\"sourceLayer\":";
    if (feature.source_layer_id.size > 0) {
      AppendJsonString(json, ViewOf(feature.source_layer_id));
    } else {
      json += "null";
    }
    json += ",\"state\":";
    if (feature.state.size > 0) {
      json += ViewOf(feature.state);
    } else {
      json += "{}";
    }
    json += '}';
  }
  json += ']';
  return json;
}

// The outcome of one query of a batch, written by its completion.
struct QueryOutcome {
  std::mutex mutex;
  bool done = false;
  int32_t status = MLN_STATUS_OK;
  std::string message;

  void Set(int32_t result_status, std::string result_message) {
    std::lock_guard lock(mutex);
    status = result_status;
    message = std::move(result_message);
    done = true;
  }

  bool Done() {
    std::lock_guard lock(mutex);
    return done;
  }
};

}  // namespace

// A query reads the last frame the session rendered when its driver work runs
// in a later service call, and any service call can render the armed demand's
// frame first. Ending the demand before converting keeps the converted
// geometry and the frame the query reads the same.
void MapTexture::RunQueries() {
  std::vector<RenderedQuery> queries;
  {
    std::lock_guard lock(queries_mutex_);
    if (queries_.empty()) return;
    // While paused, queries wait like renders, because a service call may
    // render. After a sleep they wait for a frame of the new session.
    if (session_ != MLN_HANDLE_NULL && gate_.paused()) return;
    if (queries_wait_for_frame_) return;
    // The frame that includes the feature state comes after the commands'
    // repaint. A command queued after this pass took the queue is applied in
    // a later pass.
    if (session_ != MLN_HANDLE_NULL &&
        (feature_state_applied_ < feature_state_queued_before_queries_ ||
         feature_state_completed_.load() < feature_state_submitted_ ||
         rendered_update_generation_ < feature_state_generation_.load())) {
      return;
    }
    queries.swap(queries_);
  }
  auto last_view = [this] {
    std::lock_guard lock(rendered_view_mutex_);
    return rendered_view_;
  };
  if (session_ == MLN_HANDLE_NULL || !last_view()) {
    for (const RenderedQuery& query : queries) {
      EmitQueryResult(query.request_id, MLN_STATUS_OK, "[]");
    }
    return;
  }
  if (!gate_.TryBeginRender()) {
    std::lock_guard lock(queries_mutex_);
    queries_.insert(queries_.begin(), std::make_move_iterator(queries.begin()),
                    std::make_move_iterator(queries.end()));
    return;
  }
  RenderGateScope gate_scope(gate_);

  if (demand_outstanding_) {
    uint64_t rendered = rendered_results_;
    bool repaint = repaint_wanted_;
    int64_t start = NowNs();
    EndDemands();
    DrainFrameResults(start, NowNs() - start);
    // The demand armed next renders as the ended one would have.
    if (rendered_results_ == rendered) repaint_wanted_ = repaint;
  }
  const RenderedView view = *last_view();

  std::vector<std::shared_ptr<QueryOutcome>> outcomes;
  for (const RenderedQuery& query : queries) {
    auto outcome = std::make_shared<QueryOutcome>();
    outcomes.push_back(outcome);
    if (query.layer_ids && query.layer_ids->empty()) {
      outcome->Set(MLN_STATUS_OK, "[]");
      continue;
    }
    // A map that owns its camera can be pitched (design D241).
    std::optional<ScreenBox> projected =
        owns_camera()
            ? MatrixScreenBounds(view, query.corners)
            : ScreenBounds(view.camera, view.width, view.height, query.corners);
    if (!projected) {
      outcome->Set(MLN_STATUS_OK, "[]");
      continue;
    }
    ScreenBox box = *projected;
    mln_rendered_query_geometry geometry{};
    geometry.size = sizeof(geometry);
    geometry.type = MLN_RENDERED_QUERY_GEOMETRY_TYPE_BOX;
    geometry.data.box = {{box.min.x, box.min.y}, {box.max.x, box.max.y}};
    mln_rendered_feature_query_options options{};
    options.size = sizeof(options);
    std::vector<mln_buffer_view> layer_ids;
    if (query.layer_ids) {
      for (const std::string& id : *query.layer_ids) layer_ids.push_back(View(id));
      options.fields |= MLN_RENDERED_FEATURE_QUERY_OPTION_LAYER_IDS;
      options.layer_ids = layer_ids.data();
      options.layer_id_count = layer_ids.size();
    }
    if (query.filter) options.filter = View(*query.filter);
    mln_completion done =
        FunctionCompletion([outcome](const mln_completion_result& result) {
          if (result.status == MLN_STATUS_OK) {
            outcome->Set(MLN_STATUS_OK, QueryResultJson(result));
          } else if (result.status == MLN_STATUS_TARGET_LOST) {
            outcome->Set(MLN_STATUS_OK, "[]");
          } else {
            outcome->Set(result.status, std::string(ViewOf(result.diagnostic)));
          }
        });
    mln_diagnostic diagnostic = NewDiagnostic();
    mln_status status = mln_render_session_query_rendered_features(
        session_, &geometry, &options, &done, &diagnostic);
    if (status != MLN_STATUS_OK) {
      DiscardFunctionCompletion(done);
      if (status == MLN_STATUS_INVALID_STATE) {
        outcome->Set(MLN_STATUS_OK, "[]");
      } else {
        outcome->Set(status, diagnostic.message);
      }
    }
  }
  ServiceUntil([&outcomes] {
    return std::all_of(outcomes.begin(), outcomes.end(),
                       [](const auto& outcome) { return outcome->Done(); });
  });
  for (size_t i = 0; i < queries.size(); ++i) {
    QueryOutcome& outcome = *outcomes[i];
    std::lock_guard lock(outcome.mutex);
    if (outcome.done) {
      EmitQueryResult(queries[i].request_id, outcome.status, outcome.message);
    } else {
      EmitQueryResult(queries[i].request_id, MLN_STATUS_NATIVE_ERROR,
                      "the query did not complete");
    }
  }
}

void MapTexture::EmitQueryResult(int64_t request_id, int32_t status,
                                 const std::string& message) {
  EmitRequestResult(MAP_TEXTURE_EVENT_QUERY_RESULT, request_id, status,
                    message.c_str());
}

void MapTexture::EmitRequestResult(int32_t type, int64_t request_id,
                                   int32_t status, const char* message) {
  std::lock_guard lock(callback_mutex_);
  if (callback_ == nullptr) return;
  auto* event =
      static_cast<map_texture_event*>(std::calloc(1, sizeof(map_texture_event)));
  event->handle = handle_;
  event->type = type;
  event->request_id = request_id;
  event->status = status;
  if (message != nullptr) event->message = strdup(message);
  callback_(event);
}

void MapTexture::HandleFrameResult(const mln_render_frame_result& result,
                                   int64_t service_start, int64_t service_ns) {
  if (result.disposition == MLN_RENDER_RESULT_RENDERED) {
    ++rendered_results_;
    // During the hold after a wake, queries wait for a published frame
    // (design D305 of the full-frame-after-wake change).
    if (!holding_partial_) queries_wait_for_frame_ = false;
    rendered_update_generation_ = result.map_update_generation;
    const mln_map_view& view = result.view;
    std::lock_guard lock(rendered_view_mutex_);
    rendered_mln_view_ = view;
    rendered_map_ = map_;
    rendered_view_ = RenderedView{CameraOf(view.camera),
                                  static_cast<double>(view.extent.width),
                                  static_cast<double>(view.extent.height),
                                  ProjectionOf(result.frame_projection).matrix};
  }
  if (!demand_outstanding_ || result.token != demand_token_) return;
  demand_outstanding_ = false;
  int index = demand_slot_;
  bool stale = demand_stale_;
  demand_slot_ = -1;
  demand_stale_ = false;

  // A demand armed before a resize may render the update of the new size
  // into a frame that isn't published. A demand that waits for an update would
  // then wait for one that doesn't come while the map is idle, so the next
  // demand renders unconditionally.
  // The frame of a stale demand isn't published: the map thread acquires it
  // and releases it at once.
  if (stale) {
    repaint_wanted_ = true;
    if (result.disposition == MLN_RENDER_RESULT_RENDERED) {
      if (auto* buffer_target = target_->AsBufferTarget()) {
        ReleaseFrame(AcquireNewestFrame(*buffer_target));
      }
    }
    return;
  }
  if (result.disposition != MLN_RENDER_RESULT_RENDERED) {
    if (index >= 0) buffers_.Release(index);
    repaint_wanted_ = false;
    if (result.disposition == MLN_RENDER_RESULT_TARGET_NOT_READY ||
        result.disposition == MLN_RENDER_RESULT_FAILED) {
      RecoverLostTarget();
    }
    return;
  }
  repaint_wanted_ = result.needs_repaint;
  // The frame of the copy path, which is released after its copy.
  mln_acquired_frame copied_frame = MLN_HANDLE_NULL;
  if (auto* buffer_target = target_->AsBufferTarget();
      buffer_target != nullptr && buffer_target->RendersIntoBuffers()) {
    index = HoldRenderedFrame(*buffer_target);
    if (index < 0) {
      // The frame isn't published, so the next demand renders again.
      repaint_wanted_ = true;
      return;
    }
  } else if (buffer_target != nullptr) {
    copied_frame = AcquireNewestFrame(*buffer_target);
    if (copied_frame == MLN_HANDLE_NULL) {
      buffers_.Release(index);
      repaint_wanted_ = true;
      return;
    }
  }

  RecordRenderStart(service_start, demand_render_ahead_);
  RecordRender(service_start, service_ns);
  FrameInfo info = RenderedFrameInfo(result);
  ground_.Record(map_, info.frame_id, result.view);
  {
    std::lock_guard lock(stats_mutex_);
    ++stats_.rendered_frames;
    if (result.needs_repaint) ++stats_.needs_repaint_frames;
  }

  if (auto* buffer_target = target_->AsBufferTarget()) {
    int64_t cost = service_ns;
    if (!buffer_target->RendersIntoBuffers()) {
      int64_t copy_start = NowNs();
      bool copied = buffer_target->CopyToBuffer(index);
      int64_t elapsed = NowNs() - copy_start;
      // The copy has completed, so the session may render into the texture.
      ReleaseFrame(copied_frame);
      cost += elapsed;
      {
        std::lock_guard lock(stats_mutex_);
        ++stats_.copy_count;
        stats_.copy_total_ns += elapsed;
        stats_.copy_max_ns = std::max(stats_.copy_max_ns, elapsed);
      }
      if (!copied) {
        buffers_.Release(index);
        Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, "failed to copy the frame");
        return;
      }
    }
    // Smoothed over about eight frames, so that one slow or fast frame
    // doesn't switch between pacing and rendering ahead.
    frame_cost_avg_ns_ =
        frame_cost_avg_ns_ == 0
            ? cost
            : frame_cost_avg_ns_ + (cost - frame_cost_avg_ns_) / 8;
  }

  if (holding_partial_) {
    if (result.mode == MLN_RENDER_MODE_PARTIAL) {
      KeepPartialFrame(index, info);
      return;
    }
    holding_partial_ = false;
    ReleaseKeptPartialFrame();
  }
  PublishFrame(index, info);
}

void MapTexture::PublishFrame(int index, const FrameInfo& info) {
  queries_wait_for_frame_ = false;
  if (target_->AsSurfaceTarget() != nullptr) {
    bool published = buffers_.Queue(index, info);
    // The listener may receive the image before the service call returns.
    if (published) {
      published_at_ns_.store(NowNs());
      RecordCameraLatency(info);
      Emit(MAP_TEXTURE_EVENT_FRAME_READY, nullptr, &info, 0, index);
    }
    return;
  }
  buffers_.Publish(index, info);
  published_at_ns_.store(NowNs());
  // Dart marks the slot's texture available when it chooses the frame.
  RecordCameraLatency(info);
  Emit(MAP_TEXTURE_EVENT_FRAME_READY, nullptr, &info, 0, index);
}

void MapTexture::KeepPartialFrame(int index, const FrameInfo& info) {
  ReleaseKeptPartialFrame();
  kept_partial_slot_ = index;
  kept_partial_info_ = info;
  std::lock_guard lock(stats_mutex_);
  ++stats_.wake_partial_frames_held;
}

void MapTexture::ReleaseKeptPartialFrame() {
  int slot = std::exchange(kept_partial_slot_, -1);
  if (slot < 0) return;
  if (held_frames_[slot] != MLN_HANDLE_NULL) {
    ReleaseFrame(held_frames_[slot]);
    held_frames_[slot] = MLN_HANDLE_NULL;
  }
  buffers_.Release(slot);
}

void MapTexture::EndHoldAtDeadline() {
  if (!holding_partial_ || NowNs() < hold_deadline_ns_) return;
  holding_partial_ = false;
  {
    std::lock_guard lock(stats_mutex_);
    ++stats_.wake_timeouts;
  }
  int slot = std::exchange(kept_partial_slot_, -1);
  if (slot >= 0) PublishFrame(slot, kept_partial_info_);
}

mln_acquired_frame MapTexture::AcquireNewestFrame(BufferRenderTarget& target) {
  mln_acquired_frame frame = MLN_HANDLE_NULL;
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status =
      mln_render_session_acquire_frame(session_, &frame, &diagnostic);
  if (status != MLN_STATUS_OK) {
    ReportStatus("mln_render_session_acquire_frame", status, &diagnostic);
    return MLN_HANDLE_NULL;
  }
  if (frame == MLN_HANDLE_NULL) return MLN_HANDLE_NULL;
  mln_gpu_sync sync{};
  sync.size = sizeof(sync);
  status = mln_acquired_frame_get_producer_sync(frame, &sync, &diagnostic);
  if (status != MLN_STATUS_OK) {
    ReportStatus("mln_acquired_frame_get_producer_sync", status, &diagnostic);
    ReleaseFrame(frame);
    return MLN_HANDLE_NULL;
  }
  if (!target.WaitForProducerSync(sync)) {
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
         ("can't wait for a producer sync of kind " +
          std::to_string(static_cast<int>(sync.kind)))
             .c_str());
    ReleaseFrame(frame);
    return MLN_HANDLE_NULL;
  }
  return frame;
}

// Flutter reads a buffer target's textures without a fence that a release can
// wait on. A frame is released when Flutter has presented a later frame and
// finished reading it, or when Flutter never read it, so its consumer work has
// completed (design D223).
void MapTexture::ReleaseFrame(mln_acquired_frame frame) {
  if (frame == MLN_HANDLE_NULL) return;
  mln_gpu_sync consumer{};
  consumer.size = sizeof(consumer);
  consumer.kind = MLN_GPU_SYNC_CPU_COMPLETE;
  mln_diagnostic diagnostic = NewDiagnostic();
  mln_status status = mln_acquired_frame_release(frame, &consumer, &diagnostic);
  if (status != MLN_STATUS_OK) {
    ReportStatus("mln_acquired_frame_release", status, &diagnostic);
  }
}

int MapTexture::HoldRenderedFrame(BufferRenderTarget& target) {
  // The session drops the rendered frames older than the newest, so the
  // acquired frame is the frame of this result.
  mln_acquired_frame newest = AcquireNewestFrame(target);
  if (newest == MLN_HANDLE_NULL) return -1;
  bool current = false;
  int slot = target.FrameSlot(newest, &current);
  // The session renders only into a slot whose frame the map thread doesn't
  // hold, and the map thread holds the frame of every slot that isn't free,
  // so the slot is free. Only the map thread takes a free slot.
  if (slot < 0 || !current || held_frames_[slot] != MLN_HANDLE_NULL ||
      buffers_.slot(slot) != BufferState::Slot::kFree ||
      buffers_.AcquireFree(slot) != slot) {
    ReleaseFrame(newest);
    Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
         "the session rendered into a slot that isn't free");
    return -1;
  }
  held_frames_[slot] = newest;
  return slot;
}

void MapTexture::ReleaseHeldFrames(bool all) {
  for (int i = 0; i < kMaxBufferCount; ++i) {
    if (held_frames_[i] == MLN_HANDLE_NULL) continue;
    if (!all && buffers_.slot(i) != BufferState::Slot::kFree) continue;
    ReleaseFrame(held_frames_[i]);
    held_frames_[i] = MLN_HANDLE_NULL;
  }
}

int64_t MapTexture::IntervalRemainingNs() {
  if (last_render_start_ns_ == 0) return 0;
  int64_t interval = display_interval_ns_.load();
  if (interval <= 0) interval = kDefaultIntervalNs;
  int64_t remaining = last_render_start_ns_ + interval - NowNs();
  return std::max<int64_t>(remaining, 0);
}

void MapTexture::RecordRender(int64_t start, int64_t elapsed) {
  std::lock_guard lock(stats_mutex_);
  if (last_render_start_ns_ != 0 &&
      start - last_render_start_ns_ < 100'000'000) {
    ++stats_.frame_cycle_count;
    stats_.frame_cycle_total_ns += start - last_render_start_ns_;
  }
  last_render_start_ns_ = start;
  // render_update_count counts the service calls that rendered a frame.
  ++stats_.render_update_count;
  stats_.render_update_total_ns += elapsed;
  stats_.render_update_max_ns = std::max(stats_.render_update_max_ns, elapsed);
}


FrameInfo MapTexture::RenderedFrameInfo(const mln_render_frame_result& result) {
  FrameInfo info;
  info.frame_id = next_frame_id_++;
  info.physical_width = size_.physical_width;
  info.physical_height = size_.physical_height;
  info.scale_factor = size_.extent.scale_factor;
  // The view that the frame drew. Its center longitude is unwrapped.
  info.camera = CameraOf(result.view.camera);
  info.projection = ProjectionOf(result.frame_projection);
  info.camera_source = last_camera_source_.load();
  info.map_update_generation = result.map_update_generation;
  {
    // The newest camera command whose generation the frame's update includes.
    // Older entries are no longer needed.
    std::lock_guard lock(camera_generations_mutex_);
    size_t newest = camera_generations_.size();
    for (size_t i = 0; i < camera_generations_.size(); ++i) {
      if (camera_generations_[i].generation <= result.map_update_generation) {
        newest = i;
      }
    }
    if (newest < camera_generations_.size()) {
      applied_seq_ = camera_generations_[newest].seq;
      applied_set_at_ns_ = camera_generations_[newest].set_at_ns;
      camera_generations_.erase(camera_generations_.begin(),
                                camera_generations_.begin() + newest);
    }
  }
  info.seq = applied_seq_;
  info.camera_set_at_ns = applied_set_at_ns_;
  return info;
}

bool MapTexture::RenderAhead() {
  switch (render_ahead_mode.load()) {
    case RenderAheadMode::kNever:
      return false;
    case RenderAheadMode::kAlways:
      return true;
    case RenderAheadMode::kAuto:
      break;
  }
  // Hysteresis: start rendering ahead when a frame costs more than a refresh
  // interval, and go back to pacing only when it costs less than 3/4 of one,
  // so that a frame cost close to the interval doesn't switch on every frame.
  int64_t interval = display_interval_ns_.load();
  if (interval <= 0) {
    rendering_ahead_ = false;
  } else if (frame_cost_avg_ns_ > interval) {
    rendering_ahead_ = true;
  } else if (frame_cost_avg_ns_ < interval * 3 / 4) {
    rendering_ahead_ = false;
  }
  return rendering_ahead_;
}

void MapTexture::Emit(int32_t type, const char* message,
                      const FrameInfo* frame, int64_t display_time_us,
                      int slot) {
  std::lock_guard lock(callback_mutex_);
  if (callback_ == nullptr) return;
  auto* event =
      static_cast<map_texture_event*>(std::calloc(1, sizeof(map_texture_event)));
  event->handle = handle_;
  event->type = type;
  if (frame != nullptr) {
    event->frame_id = static_cast<int64_t>(frame->frame_id);
    event->latitude = frame->camera.latitude;
    event->longitude = frame->camera.longitude;
    event->zoom = frame->camera.zoom;
    event->bearing = frame->camera.bearing;
    event->physical_width = static_cast<int32_t>(frame->physical_width);
    event->physical_height = static_cast<int32_t>(frame->physical_height);
    event->scale_factor = frame->scale_factor;
    event->display_time_us = display_time_us;
    event->slot = slot;
    event->seq = frame->seq;
    FillFrameView(*frame, &event->view);
  }
  if (message != nullptr) event->message = strdup(message);
  callback_(event);
}

void MapTexture::ReportStatus(const char* what, mln_status status,
                              const mln_diagnostic* diagnostic) {
  Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
       StatusMessage(what, status,
                     diagnostic != nullptr ? diagnostic->message : nullptr)
           .c_str());
}

void MapTexture::ReportInitStatus(const char* what, mln_status status,
                                  const mln_diagnostic* diagnostic) {
  init_error_ = StatusMessage(
      what, status, diagnostic != nullptr ? diagnostic->message : nullptr);
  Emit(MAP_TEXTURE_EVENT_RENDER_ERROR, init_error_.c_str());
}

mln_completion MapTexture::ReportingCompletion(
    const char* what,
    std::function<void(const mln_completion_result&)> on_success,
    std::function<void()> on_done) {
  return FunctionCompletion(
      [this, what, on_success = std::move(on_success),
       on_done = std::move(on_done)](const mln_completion_result& result) {
        if (result.status == MLN_STATUS_OK) {
          if (on_success) on_success(result);
          if (on_done) on_done();
          return;
        }
        std::string detail;
        if (result.diagnostic.size > 0) {
          detail.assign(static_cast<const char*>(result.diagnostic.data),
                        result.diagnostic.size);
        }
        Emit(MAP_TEXTURE_EVENT_RENDER_ERROR,
             StatusMessage(what, static_cast<mln_status>(result.status),
                           detail.c_str())
                 .c_str());
        if (on_done) on_done();
      });
}

}  // namespace map_texture
