// Tests of MapTexture with a surface render target (design D52) and its
// display slots (D130-D135), the display slots of a buffer target
// (D122-D126, D182 and D183), camera sequence numbers (D125, D181), the
// maximum size of the tile cache (D61-D63), the HTTP header rules (D81, D82),
// glyph load failures, the engine token of each map (D156 and D157 of the
// multiple-flutter-engines change), rendered feature queries and feature
// state, overlays, and maps that own their camera.
//
// The tests run MapTexture on the real MapLibre Native FFI with headless Metal
// targets (design D187 of the adopt-ffi-core-executor change): the surface
// target attaches a borrowed ring of one texture, whose frames the map thread
// never acquires, and the buffer target a borrowed ring of four textures.
// ffi_redirect.h directs the few calls whose arguments or failures the tests
// check to ffi_wrappers.mm.
#import <ImageIO/ImageIO.h>
#import <Metal/Metal.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <functional>
#include <future>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <sstream>
#include <string>
#include <thread>
#include <vector>

#include "ffi_wrappers.h"
#include "map_texture.h"
#include "map_texture_api.h"
#include "projection.h"
#include "render_target.h"

using map_texture::AsyncCall;
using map_texture::BufferRenderTarget;
using map_texture::MapTexture;
using map_texture::SurfaceRenderTarget;
using map_texture::TargetSize;
using map_texture::SleepKind;

namespace {

int failures = 0;

#define CHECK(condition)                                                 \
  do {                                                                   \
    if (!(condition)) {                                                  \
      std::fprintf(stderr, "%s:%d: CHECK failed: %s\n", __FILE__,        \
                   __LINE__, #condition);                                \
      ++failures;                                                        \
    }                                                                    \
  } while (false)

// Thrown by REQUIRE; main() reports the test as failed and runs the next.
struct TestStopped {};

// A CHECK whose failure ends the test, for a condition that the rest of the
// test depends on, such as a frame to read.
#define REQUIRE(condition)                                               \
  do {                                                                   \
    if (!(condition)) {                                                  \
      std::fprintf(stderr, "%s:%d: REQUIRE failed: %s\n", __FILE__,      \
                   __LINE__, #condition);                                \
      ++failures;                                                        \
      throw TestStopped{};                                               \
    }                                                                    \
  } while (false)

id<MTLDevice> Device() {
  static id<MTLDevice> device = MTLCreateSystemDefaultDevice();
  return device;
}

mln_gpu_device NewGpuDevice() {
  mln_gpu_device_descriptor descriptor{};
  descriptor.size = sizeof(descriptor);
  descriptor.kind = MLN_GPU_DEVICE_KIND_METAL;
  descriptor.data.metal.device = (__bridge void*)Device();
  mln_gpu_device wrapped = MLN_HANDLE_NULL;
  mln_gpu_device_wrap(&descriptor, &wrapped, nullptr);
  return wrapped;
}

// The GPU device of the surface targets, which wraps Device(), for the life of
// the process.
mln_gpu_device GpuDevice() {
  static mln_gpu_device device = NewGpuDevice();
  return device;
}

id<MTLTexture> NewRenderTexture(const TargetSize& size) {
  MTLTextureDescriptor* descriptor = [MTLTextureDescriptor
      texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                   width:size.physical_width
                                  height:size.physical_height
                               mipmapped:NO];
  descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
  descriptor.storageMode = MTLStorageModePrivate;
  return [Device() newTextureWithDescriptor:descriptor];
}

// A borrowed ring of `textures`, which `ring` stores; the call copies them.
mln_render_target RingTarget(const TargetSize& size, id<MTLTexture> const* textures,
                             size_t count, void** ring) {
  mln_render_target target{};
  target.size = sizeof(target);
  target.kind = MLN_RENDER_TARGET_KIND_METAL_BORROWED_TEXTURES;
  auto& borrowed = target.data.metal_borrowed_textures;
  borrowed.logical_size = size.logical_size();
  borrowed.physical_width = size.physical_width;
  borrowed.physical_height = size.physical_height;
  for (size_t i = 0; i < count; ++i) ring[i] = (__bridge void*)textures[i];
  borrowed.textures = ring;
  borrowed.texture_count = count;
  return target;
}

// A style without sources, so that the map renders without network access.
// Each call gives a different background color, so that loading it publishes
// a render update without a camera change.
std::string NextStyle() {
  static std::atomic<int> count{0};
  int n = ++count;
  char color[8];
  std::snprintf(color, sizeof(color), "#%02x%02x%02x", (n * 37) % 256,
                (n * 91) % 256, (n * 53) % 256);
  // Without a transition, loading it renders one frame.
  return std::string(R"({"version": 8, "transition": {"duration": 0, "delay": 0},)"
                     R"( "sources": {}, "layers": [)"
                     R"({"id": "background", "type": "background",)"
                     R"( "paint": {"background-color": ")") +
         color + R"("}}]})";
}

// A completion that releases the user data of `inner` without calling its
// callback, for an operation whose completion the core waits for in vain.
// Free it with DiscardDroppingCompletion if the FFI rejects the call, whose
// caller then releases the user data of `inner`.
mln_completion DroppingCompletion(const mln_completion& inner) {
  mln_completion dropped = inner;
  dropped.user_data = new mln_completion(inner);
  dropped.callback = [](void*, const mln_completion_result*) {};
  dropped.release_user_data = [](void* user_data) {
    auto* wrapped = static_cast<mln_completion*>(user_data);
    wrapped->release_user_data(wrapped->user_data);
    delete wrapped;
  };
  return dropped;
}

void DiscardDroppingCompletion(const mln_completion& dropped) {
  delete static_cast<mln_completion*>(dropped.user_data);
}

// A completion that passes the result of its operation to `inner` with the
// status `status`. Free it with DiscardFailingCompletion if the FFI rejects the
// call, whose caller then releases the user data of `inner`.
struct FailingUserData {
  mln_completion inner;
  mln_status status;
};

mln_completion FailingCompletion(const mln_completion& inner,
                                 mln_status status) {
  mln_completion failing = inner;
  failing.user_data = new FailingUserData{inner, status};
  failing.callback = [](void* user_data, const mln_completion_result* result) {
    auto* wrapped = static_cast<FailingUserData*>(user_data);
    static const char message[] = "the test failed the operation";
    mln_completion_result passed = *result;
    passed.status = wrapped->status;
    passed.diagnostic = {message, sizeof(message) - 1};
    wrapped->inner.callback(wrapped->inner.user_data, &passed);
  };
  failing.release_user_data = [](void* user_data) {
    auto* wrapped = static_cast<FailingUserData*>(user_data);
    wrapped->inner.release_user_data(wrapped->inner.user_data);
    delete wrapped;
  };
  return failing;
}

void DiscardFailingCompletion(const mln_completion& failing) {
  delete static_cast<FailingUserData*>(failing.user_data);
}

// A surface target with six slots that share one texture, on a borrowed ring
// of one Metal texture. The test plays the image listener: it passes the frame
// ids that WillRender recorded to MapTexture::OnFrameImage, and the target
// keeps the frame id as the slot's image.
class FakeSurfaceTarget : public SurfaceRenderTarget {
 public:
  int slot_count() const override {
    return map_texture::kChoiceReleasedBufferCount;
  }
  int64_t texture_id(int) const override { return 42; }

  // The pixel of the target's texture `dx` pixels east of its center, as
  // blue, green, red and alpha.
  std::array<uint8_t, 4> PixelAt(int dx) {
    id<MTLTexture> source = texture_;
    std::array<uint8_t, 4> pixel{};
    if (source == nil) return pixel;
    MTLTextureDescriptor* descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                     width:1
                                    height:1
                                 mipmapped:NO];
    descriptor.storageMode = MTLStorageModeShared;
    id<MTLTexture> copy = [Device() newTextureWithDescriptor:descriptor];
    static id<MTLCommandQueue> queue = [Device() newCommandQueue];
    id<MTLCommandBuffer> buffer = [queue commandBuffer];
    id<MTLBlitCommandEncoder> blit = [buffer blitCommandEncoder];
    [blit copyFromTexture:source
              sourceSlice:0
              sourceLevel:0
             sourceOrigin:MTLOriginMake(source.width / 2 + dx, source.height / 2, 0)
               sourceSize:MTLSizeMake(1, 1, 1)
                toTexture:copy
         destinationSlice:0
         destinationLevel:0
        destinationOrigin:MTLOriginMake(0, 0, 0)];
    [blit endEncoding];
    [buffer commit];
    [buffer waitUntilCompleted];
    [copy getBytes:pixel.data()
        bytesPerRow:4
         fromRegion:MTLRegionMake2D(0, 0, 1, 1)
        mipmapLevel:0];
    return pixel;
  }

  void WillRender(uint64_t frame_id) override;

  void FrameAvailable(int slot) override {
    std::lock_guard lock(mutex);
    pushed.push_back(images.count(slot) > 0 ? images[slot] : 0);
  }

  void SlotFreed(int slot) override {
    std::lock_guard lock(mutex);
    auto image = images.find(slot);
    if (image == images.end()) return;
    closed.push_back(image->second);
    images.erase(image);
  }

  mln_status Attach(mln_map map, const TargetSize& size,
                    const mln_render_attach_options& options,
                    const AsyncCall& call) override {
    attached_size = size;
    texture_ = NewRenderTexture(size);
    void* ring[1];
    mln_render_target target = RingTarget(size, &texture_, 1, ring);
    if (drop_attach_completion) {
      mln_completion dropped = DroppingCompletion(*call.completion);
      mln_status status = mln_map_attach_target(
          map, &target, GpuDevice(), &options, &dropped, call.diagnostic);
      if (status != MLN_STATUS_OK) DiscardDroppingCompletion(dropped);
      return status;
    }
    if (mln_status failure = attach_completion_status.exchange(MLN_STATUS_OK);
        failure != MLN_STATUS_OK) {
      mln_completion failing = FailingCompletion(*call.completion, failure);
      mln_status status = mln_map_attach_target(
          map, &target, GpuDevice(), &options, &failing, call.diagnostic);
      if (status != MLN_STATUS_OK) DiscardFailingCompletion(failing);
      return status;
    }
    return mln_map_attach_target(map, &target, GpuDevice(), &options,
                                 call.completion, call.diagnostic);
  }

  void ReleaseDevice() override { ++device_releases; }

  mln_status SetTarget(mln_map map, const TargetSize& size,
                       const AsyncCall& call) override {
    ++set_targets;
    if (refuse_set_target) return MLN_STATUS_INVALID_STATE;
    attached_size = size;
    texture_ = NewRenderTexture(size);
    void* ring[1];
    mln_render_target target = RingTarget(size, &texture_, 1, ring);
    if (fail_service_after_set_target) {
      ffi_wrappers::FailServiceCalls(MLN_STATUS_NATIVE_ERROR, 1);
    }
    if (drop_set_target_completion) {
      mln_completion dropped = DroppingCompletion(*call.completion);
      mln_status status =
          mln_map_set_target(map, &target, &dropped, call.diagnostic);
      if (status != MLN_STATUS_OK) DiscardDroppingCompletion(dropped);
      return status;
    }
    if (!log_calls && set_target_completion_status == MLN_STATUS_OK) {
      return mln_map_set_target(map, &target, call.completion,
                                call.diagnostic);
    }
    if (log_calls) Log("set_target");
    // Logs the completion, and applies the failure that the test set, before
    // passing the result on to the core's.
    struct Wrapped {
      FakeSurfaceTarget* target;
      mln_completion inner;
    };
    auto* wrapped = new Wrapped{this, *call.completion};
    mln_completion completion = *call.completion;
    completion.user_data = wrapped;
    completion.callback = [](void* user_data,
                             const mln_completion_result* result) {
      auto* wrapped = static_cast<Wrapped*>(user_data);
      FakeSurfaceTarget* target = wrapped->target;
      if (target->log_calls) target->Log("set_target done");
      mln_completion_result passed = *result;
      if (mln_status status = target->set_target_completion_status;
          status != MLN_STATUS_OK) {
        static const char message[] = "the test failed the replacement";
        passed.status = status;
        passed.diagnostic = {message, sizeof(message) - 1};
      }
      wrapped->inner.callback(wrapped->inner.user_data, &passed);
    };
    completion.release_user_data = [](void* user_data) {
      auto* wrapped = static_cast<Wrapped*>(user_data);
      wrapped->inner.release_user_data(wrapped->inner.user_data);
      delete wrapped;
    };
    mln_status status =
        mln_map_set_target(map, &target, &completion, call.diagnostic);
    // The caller releases its own completion's user data.
    if (status != MLN_STATUS_OK) delete wrapped;
    return status;
  }

  void WillResize(const TargetSize& size) override {
    will_resize_width = size.physical_width;
  }

  bool CanPresent() const override { return can_present.load(); }

  void ReleaseSurfaces() override { surfaces_released = true; }

  void Unregister() override {
    unregistered = true;
    ++unregister_calls;
  }

  // As the Android target does: the window goes at a sleep, and comes back
  // through a target task at a wake.
  void WillSleep(SleepKind kind, int) override {
    ++will_sleep;
    last_sleep_kind = kind;
    can_present = false;
  }
  void WillWake() override;

  void KeepImageLocked(int slot) override {
    std::lock_guard lock(mutex);
    auto image = images.find(slot);
    if (image == images.end()) return;
    kept_image = image->second;
    images.erase(image);
  }

  std::atomic<int> will_sleep{0};
  std::atomic<int> will_wake{0};
  std::atomic<SleepKind> last_sleep_kind{SleepKind::kAwake};
  // The frame id of the image a sleep kept, or 0.
  std::atomic<uint64_t> kept_image{0};

  // Set when the last target released its surfaces and unregistered; read
  // after dispose has destroyed the target.
  static inline std::atomic<bool> surfaces_released{false};
  static inline std::atomic<bool> unregistered{false};
  static inline std::atomic<int> unregister_calls{0};

  std::atomic<bool> can_present{true};
  std::atomic<int> set_targets{0};
  std::atomic<uint32_t> will_resize_width{0};
  TargetSize attached_size{};

  // Whether WillRender delivers the frame's image at once.
  std::atomic<bool> deliver_early{false};
  // WillRender sleeps `slow_frame_ms` before the service call that renders
  // frame `slow_frame`, as a frame that compiles a shader would take.
  std::atomic<uint64_t> slow_frame{0};
  std::atomic<int> slow_frame_ms{0};

  // While set, `calls` records each WillRender as "will_render <id>", and
  // each SetTarget as "set_target" and its completion as "set_target done",
  // in order.
  std::atomic<bool> log_calls{false};
  // While set, SetTarget returns MLN_STATUS_INVALID_STATE without starting a
  // replacement.
  std::atomic<bool> refuse_set_target{false};
  // While set, the service call that follows a SetTarget fails, so the
  // replacement's completion doesn't run.
  std::atomic<bool> fail_service_after_set_target{false};
  // While not MLN_STATUS_OK, a replacement completes with this status.
  std::atomic<mln_status> set_target_completion_status{MLN_STATUS_OK};
  // While set, the core never learns that an attach or a replacement
  // completed: the FFI runs the operation, and the completion that the core
  // passed is released without its callback.
  std::atomic<bool> drop_attach_completion{false};
  // Unless MLN_STATUS_OK, the next attach completes with this status.
  std::atomic<mln_status> attach_completion_status{MLN_STATUS_OK};
  std::atomic<int> device_releases{0};
  std::atomic<bool> drop_set_target_completion{false};
  std::vector<std::string> Calls() {
    std::lock_guard lock(mutex);
    return calls;
  }

  std::mutex mutex;
  std::vector<std::string> calls;
  // The frame ids passed to WillRender, in order, each once. The map thread
  // passes the armed frame's id before every service call (design D184).
  std::vector<uint64_t> will_render;
  // The test clock at the first WillRender of each frame id.
  std::vector<int64_t> render_starts;
  // The frame id of the image each slot keeps.
  std::map<int, uint64_t> images;
  // The frame ids of the images given to Flutter, and of those released.
  std::vector<uint64_t> pushed;
  std::vector<uint64_t> closed;

 private:
  void Log(std::string call) {
    std::lock_guard lock(mutex);
    calls.push_back(std::move(call));
  }

  id<MTLTexture> texture_ = nil;
};

// A copy-free buffer target with four slots, on a borrowed ring of four Metal
// textures (design D182). Its buffers are the slot indexes plus one; the
// fallback is 100.
class FakeBufferTarget : public BufferRenderTarget {
 public:
  int slot_count() const override { return map_texture::kBufferCount; }
  int64_t texture_id(int slot) const override { return 50 + slot; }

  mln_status Attach(mln_map map, const TargetSize& size,
                    const mln_render_attach_options& options,
                    const AsyncCall& call) override {
    Ring ring{};
    mln_render_target target =
        RingTarget(size, current_.data(), current_.size(), ring.data());
    {
      std::lock_guard lock(mutex);
      attach_devices.push_back(WrapDevice());
      session_end_calls_at_attach = ffi_wrappers::SessionEndCalls();
    }
    return mln_map_attach_target(map, &target, gpu_device_, &options,
                                 call.completion, call.diagnostic);
  }
  void ReleaseDevice() override {
    if (gpu_device_ == MLN_HANDLE_NULL) return;
    ffi_wrappers::Note("release device");
    device_release_status = mln_handle_dispose(gpu_device_, nullptr);
    gpu_device_ = MLN_HANDLE_NULL;
  }
  mln_status SetTarget(mln_map map, const TargetSize& size,
                       const AsyncCall& call) override {
    Ring ring{};
    mln_render_target target =
        RingTarget(size, current_.data(), current_.size(), ring.data());
    return mln_map_set_target(map, &target, call.completion, call.diagnostic);
  }
  void Unregister() override {}

  bool PrepareBuffers(const TargetSize& size) override {
    for (auto& texture : prepared_) {
      texture = NewRenderTexture(size);
      if (texture == nil) return false;
    }
    return true;
  }
  void SwapBuffersLocked(int chosen) override {
    has_fallback = chosen >= 0 || has_fallback.load();
    current_ = prepared_;
    for (auto& texture : prepared_) texture = nil;
  }
  void* CopyBufferLocked(int index) override {
    if (index >= 0) return reinterpret_cast<void*>(intptr_t{index + 1});
    return has_fallback ? reinterpret_cast<void*>(intptr_t{100}) : nullptr;
  }
  void ReleaseFallbackLocked() override { has_fallback = false; }
  bool CopyToBuffer(int) override { return true; }
  bool RendersIntoBuffers() const override { return true; }

  // Map thread, when it acquires a frame: counts frames in a slot that the
  // test records as held by Dart.
  int FrameSlot(mln_acquired_frame frame, bool* out_current) override {
    mln_acquired_frame_texture texture{};
    texture.size = sizeof(texture);
    mln_acquired_frame_info info{};
    info.size = sizeof(info);
    if (mln_acquired_frame_get_texture(frame,
                                       MLN_ACQUIRED_FRAME_TEXTURE_KIND_METAL,
                                       &texture, nullptr) != MLN_STATUS_OK ||
        mln_acquired_frame_get_info(frame, &info, nullptr) != MLN_STATUS_OK ||
        info.slot >= current_.size()) {
      return -1;
    }
    *out_current =
        texture.data.metal.texture == (__bridge void*)current_[info.slot];
    std::lock_guard lock(mutex);
    if (held.count(static_cast<int>(info.slot)) > 0) ++renders_into_held;
    frame_slots[frame] = static_cast<int>(info.slot);
    return static_cast<int>(info.slot);
  }

  void FrameAvailable(int slot) override {
    std::lock_guard lock(mutex);
    available.push_back(slot);
  }
  void FrameAvailable() override {}
  void ReleaseBuffersLocked(bool keep_displayed, int chosen) override {
    {
      std::lock_guard lock(mutex);
      session_end_calls_at_release = ffi_wrappers::SessionEndCalls();
    }
    ++buffer_releases;
    if (keep_displayed && chosen >= 0) {
      has_fallback = true;
    } else if (!keep_displayed) {
      has_fallback = false;
    }
    for (auto& texture : current_) texture = nil;
    ReleaseDevice();
  }
  void WillSleep(SleepKind kind, int displayed_slot) override {
    ++will_sleep;
    last_sleep_kind = kind;
    last_displayed_slot = displayed_slot;
  }
  void WillWake() override { ++will_wake; }

  std::atomic<int> buffer_releases{0};
  std::atomic<int> will_sleep{0};
  std::atomic<int> will_wake{0};
  std::atomic<SleepKind> last_sleep_kind{SleepKind::kAwake};
  std::atomic<int> last_displayed_slot{-1};

  std::mutex mutex;
  // The slots the test has chosen and not seen freed.
  std::set<int> held;
  int renders_into_held = 0;
  // The slot of each frame that the map thread acquired.
  std::map<mln_acquired_frame, int> frame_slots;
  // The slots marked available by Select, in order.
  std::vector<int> available;
  std::atomic<bool> has_fallback{false};
  // ffi_wrappers::SessionEndCalls() at the last ReleaseBuffersLocked.
  std::vector<std::string> session_end_calls_at_release;
  // The GPU device of each attachment, and ffi_wrappers::SessionEndCalls() at
  // the last one.
  std::vector<mln_gpu_device> attach_devices;
  std::vector<std::string> session_end_calls_at_attach;
  std::atomic<mln_status> device_release_status{MLN_STATUS_NOT_FOUND};
  std::vector<std::string> SessionEndCallsAtRelease() {
    std::lock_guard lock(mutex);
    return session_end_calls_at_release;
  }

 private:
  using Ring = std::array<void*, map_texture::kBufferCount>;

  mln_gpu_device WrapDevice() {
    if (gpu_device_ == MLN_HANDLE_NULL) gpu_device_ = NewGpuDevice();
    return gpu_device_;
  }

  mln_gpu_device gpu_device_ = MLN_HANDLE_NULL;
  std::array<id<MTLTexture>, map_texture::kBufferCount> current_{};
  std::array<id<MTLTexture>, map_texture::kBufferCount> prepared_{};
};

// Whether the next map gets a buffer target instead of a surface target.
bool use_buffer_target = false;

// The engine tokens that the fake platform has a texture registry for, and
// the token that the last render target was created with.
constexpr int64_t kEngine = 7;
constexpr int64_t kOtherEngine = 8;
int64_t last_engine = 0;

// The target and owner of the last map created.
FakeSurfaceTarget* last_target = nullptr;
FakeBufferTarget* last_buffer_target = nullptr;
std::weak_ptr<MapTexture> last_owner;

// Events received through the callback.
struct Event {
  int32_t type;
  int64_t frame_id;
  double zoom;
  int32_t physical_width;
  int64_t display_time_us;
  std::string message;
  int32_t slot;
  int64_t seq;
  int64_t request_id;
  int32_t status;
  double latitude = 0;
  double longitude = 0;
  map_texture_frame_view view{};
  double bearing = 0;
  std::string id;
  int32_t notch_axis = 0;
  int32_t notch_kind = 0;
  double notch_value = 0;
};
std::mutex events_mutex;
std::vector<Event> events;

void OnEvent(map_texture_event* event) {
  if (event->type == MAP_TEXTURE_EVENT_FRAME_READY) {
    ffi_wrappers::Note("ready " + std::to_string(event->slot));
  }
  {
    std::lock_guard lock(events_mutex);
    events.push_back({event->type, event->frame_id, event->zoom,
                      event->physical_width, event->display_time_us,
                      event->message == nullptr ? "" : event->message,
                      event->slot, event->seq, event->request_id,
                      event->status, event->latitude, event->longitude,
                      event->view, event->bearing,
                      event->id == nullptr ? "" : event->id,
                      event->notch_axis, event->notch_kind,
                      event->notch_value});
  }
  map_texture_event_free(event);
}

// The port that the tests pass to map_texture_create().
constexpr int64_t kEventPort = 1;

// While set, FakePost refuses every message, as Dart_PostCObject does for a
// closed port.
std::atomic<bool> posts_refused{false};

// The end messages (MAP_TEXTURE_DART_COBJECT_NULL) received, and the number
// of events received before the last one. Guarded by events_mutex.
int end_messages = 0;
size_t events_before_end = 0;

// Stands in for NativeApi.postCObject (design D581 of the
// post-events-without-isolate-entry change).
int8_t FakePost(int64_t port, map_texture_dart_cobject* message) {
  CHECK(port == kEventPort);
  if (posts_refused.load()) return 0;
  if (message->type == MAP_TEXTURE_DART_COBJECT_NULL) {
    std::lock_guard lock(events_mutex);
    ++end_messages;
    events_before_end = events.size();
    return 1;
  }
  CHECK(message->type == MAP_TEXTURE_DART_COBJECT_INT64);
  OnEvent(reinterpret_cast<map_texture_event*>(message->value.as_int64));
  return 1;
}

// The messages of the load failures received.
std::vector<std::string> LoadFailures() {
  std::lock_guard lock(events_mutex);
  std::vector<std::string> messages;
  for (const auto& event : events) {
    if (event.type == MAP_TEXTURE_EVENT_LOADING_FAILED) {
      messages.push_back(event.message);
    }
  }
  return messages;
}

std::vector<Event> EventsOfType(int32_t type) {
  std::lock_guard lock(events_mutex);
  std::vector<Event> frames;
  for (const auto& event : events) {
    if (event.type == type) frames.push_back(event);
  }
  return frames;
}

std::vector<Event> FrameEvents() {
  return EventsOfType(MAP_TEXTURE_EVENT_FRAME_DISPLAYED);
}

std::vector<Event> ReadyEvents() {
  return EventsOfType(MAP_TEXTURE_EVENT_FRAME_READY);
}

bool WaitFor(const std::function<bool()>& condition);

// The newest frame-ready event, waiting up to five seconds for the first;
// ends the test when there is none. A frame reports ready when its image
// arrives, which can be after Settled() returns.
Event NewestReady() {
  REQUIRE(WaitFor([] { return !ReadyEvents().empty(); }));
  return ReadyEvents().back();
}

// Dart's choice of the newest finished frame (design D140). Returns the
// status, and the chosen frame in `out` if one was chosen.
// Chooses the newest frame, and records a frame that the choice displays as
// a displayed event, as Dart does (design D580 of the
// post-events-without-isolate-entry change).
int32_t SelectNewest(int64_t handle, map_texture_frame* out = nullptr) {
  map_texture_frame frame{};
  int32_t status = map_texture_select_newest(handle, &frame);
  if (status == MAP_TEXTURE_OK && frame.displayed) {
    std::lock_guard lock(events_mutex);
    events.push_back({MAP_TEXTURE_EVENT_FRAME_DISPLAYED, frame.frame_id,
                      frame.zoom, frame.physical_width, -1, "", frame.slot,
                      frame.seq, 0, 0, frame.latitude, frame.longitude,
                      frame.view, frame.bearing});
  }
  if (out != nullptr) *out = frame;
  return status;
}

// The tasks that the core posted to the platform thread, which the test
// runs.
std::mutex platform_tasks_mutex;
std::vector<std::function<void()>> platform_tasks;

void RunPlatformTasks() {
  std::vector<std::function<void()>> tasks;
  {
    std::lock_guard lock(platform_tasks_mutex);
    tasks.swap(platform_tasks);
  }
  for (auto& task : tasks) task();
}

// Finishes the release of every disposed map, as the platform thread would.
void FinishReleases() {
  CHECK(map_texture_wait_for_releases_for_testing(30'000) == 1);
  RunPlatformTasks();
}

// Waits up to five seconds for `condition`.
bool WaitFor(const std::function<bool()>& condition) {
  auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(5);
  while (std::chrono::steady_clock::now() < deadline) {
    if (condition()) return true;
    std::this_thread::sleep_for(std::chrono::milliseconds(1));
  }
  return condition();
}

void Sleep(int ms) {
  std::this_thread::sleep_for(std::chrono::milliseconds(ms));
}

map_texture_stats Stats(int64_t handle) {
  map_texture_stats stats{};
  map_texture_get_stats(handle, &stats);
  return stats;
}

// Publishes a render update without a camera change, as a tile load would:
// loads a style with another background color.
void QueueRenderUpdate(int64_t handle) {
  map_texture_load_style_json(handle, NextStyle().c_str());
}

// Waits up to 10 seconds until the map has rendered `frames` frames and the
// map thread reports that it is at rest, so that a test counts from a settled
// map.
bool Settled(int64_t handle, int64_t frames) {
  auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(10);
  int64_t rendered = 0;
  int32_t at_rest = 0;
  while (std::chrono::steady_clock::now() < deadline) {
    rendered = Stats(handle).rendered_frames;
    at_rest = rendered >= frames ? map_texture_at_rest_for_testing(handle) : 0;
    if (rendered >= frames && at_rest == 1) return true;
    Sleep(1);
  }
  std::fprintf(stderr,
               "Settled(%lld, %lld) gave up after 10 s: %lld frames rendered, "
               "last rest probe %d, %zu frames ready\n",
               static_cast<long long>(handle), static_cast<long long>(frames),
               static_cast<long long>(rendered), at_rest, ReadyEvents().size());
  return false;
}

// Sets `error` to the message of map_texture_create().
int64_t CreateMapWithRules(const std::vector<const char*>& strings,
                           const std::vector<int32_t>& counts,
                           std::string* error = nullptr,
                           int64_t engine = kEngine) {
  // The map thread of a map that the last test disposed may still record
  // calls.
  FinishReleases();
  ffi_wrappers::Reset();
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  char* message = nullptr;
  int64_t handle = map_texture_create(
      engine, 2.0, 1, kEventPort, FakePost, strings.empty() ? nullptr : strings.data(),
      counts.empty() ? nullptr : counts.data(),
      static_cast<int32_t>(counts.size()), nullptr, nullptr, nullptr, -1, &message);
  CHECK((handle > 0) == (message == nullptr));
  if (error != nullptr) *error = message == nullptr ? "" : message;
  map_texture_string_free(message);
  return handle;
}

// Creates a map, and with `style`, loads a style that renders without network
// access.
int64_t CreateMap(bool style = true) {
  int64_t handle = CreateMapWithRules({}, {});
  CHECK(handle > 0);
  if (style) map_texture_load_style_json(handle, NextStyle().c_str());
  return handle;
}

// The image listener's part: delivers the image of frame `frame_id`, and
// returns whether the map published it.
bool DeliverImage(uint64_t frame_id) {
  auto owner = last_owner.lock();
  FakeSurfaceTarget* target = last_target;
  return owner->OnFrameImage(frame_id, [target, frame_id](int slot) {
    std::lock_guard lock(target->mutex);
    target->images[slot] = frame_id;
  });
}

// A clock the test advances, when a test installs it.
std::atomic<int64_t> fake_now{0};
std::atomic<bool> fake_clock{false};
int64_t FakeNow() { return fake_now.load(); }

void FakeSurfaceTarget::WillWake() {
  ++will_wake;
  auto owner = last_owner.lock();
  if (!owner) return;
  owner->RunTargetTask(
      [this](bool, const TargetSize&) { can_present = true; },
      /*wait=*/false);
}

void FakeSurfaceTarget::WillRender(uint64_t frame_id) {
  if (log_calls) Log("will_render " + std::to_string(frame_id));
  {
    std::lock_guard lock(mutex);
    if (!will_render.empty() && will_render.back() == frame_id) return;
    will_render.push_back(frame_id);
    render_starts.push_back(fake_clock ? FakeNow() : 0);
  }
  if (frame_id == slow_frame.load()) Sleep(slow_frame_ms.load());
  if (!deliver_early) return;
  // Delivers the image before the service call returns, as the listener can
  // on a device.
  auto owner = last_owner.lock();
  if (!owner) return;
  bool kept = owner->OnFrameImage(frame_id, [this, frame_id](int slot) {
    std::lock_guard lock(mutex);
    images[slot] = frame_id;
  });
  CHECK(kept);
}

// Plays the image listener and Dart for a surface map while it lives: it
// delivers the image of each frame the map has queued, and chooses the
// newest ready frame.
class SurfaceDart {
 public:
  explicit SurfaceDart(int64_t handle)
      : handle_(handle), thread_([this] { Run(); }) {}
  ~SurfaceDart() {
    stop_ = true;
    thread_.join();
  }

 private:
  void Run() {
    uint64_t delivered = 0;
    int64_t chosen = 0;
    while (!stop_) {
      // Frame k is queued once k frames have rendered.
      uint64_t rendered = static_cast<uint64_t>(Stats(handle_).rendered_frames);
      while (delivered < rendered) DeliverImage(++delivered);
      auto ready = ReadyEvents();
      if (!ready.empty() && ready.back().frame_id > chosen) {
        chosen = ready.back().frame_id;
        SelectNewest(handle_);
      }
      std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
  }

  const int64_t handle_;
  std::atomic<bool> stop_{false};
  std::thread thread_;
};

void SurfaceFrameIsReportedWithoutDisplayTime() {
  int64_t handle = CreateMap();
  {
    SurfaceDart dart(handle);
    map_texture_set_camera(handle, 51.5, -0.1, 12.5, 0, 1);
    map_texture_resize(handle, 200, 100, 2.0);
    CHECK(last_target->will_resize_width.load() == 400);
    CHECK(WaitFor([] { return !FrameEvents().empty(); }));
    REQUIRE(Settled(handle, 1));
  }
  auto frames = FrameEvents();
  CHECK(frames[0].display_time_us == -1);
  CHECK(frames[0].physical_width == 400);
  CHECK(frames[0].zoom == 12.5);
  CHECK(last_target->attached_size.physical_height == 200);
  // A surface target has no display buffers for Flutter to take.
  auto owner = last_owner.lock();
  CHECK(owner->Present(0) == nullptr);
  auto stats = Stats(handle);
  CHECK(stats.rendered_frames >= 1);
  CHECK(stats.presented_frames >= 1);
  CHECK(stats.copy_count == 0);
  owner.reset();
  FakeSurfaceTarget::surfaces_released = false;
  FakeSurfaceTarget::unregistered = false;
  map_texture_dispose(handle);
  FinishReleases();
  CHECK(FakeSurfaceTarget::surfaces_released.load());
  CHECK(FakeSurfaceTarget::unregistered.load());
}

void NoRenderWithoutSurface() {
  int64_t handle = CreateMap();
  last_target->can_present = false;
  map_texture_resize(handle, 100, 100, 2.0);
  Sleep(300);
  CHECK(Stats(handle).rendered_frames == 0);
  // Without a surface the map attaches no session (design D291 of the
  // sleep-maps-when-hidden change).
  CHECK(Stats(handle).session_attachments == 0);
  // The surface returns through a target task, after which the map attaches
  // a session and renders the pending frame.
  auto owner = last_owner.lock();
  FakeSurfaceTarget* target = last_target;
  std::thread::id task_thread;
  owner->RunTargetTask(
      [&](bool attached, const TargetSize& size) {
        task_thread = std::this_thread::get_id();
        CHECK(!attached);
        CHECK(size.physical_width == 200);
        target->can_present = true;
      },
      /*wait=*/true);
  CHECK(task_thread != std::thread::id());
  CHECK(task_thread != std::this_thread::get_id());
  CHECK(WaitFor([handle] { return Stats(handle).rendered_frames >= 1; }));
  // A task after the first frame renders again only when it replaces the
  // target, which makes the session run the waiting demand again; this fake
  // surface has no target to replace.
  owner.reset();
  map_texture_dispose(handle);
}

void TaskWaitEndsAtDispose() {
  int64_t handle = CreateMap();
  auto owner = last_owner.lock();
  map_texture_dispose(handle);
  FinishReleases();
  // The map thread has stopped, so the task never runs; the wait ends.
  bool ran = false;
  owner->RunTargetTask([&](bool, const TargetSize&) { ran = true; },
                       true);
  CHECK(!ran);
}

// Designs D53 and D134.
void RendersArePacedByRefreshInterval() {
  fake_now = 1'000'000'000;
  fake_clock = true;
  map_texture::SetClockForTesting(FakeNow);
  int64_t handle = CreateMap();
  map_texture_set_display_refresh_rate(handle, 120);
  constexpr int64_t kInterval = 1'000'000'000 / 120;
  map_texture_resize(handle, 100, 100, 2.0);
  // If the style loads after the first frame, the frame that draws it waits
  // for the end of an interval of the fake clock.
  CHECK(WaitFor([handle] {
    if (Stats(handle).rendered_frames >= 1 &&
        map_texture_at_rest_for_testing(handle) == 1) {
      return true;
    }
    fake_now += kInterval;
    return false;
  }));
  // The checks below measure from a frame that started at the current time.
  fake_now += kInterval;
  int64_t settled = Stats(handle).rendered_frames;
  QueueRenderUpdate(handle);
  CHECK(WaitFor([handle, settled] {
    return Stats(handle).rendered_frames > settled &&
           map_texture_at_rest_for_testing(handle) == 1;
  }));
  int64_t rendered = Stats(handle).rendered_frames;
  // The map thread arms the next frame demand as soon as a frame has
  // rendered, so the wait for the interval's end is counted then, once.
  int64_t waits = Stats(handle).interval_waits;
  CHECK(waits >= 1);

  // A render update arrives at once, so the next render waits for the end of
  // the interval.
  QueueRenderUpdate(handle);
  Sleep(100);
  CHECK(Stats(handle).rendered_frames == rendered);
  fake_now += kInterval - 1;
  QueueRenderUpdate(handle);
  Sleep(100);
  CHECK(Stats(handle).rendered_frames == rendered);
  // Counted once per deferred render.
  CHECK(Stats(handle).interval_waits == waits);
  fake_now += 1;
  CHECK(WaitFor([handle, rendered] {
    return Stats(handle).rendered_frames == rendered + 1;
  }));
  {
    std::lock_guard lock(last_target->mutex);
    auto& starts = last_target->render_starts;
    REQUIRE(starts.size() >= 2);
    if (starts.size() >= 2) {
      CHECK(starts[starts.size() - 1] - starts[starts.size() - 2] >= kInterval);
    }
  }

  // Renders don't wait for Dart to choose a frame (design D134).
  CHECK(ReadyEvents().empty());
  CHECK(Stats(handle).waits_for_display == 0);

  // A render update after more than an interval renders at once.
  fake_now += 5 * kInterval;
  QueueRenderUpdate(handle);
  CHECK(WaitFor([handle, rendered] {
    return Stats(handle).rendered_frames == rendered + 2;
  }));
  CHECK(Stats(handle).interval_waits <= waits + 2);

  map_texture_dispose(handle);
  map_texture::SetClockForTesting(nullptr);
  fake_clock = false;
}

// The frame-ready event comes only when the frame's image arrives, and Dart's
// first choice of a frame gives its image to Flutter once (designs D131 and
// D132).
void SurfaceFrameIsReadyWhenItsImageArrives() {
  int64_t handle = CreateMap();
  map_texture_set_camera(handle, 0, 0, 6, 0, 4);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([handle] { return Stats(handle).rendered_frames == 1; }));
  Sleep(50);
  CHECK(ReadyEvents().empty());
  {
    std::lock_guard lock(last_target->mutex);
    CHECK(!last_target->will_render.empty() &&
          last_target->will_render.front() == 1);
  }
  CHECK(DeliverImage(1));
  auto ready = ReadyEvents();
  REQUIRE(ready.size() == 1);
  CHECK(ready[0].frame_id == 1);
  CHECK(ready[0].seq == 4);
  CHECK(ready[0].zoom == 6);
  CHECK(FrameEvents().empty());
  map_texture_frame chosen{};
  CHECK(SelectNewest(handle, &chosen) == MAP_TEXTURE_OK);
  CHECK(chosen.frame_id == 1);
  CHECK(chosen.slot == ready[0].slot);
  CHECK(chosen.seq == 4);
  CHECK(chosen.zoom == 6);
  CHECK(chosen.physical_width == ready[0].physical_width);
  // No newer frame: nothing is pushed or reported again.
  for (int i = 0; i < 2; ++i) {
    CHECK(SelectNewest(handle) == MAP_TEXTURE_NOT_SELECTED);
  }
  {
    std::lock_guard lock(last_target->mutex);
    CHECK((last_target->pushed == std::vector<uint64_t>{1}));
  }
  auto frames = FrameEvents();
  REQUIRE(frames.size() == 1);
  CHECK(frames[0].frame_id == 1);
  CHECK(frames[0].slot == ready[0].slot);
  CHECK(frames[0].display_time_us == -1);
  CHECK(Stats(handle).presented_frames == 1);
  map_texture_dispose(handle);
}

// Design D131: the listener can receive a frame's image before the service
// call returns; the map thread then publishes the frame when the frame result
// arrives.
void SurfaceImageBeforeRenderReturns() {
  int64_t handle = CreateMap();
  last_target->deliver_early = true;
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([] { return ReadyEvents().size() >= 1; }));
  REQUIRE(Settled(handle, 1));
  size_t ready = ReadyEvents().size();
  CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
  QueueRenderUpdate(handle);
  CHECK(WaitFor([ready] { return ReadyEvents().size() == ready + 1; }));
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());
  map_texture_dispose(handle);
}

// Design D131: a frame whose image never arrives, because a newer frame
// replaced it on the surface, frees its slot when the newer frame arrives.
void SurfaceFrameWithoutImageIsFreedByNewerFrame() {
  int64_t handle = CreateMap();
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t first = Stats(handle).rendered_frames;
  QueueRenderUpdate(handle);
  CHECK(WaitFor([handle, first] {
    return Stats(handle).rendered_frames == first + 1;
  }));
  uint64_t newer = static_cast<uint64_t>(first + 1);
  CHECK(DeliverImage(newer));
  auto ready = ReadyEvents();
  REQUIRE(ready.size() == 1);
  CHECK(!ready.empty() && ready[0].frame_id == static_cast<int64_t>(newer));
  // The image of a replaced frame is refused without an error.
  CHECK(!DeliverImage(newer - 1));
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());
  // Frames keep rendering into free slots while Dart chooses none.
  for (uint64_t frame = newer + 1; frame <= newer + 10; ++frame) {
    QueueRenderUpdate(handle);
    CHECK(WaitFor([handle, frame] {
      return Stats(handle).rendered_frames == static_cast<int64_t>(frame);
    }));
    CHECK(DeliverImage(frame));
  }
  CHECK(Stats(handle).skipped_renders == 0);
  {
    // Each replaced ready frame released its image.
    std::lock_guard lock(last_target->mutex);
    CHECK(last_target->images.size() == 1);
    CHECK(last_target->closed.size() == 10);
  }
  map_texture_dispose(handle);
}

// Design D133: Dart chooses every frame, and each chosen image is released
// after three later choices.
void SurfaceSlotIsFreedAfterThreeLaterChoices() {
  int64_t handle = CreateMap();
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t base = Stats(handle).rendered_frames;
  for (int64_t frame = 1; frame <= base; ++frame) DeliverImage(frame);
  CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
  std::vector<uint64_t> closed_before;
  {
    std::lock_guard lock(last_target->mutex);
    closed_before = last_target->closed;
  }
  for (int64_t i = 1; i <= 8; ++i) {
    int64_t frame = base + i;
    QueueRenderUpdate(handle);
    CHECK(WaitFor([handle, frame] {
      return Stats(handle).rendered_frames == frame;
    }));
    CHECK(DeliverImage(frame));
    map_texture_frame chosen{};
    CHECK(SelectNewest(handle, &chosen) == MAP_TEXTURE_OK);
    CHECK(chosen.frame_id == frame);
    {
      // Choosing frame `frame` releases the image of the frame chosen three
      // choices before it.
      std::lock_guard lock(last_target->mutex);
      auto& closed = last_target->closed;
      if (i >= 3) {
        CHECK(!closed.empty() &&
              closed.back() == static_cast<uint64_t>(frame - 3));
      }
    }
  }
  auto stats = Stats(handle);
  CHECK(stats.skipped_renders == 0);
  CHECK(stats.max_slots_in_use <= map_texture::kChoiceReleasedBufferCount);
  map_texture_dispose(handle);
}

// Design D131.
void SurfaceImageOfUnknownFrameIsReportedOnce() {
  int64_t handle = CreateMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([handle] { return Stats(handle).rendered_frames >= 1; }));
  CHECK(!DeliverImage(1000));
  CHECK(!DeliverImage(1001));
  auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
  REQUIRE(errors.size() == 1);
  CHECK(!errors.empty() &&
        errors[0].message == "received an image of unknown frame 1000");
  map_texture_dispose(handle);
}

// A target task, which replaces or removes the surface, frees the slot of a
// frame whose image hasn't arrived, so that the map renders again.
void SurfaceTargetTaskFreesQueuedFrame() {
  map_texture::SetRenderAheadModeForTesting(map_texture::RenderAheadMode::kNever);
  int64_t handle = CreateMap();
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  auto owner = last_owner.lock();
  owner->RunTargetTask([](bool, const TargetSize&) {}, true);
  QueueRenderUpdate(handle);
  CHECK(WaitFor([handle, rendered] {
    return Stats(handle).rendered_frames > rendered;
  }));
  // The first frame's image may still arrive; it is refused without an
  // error.
  CHECK(!DeliverImage(1));
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());
  owner.reset();
  map_texture_dispose(handle);
  map_texture::SetRenderAheadModeForTesting(map_texture::RenderAheadMode::kAuto);
}

// Design D137: after ResetSlots, the slots' images are released and no frame
// from before can be chosen.
void SurfaceResetSlotsReleasesImages() {
  int64_t handle = CreateMap();
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  CHECK(DeliverImage(rendered));
  CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
  last_owner.lock()->ResetSlots();
  {
    std::lock_guard lock(last_target->mutex);
    CHECK(last_target->images.empty());
    CHECK(!last_target->closed.empty() &&
          last_target->closed.back() == static_cast<uint64_t>(rendered));
  }
  CHECK(SelectNewest(handle) == MAP_TEXTURE_NOT_SELECTED);
  map_texture_dispose(handle);
}

void IdleMapRendersNothing() {
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([] { return FrameEvents().size() >= 1; }));
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  Sleep(10'000);
  auto stats = Stats(handle);
  CHECK(stats.rendered_frames == rendered);
  map_texture_dispose(handle);
}

void LoadedMapIsAtRest() {
  int64_t handle = CreateMap();
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 200, 100, 2.0);
    CHECK(WaitFor(
        [handle] { return map_texture_at_rest_for_testing(handle) == 1; }));
    CHECK(!EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).empty());
  }
  map_texture_dispose(handle);
}

void PausedMapWithPendingUpdateIsNotAtRest() {
  int64_t handle = CreateMap();
  auto at_rest = [handle] {
    return map_texture_at_rest_for_testing(handle) == 1;
  };
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 200, 100, 2.0);
    CHECK(WaitFor(at_rest));
    map_texture_set_paused_for_testing(1);
    QueueRenderUpdate(handle);
    // The style loads while paused, and the frame that draws it waits.
    Sleep(300);
    CHECK(!at_rest());
    map_texture_set_paused_for_testing(0);
    CHECK(WaitFor(at_rest));
  }
  map_texture_dispose(handle);
}

void NoRenderWhilePaused() {
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  map_texture_set_paused_for_testing(1);
  map_texture_set_camera(handle, 0, 0, 3, 0, 1);
  Sleep(300);
  CHECK(Stats(handle).rendered_frames == rendered);
  CHECK(Stats(handle).paused_renders > 0);
  map_texture_set_paused_for_testing(0);
  CHECK(WaitFor([] {
    auto frames = FrameEvents();
    return !frames.empty() && frames.back().zoom == 3;
  }));
  map_texture_dispose(handle);
}

void FrameReportsLatestCameraSequenceNumber() {
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_set_camera(handle, 0, 0, 1, 0, 1);
  map_texture_set_camera(handle, 0, 0, 2, 0, 2);
  map_texture_set_camera(handle, 0, 0, 3, 0, 3);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([] { return FrameEvents().size() >= 1; }));
  REQUIRE(Settled(handle, 1));
  CHECK(FrameEvents().back().seq == 3);
  CHECK(FrameEvents().back().zoom == 3);
  // A frame after a style change, without a camera change, reports the last
  // applied number.
  size_t frames = FrameEvents().size();
  QueueRenderUpdate(handle);
  CHECK(WaitFor([frames] { return FrameEvents().size() > frames; }));
  CHECK(FrameEvents().back().seq == 3);
  map_texture_dispose(handle);
}

// The view that a rendered query reads is the camera and logical size of the
// last frame rendered.
void LastRenderedViewIsNewestFrame() {
  int64_t handle = CreateMap();
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  CHECK(!owner->LastRenderedViewForTesting().has_value());
  map_texture_resize(handle, 120, 90, 2.0);
  const double cameras[][4] = {
      {48.2, 16.37, 12, 0}, {48.21, 16.4, 12.5, 15}, {-33.9, 151.2, 9.75, -40}};
  int64_t seq = 0;
  for (const auto& c : cameras) {
    map_texture_set_camera(handle, c[0], c[1], c[2], c[3], ++seq);
    CHECK(WaitFor([seq] {
      auto ready = ReadyEvents();
      return !ready.empty() && ready.back().seq == seq;
    }));
  }
  REQUIRE(Settled(handle, 1));
  auto view = owner->LastRenderedViewForTesting();
  CHECK(view.has_value());
  if (view) {
    CHECK(std::abs(view->camera.latitude - -33.9) < 1e-9);
    CHECK(std::abs(view->camera.longitude - 151.2) < 1e-9);
    CHECK(view->camera.zoom == NewestReady().zoom);
    CHECK(std::abs(view->camera.bearing - -40) < 1e-9);
    CHECK(view->width == 120);
    CHECK(view->height == 90);
  }
  map_texture_dispose(handle);
}

// A style transition's frames ask for another frame, so the demands after
// them render unconditionally (design D210 of the update-ffi-0-202610-3
// change). MapLibre also publishes a map update for each of them, so the
// frame count alone doesn't show whether the demands force a render.
void StyleTransitionRendersMoreThanOneFrame() {
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  size_t demands = ffi_wrappers::DemandFlags().size();
  std::string style = NextStyle();
  const std::string no_transition = R"("duration": 0)";
  style.replace(style.find(no_transition), no_transition.size(),
                R"("duration": 500)");
  map_texture_load_style_json(handle, style.c_str());
  REQUIRE(Settled(handle, rendered + 3));
  auto flags = ffi_wrappers::DemandFlags();
  int forced = 0;
  for (size_t i = demands; i < flags.size(); ++i) {
    if (flags[i] & MLN_FRAME_DEMAND_FORCE) {
      ++forced;
      CHECK(!(flags[i] & MLN_FRAME_DEMAND_WAIT_FOR_UPDATE));
    }
  }
  CHECK(forced > 0);
  map_texture_dispose(handle);
}

// The map queues only the event types that the core handles (design D211 of
// the update-ffi-0-202610-3 change).
void CameraChangesDeliverNoCameraEvents() {
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  for (int zoom = 1; zoom <= 5; ++zoom) {
    map_texture_set_camera(handle, 0, 0, zoom, 0, zoom);
  }
  CHECK(WaitFor([] {
    auto frames = FrameEvents();
    return !frames.empty() && frames.back().zoom == 5;
  }));
  auto types = ffi_wrappers::EventTypes();
  CHECK(std::count(types.begin(), types.end(),
                   MLN_RUNTIME_EVENT_MAP_STYLE_LOADED) == 1);
  for (uint32_t type : types) {
    CHECK(type != MLN_RUNTIME_EVENT_MAP_CAMERA_WILL_CHANGE &&
          type != MLN_RUNTIME_EVENT_MAP_CAMERA_IS_CHANGING &&
          type != MLN_RUNTIME_EVENT_MAP_CAMERA_DID_CHANGE);
  }
  map_texture_dispose(handle);
}

// A style with one GeoJSON line along the meridian from 20 degrees south to
// 20 degrees north, 1 logical pixel wide, so that the map renders it without
// network access. The source ID, `lines "a\b"`, needs escaping in JSON.
constexpr char kLineStyle[] = R"({"version": 8,
  "sources": {"lines \"a\\b\"": {"type": "geojson", "data": {
    "type": "Feature", "id": 1, "properties": {"class": "primary"},
    "geometry": {"type": "LineString", "coordinates": [[0, -20], [0, 20]]}}}},
  "layers": [{"id": "line", "type": "line", "source": "lines \"a\\b\"",
    "paint": {"line-width": 1, "line-color": "#ff0000"}}]})";

constexpr double kQueryZoom = 4;

// The corners of the square of side 2 * `half` logical pixels at zoom
// kQueryZoom, centered `offset` logical pixels east of the line at the
// equator.
std::array<double, 8> QuerySquare(double half, double offset = 0) {
  double unit = 1 / map_texture::WorldSize(kQueryZoom);
  map_texture::WorldPoint c = map_texture::Mercator(0, 0);
  double x = c.x + offset * unit;
  double h = half * unit;
  return {x - h, c.y - h, x + h, c.y - h, x + h, c.y + h, x - h, c.y + h};
}

std::atomic<int64_t> next_request_id{0};

Event WaitForQueryResult(int64_t id) {
  Event result{};
  result.status = -1;
  CHECK(WaitFor([&] {
    for (const Event& event : EventsOfType(MAP_TEXTURE_EVENT_QUERY_RESULT)) {
      if (event.request_id == id) {
        result = event;
        return true;
      }
    }
    return false;
  }));
  return result;
}

// Queries and waits for the result event.
Event Query(int64_t handle, const std::array<double, 8>& corners,
            const std::vector<const char*>* layer_ids = nullptr,
            const char* filter = nullptr) {
  int64_t id = ++next_request_id;
  CHECK(map_texture_query_rendered_features(
            handle, id, corners.data(),
            layer_ids == nullptr ? nullptr : layer_ids->data(),
            layer_ids == nullptr ? 0 : static_cast<int32_t>(layer_ids->size()),
            filter) == MAP_TEXTURE_OK);
  return WaitForQueryResult(id);
}

bool FindsLine(const Event& result) {
  return result.status == 0 &&
         result.message.find(R"("id":1)") != std::string::npos;
}

bool WaitForStyleLoaded() {
  return WaitFor(
      [] { return !EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).empty(); });
}

// A surface map at kQueryZoom that shows the line.
int64_t CreateLineMap() {
  int64_t handle = CreateMap(false);
  map_texture_load_style_json(handle, kLineStyle);
  map_texture_resize(handle, 120, 90, 2.0);
  map_texture_set_camera(handle, 0, 0, kQueryZoom, 0, 1);
  return handle;
}

void QueryBeforeFirstRenderIsEmpty() {
  int64_t handle = CreateMap();
  Event result = Query(handle, QuerySquare(2));
  CHECK(result.status == 0);
  CHECK(result.message == "[]");
  map_texture_dispose(handle);
}

void QueryFindsLineAtRest() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;

  Event hit = Query(handle, QuerySquare(2));
  CHECK(FindsLine(hit));
  CHECK(hit.message.find(R"("source":"lines \"a\\b\"")") != std::string::npos);
  CHECK(hit.message.find(R"("sourceLayer":null)") != std::string::npos);
  CHECK(hit.message.find(R"("class":"primary")") != std::string::npos);
  CHECK(Query(handle, QuerySquare(2, 6)).message == "[]");

  std::vector<const char*> line = {"line"};
  std::vector<const char*> missing = {"missing"};
  CHECK(FindsLine(Query(handle, QuerySquare(2), &line)));
  CHECK(Query(handle, QuerySquare(2), &missing).message == "[]");
  CHECK(FindsLine(Query(handle, QuerySquare(2), nullptr,
                        R"(["==", ["get", "class"], "primary"])")));
  CHECK(Query(handle, QuerySquare(2), nullptr,
              R"(["==", ["get", "class"], "minor"])")
            .message == "[]");

  // Queries at rest end the waiting demand, but render no frame.
  Sleep(300);
  CHECK(Stats(handle).rendered_frames == rendered);
  map_texture_dispose(handle);
}

// The camera jumps 45 logical pixels between renders, so a query converted
// with a camera other than that of the frame it reads misses the line.
// A frame that takes longer than any fixed quiet period, such as one that
// compiles a shader, doesn't settle the map before it has rendered.
void SettledWaitsForSlowFrame() {
  int64_t handle = CreateLineMap();
  last_target->slow_frame = 2;
  last_target->slow_frame_ms = 400;
  {
    SurfaceDart dart(handle);
    REQUIRE(Settled(handle, 1));
    CHECK(Stats(handle).rendered_frames >= 2);
    int64_t rendered = Stats(handle).rendered_frames;
    CHECK(FindsLine(Query(handle, QuerySquare(2))));
    Sleep(600);
    CHECK(Stats(handle).rendered_frames == rendered);
  }
  map_texture_dispose(handle);
}

void QueryReadsLastRenderedFrameWhileCameraMoves() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  int misses = 0;
  int false_hits = 0;
  for (int i = 0; i < 40; ++i) {
    map_texture_set_camera(handle, 0, i % 2 == 0 ? -1 : 1, kQueryZoom, 0,
                           2 + i);
    if (i % 4 == 0) Sleep(5);
    if (!FindsLine(Query(handle, QuerySquare(2)))) ++misses;
    if (Query(handle, QuerySquare(2, 6)).message != "[]") ++false_hits;
  }
  CHECK(misses == 0);
  CHECK(false_hits == 0);
  map_texture_dispose(handle);
}

void InvalidFilterFailsQuery() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  Event result = Query(handle, QuerySquare(2), nullptr, R"(["no-such-operator"])");
  CHECK(result.status != 0);
  CHECK(!result.message.empty());
  map_texture_dispose(handle);
}

constexpr char kLineSource[] = "lines \"a\\b\"";

bool HasState(const Event& result, const std::string& state) {
  return result.status == 0 &&
         result.message.find(R"("state":)" + state) != std::string::npos;
}

void FeatureStateIsReturnedByQuery() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  CHECK(HasState(Query(handle, QuerySquare(2)), "{}"));

  // A query right after the set returns the new state: it waits for the
  // frame that includes the set.
  CHECK(map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                      R"({"selected":true})") == MAP_TEXTURE_OK);
  CHECK(HasState(Query(handle, QuerySquare(2)), R"({"selected":true})"));

  CHECK(map_texture_remove_feature_state(handle, kLineSource, nullptr, "1",
                                         "selected") == MAP_TEXTURE_OK);
  CHECK(HasState(Query(handle, QuerySquare(2)), "{}"));

  map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                R"({"selected":true})");
  CHECK(HasState(Query(handle, QuerySquare(2)), R"({"selected":true})"));
  map_texture_remove_feature_state(handle, kLineSource, nullptr, nullptr,
                                   nullptr);
  CHECK(HasState(Query(handle, QuerySquare(2)), "{}"));

  // A failed command doesn't hold back later queries.
  map_texture_set_feature_state(handle, kLineSource, nullptr, "1", "not json");
  CHECK(Query(handle, QuerySquare(2)).status == 0);
  map_texture_dispose(handle);
}

std::vector<std::string> RenderErrors();

// The FFI removes every feature's state when a style loads, and the map sets
// the kept state again (design D249 of the port-ffi-gesture-recognizer change).
void FeatureStateIsKeptAcrossStyleLoads() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                R"({"selected":true,"rank":2})");
  map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                R"({"rank":3})");
  map_texture_remove_feature_state(handle, kLineSource, nullptr, "1", "rank");
  CHECK(HasState(Query(handle, QuerySquare(2)), R"({"selected":true})"));

  map_texture_load_style_json(handle, kLineStyle);
  CHECK(WaitFor(
      [] { return EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).size() >= 2; }));
  REQUIRE(Settled(handle, 1));
  CHECK(HasState(Query(handle, QuerySquare(2)), R"({"selected":true})"));
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// The map thread takes the queued commands before it runs the queued queries,
// so a set and a query can both be queued while it applies an earlier
// command. The map thread is held in the set of feature 2, which then fails,
// so that no submitted set holds the query back.
void QueryWaitsForFeatureStateQueuedBeforeIt() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  std::promise<void> entered;
  std::promise<void> release;
  std::shared_future<void> released = release.get_future().share();
  ffi_wrappers::SetFeatureStateHook(
      [&entered, released](const std::string& feature_id) {
        if (feature_id != "2") return MLN_STATUS_OK;
        entered.set_value();
        released.wait();
        return MLN_STATUS_INVALID_ARGUMENT;
      });
  map_texture_set_feature_state(handle, kLineSource, nullptr, "2",
                                R"({"selected":true})");
  CHECK(entered.get_future().wait_for(std::chrono::seconds(5)) ==
        std::future_status::ready);
  map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                R"({"selected":true})");
  int64_t id = ++next_request_id;
  auto corners = QuerySquare(2);
  map_texture_query_rendered_features(handle, id, corners.data(), nullptr, 0,
                                      nullptr);
  release.set_value();
  CHECK(HasState(WaitForQueryResult(id), R"({"selected":true})"));
  ffi_wrappers::SetFeatureStateHook(nullptr);
  map_texture_dispose(handle);
}

void FeatureStateFailureIsReported() {
  int64_t handle = CreateLineMap();
  CHECK(map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                      "not json") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] {
    for (const Event& e : EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR)) {
      if (e.message.find("mln_map_set_feature_state") != std::string::npos) {
        return true;
      }
    }
    return false;
  }));
  CHECK(map_texture_set_feature_state(handle, kLineSource, nullptr, nullptr,
                                      "{}") ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_set_feature_state(handle, "", nullptr, "1", "{}") ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_remove_feature_state(handle, kLineSource, nullptr, nullptr,
                                         "selected") ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_dispose(handle);
}

void QueryResultsArriveInRequestOrder() {
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  auto corners = QuerySquare(2);
  std::vector<int64_t> ids;
  for (int i = 0; i < 5; ++i) {
    ids.push_back(++next_request_id);
    map_texture_query_rendered_features(handle, ids.back(), corners.data(),
                                        nullptr, 0, nullptr);
  }
  CHECK(WaitFor([] {
    return EventsOfType(MAP_TEXTURE_EVENT_QUERY_RESULT).size() >= 5;
  }));
  auto results = EventsOfType(MAP_TEXTURE_EVENT_QUERY_RESULT);
  REQUIRE(results.size() == 5);
  for (size_t i = 0; i < results.size() && i < ids.size(); ++i) {
    CHECK(results[i].request_id == ids[i]);
  }
  map_texture_dispose(handle);
}

void InvalidQueryArgumentsAreRejected() {
  int64_t handle = CreateMap();
  auto corners = QuerySquare(2);
  CHECK(map_texture_query_rendered_features(handle, 1, nullptr, nullptr, 0,
                                            nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_query_rendered_features(handle, 1, corners.data(), nullptr,
                                            1, nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  corners[3] = std::nan("");
  CHECK(map_texture_query_rendered_features(handle, 1, corners.data(), nullptr,
                                            0, nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_dispose(handle);
  CHECK(map_texture_query_rendered_features(handle, 1, QuerySquare(2).data(),
                                            nullptr, 0, nullptr) ==
        MAP_TEXTURE_ERROR_DISPOSED);
}

int64_t CreateBufferMap() {
  use_buffer_target = true;
  int64_t handle = CreateMap();
  use_buffer_target = false;
  return handle;
}

// Dart's part: records in the test's model that the frame of `ready`, the
// newest finished frame, is held, then chooses the newest finished frame.
void Choose(int64_t handle, const Event& ready) {
  {
    std::lock_guard lock(last_buffer_target->mutex);
    last_buffer_target->held.insert(ready.slot);
  }
  map_texture_frame chosen{};
  CHECK(SelectNewest(handle, &chosen) == MAP_TEXTURE_OK);
  CHECK(chosen.frame_id == ready.frame_id);
  CHECK(chosen.slot == ready.slot);
}

// The raster thread's part: presents `slot`, then removes from the model the
// slots chosen before it, which `chosen_order` lists in the order chosen. The
// model's lock is held across both, so that the map thread doesn't render
// into a slot that Present() freed before the model has removed it.
void PresentSlot(MapTexture& owner, int slot, std::vector<int>& chosen_order) {
  std::lock_guard lock(last_buffer_target->mutex);
  owner.Present(slot);
  for (size_t i = 0; i < chosen_order.size(); ++i) {
    if (chosen_order[i] != slot) continue;
    for (size_t j = 0; j < i; ++j) {
      if (std::find(chosen_order.begin() + i, chosen_order.end(),
                    chosen_order[j]) == chosen_order.end()) {
        last_buffer_target->held.erase(chosen_order[j]);
      }
    }
    chosen_order.erase(chosen_order.begin(), chosen_order.begin() + i);
    break;
  }
}

// Waits until the newest ready frame has `zoom`. Chooses the newest finished
// frame meanwhile, as Dart does, because a buffer map renders its next frame
// only after Dart has chosen the newest (design D140), and a wake renders a
// frame of its own before the camera's.
bool WaitForReadyZoom(int64_t handle, double zoom) {
  return WaitFor([handle, zoom] {
    SelectNewest(handle);
    auto frames = ReadyEvents();
    return !frames.empty() && frames.back().zoom == zoom;
  });
}

// Waits until the buffer map has published `ready` frames and publishes no
// more for 200 ms, choosing none.
bool ReadySettled(size_t ready) {
  if (!WaitFor([ready] { return ReadyEvents().size() >= ready; })) {
    return false;
  }
  size_t count = 0;
  while (count != ReadyEvents().size()) {
    count = ReadyEvents().size();
    Sleep(200);
  }
  return true;
}

// Design D580: choosing a frame sends no event; for a surface target the
// choice displays the frame.
void FrameChoiceSendsNoEvent() {
  int64_t handle = CreateMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([handle] { return Stats(handle).rendered_frames == 1; }));
  CHECK(DeliverImage(1));
  REQUIRE(ReadyEvents().size() == 1);
  map_texture_frame chosen{};
  CHECK(map_texture_select_newest(handle, &chosen) == MAP_TEXTURE_OK);
  CHECK(chosen.displayed == 1);
  Sleep(100);
  CHECK(FrameEvents().empty());
  map_texture_dispose(handle);

  handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  chosen = {};
  CHECK(map_texture_select_newest(handle, &chosen) == MAP_TEXTURE_OK);
  CHECK(chosen.displayed == 0);
  map_texture_dispose(handle);
}

void ReadyEventPrecedesDisplayedEvent() {
  int64_t handle = CreateBufferMap();
  auto owner = last_owner.lock();
  map_texture_set_camera(handle, 0, 0, 4, 0, 7);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  // Not displayed until Dart chooses the frame.
  CHECK(owner->Present(0) == nullptr);
  CHECK(FrameEvents().empty());
  auto ready = NewestReady();
  CHECK(ready.seq == 7);
  CHECK(ready.zoom == 4);
  CHECK(ready.display_time_us == 0);
  Choose(handle, ready);
  {
    std::lock_guard lock(last_buffer_target->mutex);
    CHECK((last_buffer_target->available == std::vector<int>{ready.slot}));
  }
  CHECK(owner->Present(ready.slot) ==
        reinterpret_cast<void*>(intptr_t{ready.slot + 1}));
  {
    std::lock_guard lock(events_mutex);
    int ready_at = -1;
    int displayed_at = -1;
    for (size_t i = 0; i < events.size(); ++i) {
      if (events[i].frame_id != ready.frame_id) continue;
      if (events[i].type == MAP_TEXTURE_EVENT_FRAME_READY) ready_at = int(i);
      if (events[i].type == MAP_TEXTURE_EVENT_FRAME_DISPLAYED) {
        displayed_at = int(i);
        CHECK(events[i].slot == ready.slot);
        CHECK(events[i].seq == 7);
        CHECK(events[i].display_time_us > 0);
      }
    }
    CHECK(ready_at >= 0);
    CHECK(displayed_at > ready_at);
  }
  owner.reset();
  map_texture_dispose(handle);
}

// A resize while a demand is armed replaces the session's target, and the
// service calls that complete the replacement can render the armed frame, so
// WillRender gets the frame's id before them.
void SurfaceResizeGivesArmedFrameIdDuringReplacement() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    // After the refresh interval, the map arms the next frame's demand, which
    // waits for a map update.
    uint64_t armed = 0;
    REQUIRE(WaitFor([handle, target, &armed] {
      // Read before the lock: Dart's thread takes the map's lock, then the
      // target's.
      armed = static_cast<uint64_t>(Stats(handle).rendered_frames) + 1;
      std::lock_guard lock(target->mutex);
      return !target->will_render.empty() &&
             target->will_render.back() == armed;
    }));
    target->log_calls = true;
    map_texture_resize(handle, 120, 100, 2.0);
    CHECK(WaitFor([target] {
      auto calls = target->Calls();
      return std::find(calls.begin(), calls.end(), "set_target done") !=
             calls.end();
    }));
    target->log_calls = false;
    auto calls = target->Calls();
    auto submitted = std::find(calls.begin(), calls.end(), "set_target");
    auto done = std::find(calls.begin(), calls.end(), "set_target done");
    REQUIRE(submitted < done);
    CHECK(std::find(submitted, done, "will_render " + std::to_string(armed)) !=
          done);
  }
  map_texture_dispose(handle);
}

// ReplaceSessionTarget from a target task, as the Android target replaces its
// window. The task runs after the armed demand has ended, so no WillRender
// precedes the service calls, and the replacement completes before the task
// returns. A refused replacement is a render error, and the session stays.
void TargetTaskReplacesSessionTarget() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  auto owner = last_owner.lock();
  MapTexture* texture = owner.get();
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    REQUIRE(WaitFor([handle, target] {
      // Read before the lock: Dart's thread takes the map's lock, then the
      // target's.
      uint64_t armed = static_cast<uint64_t>(Stats(handle).rendered_frames) + 1;
      std::lock_guard lock(target->mutex);
      return !target->will_render.empty() && target->will_render.back() == armed;
    }));
    std::vector<std::string> calls_at_return;
    auto outcome = map_texture::TargetReplacement::kRefused;
    owner->RunTargetTask(
        [&](bool attached, const TargetSize& size) {
          // The task's own calls, after the end of the demand.
          target->log_calls = true;
          CHECK(attached);
          CHECK(size.physical_width == 200);
          outcome = texture->ReplaceSessionTarget();
          calls_at_return = target->Calls();
        },
        /*wait=*/true);
    target->log_calls = false;
    CHECK(outcome == map_texture::TargetReplacement::kCompleted);
    CHECK((calls_at_return ==
           std::vector<std::string>{"set_target", "set_target done"}));
    CHECK(target->attached_size.physical_width == 200);
    CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());

    target->refuse_set_target = true;
    owner->RunTargetTask(
        [&](bool, const TargetSize&) {
          outcome = texture->ReplaceSessionTarget();
        },
        /*wait=*/true);
    target->refuse_set_target = false;
    CHECK(outcome == map_texture::TargetReplacement::kRefused);
    auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 1);
    CHECK(errors[0].message.rfind("set_target failed with status", 0) == 0);
    Sleep(50);
    CHECK(Stats(handle).session_attachments == 1);
  }
  owner.reset();
  map_texture_dispose(handle);
}

// Waits until the map has attached session number `attachments` and rendered
// a frame after frame number `frames`.
bool RendersThroughNewSession(int64_t handle, int64_t attachments,
                              int64_t frames) {
  return WaitFor([=] {
    map_texture_stats stats = Stats(handle);
    return stats.session_attachments == attachments &&
           stats.rendered_frames > frames;
  });
}

size_t StyleLoads() {
  return EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).size();
}

// Design D329 of the report-failed-target-replacement change: a replacement
// that the session accepted and that didn't complete successfully is a render
// error and ends the session, and the map renders through a new session
// without loading the style again.
void FailedTargetReplacementEndsSession() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  auto owner = last_owner.lock();
  MapTexture* texture = owner.get();
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    size_t style_loads = StyleLoads();
    auto replace = [&] {
      auto outcome = map_texture::TargetReplacement::kCompleted;
      owner->RunTargetTask(
          [&](bool, const TargetSize&) {
            outcome = texture->ReplaceSessionTarget();
          },
          /*wait=*/true);
      return outcome;
    };

    // A service call fails before the completion has run.
    int64_t frames = Stats(handle).rendered_frames;
    target->fail_service_after_set_target = true;
    CHECK(replace() == map_texture::TargetReplacement::kSessionEnded);
    target->fail_service_after_set_target = false;
    auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 1);
    CHECK(errors[0].message == "set_target didn't complete");
    CHECK(RendersThroughNewSession(handle, 2, frames));

    // The completion runs with a failure status.
    frames = Stats(handle).rendered_frames;
    target->set_target_completion_status = MLN_STATUS_NATIVE_ERROR;
    CHECK(replace() == map_texture::TargetReplacement::kSessionEnded);
    target->set_target_completion_status = MLN_STATUS_OK;
    errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 2);
    CHECK(errors[1].message ==
          "set_target failed: the test failed the replacement");
    CHECK(RendersThroughNewSession(handle, 3, frames));

    CHECK(StyleLoads() == style_loads);
    CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).size() == 2);
  }
  owner.reset();
  map_texture_dispose(handle);
}

// A resize whose target replacement doesn't complete: the map renders at the
// new size through a new session.
void ResizeWithFailedTargetReplacementAttachesNewSession() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    size_t style_loads = StyleLoads();
    int64_t frames = Stats(handle).rendered_frames;
    target->fail_service_after_set_target = true;
    map_texture_resize(handle, 120, 100, 2.0);
    CHECK(WaitFor(
        [] { return !EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty(); }));
    target->fail_service_after_set_target = false;
    CHECK(RendersThroughNewSession(handle, 2, frames));
    CHECK(target->attached_size.physical_width == 240);
    auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 1);
    CHECK(errors[0].message == "set_target didn't complete");
    CHECK(StyleLoads() == style_loads);
  }
  map_texture_dispose(handle);
}

// Sets the limit of the map thread's waits for render session operations
// while it lives (design D474 of the limit-session-waits change).
class ServiceWaitTimeout {
 public:
  explicit ServiceWaitTimeout(int64_t timeout_ms) {
    map_texture::SetServiceWaitTimeoutForTesting(timeout_ms);
  }
  ~ServiceWaitTimeout() { map_texture::SetServiceWaitTimeoutForTesting(-1); }
};

// Design D474 of the limit-session-waits change: a replacement whose
// completion never runs ends the session after the limit, as one whose
// service call fails does.
void TargetReplacementThatNeverCompletesEndsSession() {
  ServiceWaitTimeout timeout(200);
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  auto owner = last_owner.lock();
  MapTexture* texture = owner.get();
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    size_t style_loads = StyleLoads();
    int64_t frames = Stats(handle).rendered_frames;
    auto outcome = map_texture::TargetReplacement::kCompleted;
    target->drop_set_target_completion = true;
    owner->RunTargetTask(
        [&](bool, const TargetSize&) {
          outcome = texture->ReplaceSessionTarget();
        },
        /*wait=*/true);
    target->drop_set_target_completion = false;
    CHECK(outcome == map_texture::TargetReplacement::kSessionEnded);
    auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 1);
    CHECK(errors[0].message == "set_target didn't complete");
    CHECK(RendersThroughNewSession(handle, 2, frames));
    CHECK(StyleLoads() == style_loads);
    CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).size() == 1);
  }
  owner.reset();
  map_texture_dispose(handle);
}

// Design D476 of the limit-session-waits change: a dispose ends the wait for
// a pending replacement, so the map thread stops well within the limit of
// 5 s.
void DisposeEndsWaitForPendingReplacement() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  FakeSurfaceTarget::unregistered = false;
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    int set_targets = target->set_targets;
    target->drop_set_target_completion = true;
    map_texture_resize(handle, 120, 100, 2.0);
    REQUIRE(WaitFor([&] { return target->set_targets > set_targets; }));
  }
  size_t events_at_dispose;
  {
    std::lock_guard lock(events_mutex);
    events_at_dispose = events.size();
  }
  map_texture_dispose(handle);
  CHECK(map_texture_wait_for_releases_for_testing(2'000) == 1);
  CHECK(FakeSurfaceTarget::unregistered);
  std::lock_guard lock(events_mutex);
  CHECK(events.size() == events_at_dispose);
}

// Design D475 of the limit-session-waits change: an attach whose completion
// never runs fails and abandons the session, and the map attaches again at
// the next resize.
void AttachThatNeverCompletesFails() {
  ServiceWaitTimeout timeout(200);
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  {
    SurfaceDart dart(handle);
    target->drop_attach_completion = true;
    map_texture_resize(handle, 100, 100, 2.0);
    CHECK(WaitFor(
        [] { return !EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty(); }));
    target->drop_attach_completion = false;
    auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 1);
    CHECK(errors[0].message == "attach didn't complete");
    auto ends = ffi_wrappers::SessionEndCalls();
    CHECK(std::find(ends.begin(), ends.end(), "abandon") != ends.end());
    Sleep(500);
    CHECK(Stats(handle).session_attachments == 0);
    CHECK(Stats(handle).rendered_frames == 0);

    map_texture_resize(handle, 120, 100, 2.0);
    CHECK(RendersThroughNewSession(handle, 1, 0));
    CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).size() == 1);
  }
  map_texture_dispose(handle);
}

// Design D487 of the adopt-ffi-0-202612-3 change: the map refuses an attach
// until a target whose attach failed is detached.
void FailedAttachIsDetached() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  {
    SurfaceDart dart(handle);
    target->attach_completion_status = MLN_STATUS_NATIVE_ERROR;
    map_texture_resize(handle, 100, 100, 2.0);
    CHECK(WaitFor([] { return ffi_wrappers::SessionEndCalls().size() == 2; }));
    CHECK((ffi_wrappers::SessionEndCalls() ==
           std::vector<std::string>{"detach", "drain"}));
    auto errors = EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR);
    REQUIRE(errors.size() == 1);
    CHECK(errors[0].message == "attach failed: the test failed the operation");
    CHECK(Stats(handle).session_attachments == 0);
    CHECK(target->device_releases == 0);

    map_texture_resize(handle, 120, 100, 2.0);
    CHECK(RendersThroughNewSession(handle, 1, 0));
    CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).size() == 1);
  }
  map_texture_dispose(handle);
}

// Design D486 of the adopt-ffi-0-202612-3 change: a map whose GPU device was
// lost detaches the failed target, disposes the device, and attaches with a
// new one.
void LostDeviceIsReplaced() {
  int64_t handle = CreateBufferMap();
  FakeBufferTarget* target = last_buffer_target;
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  Choose(handle, NewestReady());
  size_t style_loads = StyleLoads();

  ffi_wrappers::LoseTarget();
  map_texture_set_camera(handle, 0, 0, 7, 0, 1);
  CHECK(WaitFor([] {
    auto frames = ReadyEvents();
    return !frames.empty() && frames.back().zoom == 7;
  }));
  CHECK(Stats(handle).session_attachments == 2);
  {
    std::lock_guard lock(target->mutex);
    CHECK((target->session_end_calls_at_attach ==
           std::vector<std::string>{"detach", "drain"}));
    REQUIRE(target->attach_devices.size() == 2);
    CHECK(target->attach_devices[0] != target->attach_devices[1]);
  }
  // The frame that Flutter displays stays displayable until a new one is
  // chosen.
  CHECK(target->has_fallback);
  CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
  CHECK(target->device_release_status == MLN_STATUS_OK);
  auto log = ffi_wrappers::FrameLog();
  CHECK(std::count(log.begin(), log.end(), "release device") == 1);
  CHECK(StyleLoads() == style_loads);
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());
  map_texture_dispose(handle);
}

// Design D139: a frame replaced by rendering ahead after Dart learned of it
// isn't chosen; Dart gets the newer frame, and the frame Dart chose before
// stays displayed until Flutter presents the newer one.
void NewestFrameIsChosenAfterReplacement() {
  int64_t handle = CreateBufferMap();
  map_texture::SetRenderAheadModeForTesting(map_texture::RenderAheadMode::kAlways);
  auto owner = last_owner.lock();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  auto shown = NewestReady();
  CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
  void* shown_buffer = reinterpret_cast<void*>(intptr_t{shown.slot + 1});
  CHECK(owner->Present(shown.slot) == shown_buffer);
  // Rendered ahead, the newer frame replaces the one before it.
  size_t ready = ReadyEvents().size();
  QueueRenderUpdate(handle);
  CHECK(WaitFor([ready] { return ReadyEvents().size() >= ready + 1; }));
  QueueRenderUpdate(handle);
  CHECK(WaitFor([ready] { return ReadyEvents().size() >= ready + 2; }));
  CHECK(ReadySettled(ready + 2));
  auto newest = NewestReady();
  map_texture_frame chosen{};
  CHECK(SelectNewest(handle, &chosen) == MAP_TEXTURE_OK);
  CHECK(chosen.frame_id == newest.frame_id);
  CHECK(chosen.slot == newest.slot);
  {
    std::lock_guard lock(last_buffer_target->mutex);
    CHECK((last_buffer_target->available ==
           std::vector<int>{shown.slot, newest.slot}));
  }
  // No newer frame: nothing is chosen, and the texture isn't marked again.
  CHECK(SelectNewest(handle) == MAP_TEXTURE_NOT_SELECTED);
  {
    std::lock_guard lock(last_buffer_target->mutex);
    CHECK(last_buffer_target->available.size() == 2);
  }
  // The frame chosen before stays displayable until the newer one is
  // presented.
  CHECK(owner->Present(shown.slot) == shown_buffer);
  CHECK(owner->Present(newest.slot) ==
        reinterpret_cast<void*>(intptr_t{newest.slot + 1}));
  map_texture::SetRenderAheadModeForTesting(map_texture::RenderAheadMode::kAuto);
  owner.reset();
  map_texture_dispose(handle);
}

// Design D124: the next render waits until Dart has chosen the latest frame,
// and the choice starts it.
void RenderWaitingForChoiceStartsAfterChoice() {
  int64_t handle = CreateBufferMap();
  auto owner = last_owner.lock();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  int64_t rendered = Stats(handle).rendered_frames;
  QueueRenderUpdate(handle);
  CHECK(WaitFor([handle] { return Stats(handle).waits_for_display > 0; }));
  Sleep(200);
  CHECK(Stats(handle).rendered_frames == rendered);
  CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
  CHECK(WaitFor([handle, rendered] {
    return Stats(handle).rendered_frames == rendered + 1;
  }));
  owner.reset();
  map_texture_dispose(handle);
}

void MapDoesNotRenderIntoHeldSlot() {
  int64_t handle = CreateBufferMap();
  auto owner = last_owner.lock();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  std::vector<int> chosen_order;
  int previous = -1;
  size_t ready = 0;
  for (int i = 0; i < 40; ++i) {
    if (i > 0) {
      CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
    }
    auto newest = NewestReady();
    Choose(handle, newest);
    chosen_order.push_back(newest.slot);
    // The next frame renders while Flutter presents the frame chosen
    // before.
    ready = ReadyEvents().size();
    QueueRenderUpdate(handle);
    if (previous >= 0) PresentSlot(*owner, previous, chosen_order);
    previous = newest.slot;
  }
  {
    std::lock_guard lock(last_buffer_target->mutex);
    CHECK(last_buffer_target->renders_into_held == 0);
  }
  auto stats = Stats(handle);
  CHECK(stats.rendered_frames >= 40);
  CHECK(stats.skipped_renders == 0);
  CHECK(stats.max_slots_in_use <= 4);
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());
  owner.reset();
  map_texture_dispose(handle);
}

// Design D223 of the port-ffi-gesture-recognizer change.
void FrameIsPublishedAfterProducerSyncAndReleasedWhenSlotIsFree() {
  int64_t handle = CreateBufferMap();
  auto owner = last_owner.lock();
  FakeBufferTarget* target = last_buffer_target;
  std::atomic<int> releases{0};
  std::atomic<int> held_releases{0};
  ffi_wrappers::SetReleaseHook([&, target](mln_acquired_frame frame) {
    std::lock_guard lock(target->mutex);
    auto slot = target->frame_slots.find(frame);
    if (slot == target->frame_slots.end()) return;
    ++releases;
    if (target->held.count(slot->second) > 0) ++held_releases;
  });
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  std::vector<int> chosen_order;
  int previous = -1;
  size_t ready = 0;
  for (int i = 0; i < 20; ++i) {
    if (i > 0) {
      CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
    }
    auto newest = NewestReady();
    Choose(handle, newest);
    chosen_order.push_back(newest.slot);
    ready = ReadyEvents().size();
    QueueRenderUpdate(handle);
    if (previous >= 0) PresentSlot(*owner, previous, chosen_order);
    previous = newest.slot;
  }
  // The dispose releases the frames of held slots too.
  ffi_wrappers::SetReleaseHook(nullptr);
  CHECK(releases > 0);
  CHECK(held_releases == 0);
  int syncs_since_ready = 0;
  int ready_events = 0;
  for (const std::string& step : ffi_wrappers::FrameLog()) {
    if (step == "producer_sync") {
      ++syncs_since_ready;
    } else if (step.starts_with("ready ")) {
      ++ready_events;
      CHECK(syncs_since_ready > 0);
      syncs_since_ready = 0;
    }
  }
  CHECK(ready_events >= 20);
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).empty());
  owner.reset();
  map_texture_dispose(handle);
}

void FrameWithUnwaitableProducerSyncIsNotPublished() {
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  size_t ready = ReadyEvents().size();
  // The next frame renders once Dart has chosen this one.
  Choose(handle, NewestReady());
  ffi_wrappers::SetProducerSyncKind(MLN_GPU_SYNC_OPEN_GL_FENCE);
  QueueRenderUpdate(handle);
  CHECK(WaitFor([] {
    for (const std::string& message : RenderErrors()) {
      if (message.find("producer sync") != std::string::npos) return true;
    }
    return false;
  }));
  Sleep(200);
  CHECK(ReadyEvents().size() == ready);
  map_texture_dispose(handle);
}

// Design D226 of the port-ffi-gesture-recognizer change.
void PublishedFrameKeepsItsProjection() {
  int64_t handle = CreateBufferMap();
  auto owner = last_owner.lock();
  map_texture_set_camera(handle, 10, 20, 4, 30, 1);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  auto transforms = ffi_wrappers::RenderedTransforms();
  REQUIRE(!transforms.empty());
  if (!transforms.empty()) {
    const mln_frame_transform& expected = transforms.back();
    map_texture::FrameProjection published =
        owner->SlotFrameForTesting(NewestReady().slot).projection;
    const mln_vec4* columns[] = {&expected.matrix.x, &expected.matrix.y,
                                 &expected.matrix.z, &expected.matrix.w};
    for (int c = 0; c < 4; ++c) {
      CHECK(published.matrix[c * 4 + 0] == columns[c]->x);
      CHECK(published.matrix[c * 4 + 1] == columns[c]->y);
      CHECK(published.matrix[c * 4 + 2] == columns[c]->z);
      CHECK(published.matrix[c * 4 + 3] == columns[c]->w);
    }
    CHECK(published.clip_depth_range ==
          static_cast<uint32_t>(expected.clip_depth_range));
    CHECK(published.near_distance == expected.near_distance);
    CHECK(published.far_distance == expected.far_distance);
    CHECK(published.far_depth == expected.far_depth);
    CHECK(published.globe == expected.globe);
    // A rendered frame has a projection.
    CHECK(published.far_distance > published.near_distance);
  }
  owner.reset();
  map_texture_dispose(handle);
}

void IdleBufferMapRendersNothing() {
  int64_t handle = CreateBufferMap();
  auto owner = last_owner.lock();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  auto ready = NewestReady();
  Choose(handle, ready);
  owner->Present(ready.slot);
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  Sleep(10'000);
  CHECK(Stats(handle).rendered_frames == rendered);
  owner.reset();
  map_texture_dispose(handle);
}

void AllSlotsHeldWithoutPresent() {
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  // Dart chooses each frame, and Flutter never presents.
  for (int i = 0; i < 4; ++i) {
    size_t ready = ReadyEvents().size();
    CHECK(SelectNewest(handle) == MAP_TEXTURE_OK);
    QueueRenderUpdate(handle);
    if (i < 3) CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
  }
  CHECK(WaitFor([handle] { return Stats(handle).skipped_renders > 0; }));
  auto stats = Stats(handle);
  CHECK(stats.max_slots_in_use == 4);
  // A present frees the slots chosen before the presented one.
  size_t ready = ReadyEvents().size();
  auto owner = last_owner.lock();
  owner->Present(NewestReady().slot);
  CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
  owner.reset();
  map_texture_dispose(handle);
}

void SelectAfterDisposeReportsDisposed() {
  int64_t handle = CreateBufferMap();
  int64_t ids[4] = {};
  CHECK(map_texture_texture_ids(handle, ids, 4) == 4);
  CHECK(ids[0] == 50 && ids[3] == 53);
  map_texture_dispose(handle);
  CHECK(SelectNewest(handle) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_texture_ids(handle, ids, 4) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_set_camera(handle, 0, 0, 0, 0, 1) ==
        MAP_TEXTURE_ERROR_DISPOSED);
}

// Design D135.
void SurfaceMapHasSixSlotsWithOneTexture() {
  int64_t handle = CreateMap();
  int64_t ids[8] = {};
  CHECK(map_texture_texture_ids(handle, ids, 8) == 6);
  for (int i = 0; i < 6; ++i) CHECK(ids[i] == 42);
  CHECK(map_texture_select_newest(handle, nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_dispose(handle);
}

constexpr const char* kSetCacheSize =
    "mln_runtime_set_maximum_ambient_cache_size";

// The names of the calls recorded since the last map was created.
std::vector<std::string> CallNames() {
  std::vector<std::string> names;
  for (const auto& call : ffi_wrappers::Calls()) names.push_back(call.name);
  return names;
}

// The sizes passed to mln_runtime_set_maximum_ambient_cache_size since the
// last map was created.
std::vector<uint64_t> CacheSizes() {
  std::vector<uint64_t> sizes;
  for (const auto& call : ffi_wrappers::Calls()) {
    if (call.name == kSetCacheSize) sizes.push_back(call.size);
  }
  return sizes;
}

bool StyleLoaded() {
  auto names = CallNames();
  return !names.empty() && names.back() == "mln_map_set_style (URL)";
}

// Run this test before any test sets a maximum size, because the maximum size
// is process-wide.
void NoCacheSizeWithoutValue() {
  int64_t handle = CreateMap(/*style=*/false);
  map_texture_load_style_url(handle, "https://example.com/style.json");
  CHECK(WaitFor(StyleLoaded));
  CHECK(CacheSizes().empty());
  map_texture_dispose(handle);
}

void CacheSizeIsSetBeforeMapAndStyle() {
  CHECK(map_texture_set_maximum_cache_size(200 << 20) == MAP_TEXTURE_OK);
  int64_t handle = CreateMap(/*style=*/false);
  map_texture_load_style_url(handle, "https://example.com/style.json");
  CHECK(WaitFor(StyleLoaded));
  CHECK((CallNames() == std::vector<std::string>{
                            "mln_runtime_create", kSetCacheSize,
                            "mln_runtime_create_map",
                            "mln_map_set_style (URL)"}));
  CHECK((CacheSizes() == std::vector<uint64_t>{200 << 20}));
  map_texture_dispose(handle);
}

void CacheSizeAppliesToMapsCreatedAfterIt() {
  CHECK(map_texture_set_maximum_cache_size(200 << 20) == MAP_TEXTURE_OK);
  int64_t first = CreateMap(/*style=*/false);
  CHECK(map_texture_set_maximum_cache_size(10 << 20) == MAP_TEXTURE_OK);
  map_texture_load_style_url(first, "https://example.com/style.json");
  CHECK(WaitFor(StyleLoaded));
  CHECK((CacheSizes() == std::vector<uint64_t>{200 << 20}));
  int64_t second = CreateMap(/*style=*/false);
  CHECK((CacheSizes() == std::vector<uint64_t>{10 << 20}));
  map_texture_dispose(first);
  map_texture_dispose(second);
}

void NegativeCacheSizeIsRejected() {
  CHECK(map_texture_set_maximum_cache_size(10 << 20) == MAP_TEXTURE_OK);
  CHECK(map_texture_set_maximum_cache_size(-1) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  int64_t handle = CreateMap(/*style=*/false);
  CHECK((CacheSizes() == std::vector<uint64_t>{10 << 20}));
  map_texture_dispose(handle);
}

void ZeroCacheSizeIsApplied() {
  CHECK(map_texture_set_maximum_cache_size(0) == MAP_TEXTURE_OK);
  int64_t handle = CreateMap(/*style=*/false);
  CHECK((CacheSizes() == std::vector<uint64_t>{0}));
  map_texture_dispose(handle);
}

void CacheSizeFailureIsReportedAndMapRenders() {
  CHECK(map_texture_set_maximum_cache_size(10 << 20) == MAP_TEXTURE_OK);
  ffi_wrappers::Reset();
  ffi_wrappers::SetMaximumCacheSizeStatus(MLN_STATUS_NATIVE_ERROR);
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  int64_t handle = map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr,
                                      nullptr, 0, nullptr, nullptr, nullptr, -1, nullptr);
  ffi_wrappers::SetMaximumCacheSizeStatus(MLN_STATUS_OK);
  CHECK(handle > 0);
  CHECK(EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR).size() == 1);
  CHECK((CallNames() == std::vector<std::string>{
                            "mln_runtime_create", kSetCacheSize,
                            "mln_runtime_create_map"}));
  map_texture_load_style_json(handle, NextStyle().c_str());
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitFor([handle] { return Stats(handle).rendered_frames >= 1; }));
  map_texture_dispose(handle);
}

// CallNames() without the process-wide cache size call.
std::vector<std::string> InitCallNames() {
  std::vector<std::string> names;
  for (const auto& name : CallNames()) {
    if (name != kSetCacheSize) names.push_back(name);
  }
  return names;
}

void FirstMatchingHeaderRuleApplies() {
  // Strings the caller overwrites after the call.
  char url1[] = "https://tiles.example.com/v2/**";
  char name1[] = "X-Access-Key";
  char value1[] = "k2";
  char name2[] = "X-Other";
  char value2[] = "o";
  char url2[] = "https://tiles.example.com/**";
  char value3[] = "k1";
  int64_t handle = CreateMapWithRules(
      {url1, name1, value1, name2, value2, url2, name1, value3}, {2, 1});
  CHECK(handle > 0);
  for (char* text : {url1, name1, value1, name2, value2, url2, value3}) {
    std::memset(text, 'x', std::strlen(text));
  }
  using Headers = std::vector<ffi_wrappers::Header>;
  CHECK((ffi_wrappers::HeadersFor("https://tiles.example.com/v2/1/2/3.pbf") ==
         Headers{{"X-Access-Key", "k2"}, {"X-Other", "o"}}));
  CHECK((ffi_wrappers::HeadersFor("https://tiles.example.com/v1/1/2/3.pbf") ==
         Headers{{"X-Access-Key", "k1"}}));
  CHECK(ffi_wrappers::HeadersFor("https://fonts.example.org/a.pbf").empty());
  CHECK((InitCallNames() == std::vector<std::string>{
                                "mln_runtime_create",
                                "mln_runtime_set_resource_transform",
                                "mln_runtime_create_map"}));
  map_texture_dispose(handle);
}

void RuleWithoutHeadersAddsNone() {
  int64_t handle = CreateMapWithRules(
      {"https://a.example.com/**", "**", "X-Other", "o"}, {0, 1});
  CHECK(handle > 0);
  CHECK(ffi_wrappers::HeadersFor("https://a.example.com/x").empty());
  CHECK(ffi_wrappers::HeadersFor("https://b.example.com/x").size() == 1);
  map_texture_dispose(handle);
}

void NoHeaderTransformWithoutRules() {
  int64_t handle = CreateMap(/*style=*/false);
  CHECK((InitCallNames() == std::vector<std::string>{
                                "mln_runtime_create",
                                "mln_runtime_create_map"}));
  map_texture_dispose(handle);
}

// An HTTP server on 127.0.0.1 that records each request's head. It answers
// with an empty style, or keeps the requests waiting until it is destroyed.
class LocalServer {
 public:
  explicit LocalServer(bool answers) : answers_(answers) {
    listener_ = socket(AF_INET, SOCK_STREAM, 0);
    sockaddr_in address{};
    address.sin_family = AF_INET;
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    socklen_t size = sizeof(address);
    auto* generic = reinterpret_cast<sockaddr*>(&address);
    CHECK(bind(listener_, generic, size) == 0);
    CHECK(listen(listener_, 8) == 0);
    CHECK(getsockname(listener_, generic, &size) == 0);
    port_ = ntohs(address.sin_port);
    thread_ = std::thread([this] { Serve(); });
  }
  ~LocalServer() {
    stopped_ = true;
    thread_.join();
    for (int connection : waiting_) close(connection);
    close(listener_);
  }

  std::string Url(const std::string& path) const {
    return "http://127.0.0.1:" + std::to_string(port_) + path;
  }
  std::vector<std::string> Requests() {
    std::lock_guard lock(mutex_);
    return requests_;
  }

 private:
  void Serve() {
    while (!stopped_) {
      pollfd poll_listener{listener_, POLLIN, 0};
      if (poll(&poll_listener, 1, 20) <= 0) continue;
      int connection = accept(listener_, nullptr, nullptr);
      if (connection < 0) continue;
      std::string head;
      char buffer[1024];
      while (head.find("\r\n\r\n") == std::string::npos) {
        ssize_t count = read(connection, buffer, sizeof(buffer));
        if (count <= 0) break;
        head.append(buffer, count);
      }
      {
        std::lock_guard lock(mutex_);
        requests_.push_back(head);
      }
      if (!answers_) {
        waiting_.push_back(connection);
        continue;
      }
      const std::string body = R"({"version": 8, "sources": {}, "layers": []})";
      const std::string response =
          "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\n"
          "Connection: close\r\nContent-Length: " +
          std::to_string(body.size()) + "\r\n\r\n" + body;
      write(connection, response.data(), response.size());
      close(connection);
    }
  }

  const bool answers_;
  int listener_ = -1;
  int port_ = 0;
  std::atomic<bool> stopped_{false};
  std::mutex mutex_;
  std::vector<std::string> requests_;
  std::vector<int> waiting_;
  std::thread thread_;
};

// How often `text` is in `head`, compared without letter case.
int CountIn(std::string head, std::string text) {
  for (std::string* s : {&head, &text}) {
    std::transform(s->begin(), s->end(), s->begin(), ::tolower);
  }
  int count = 0;
  for (size_t at = head.find(text); at != std::string::npos;
       at = head.find(text, at + 1)) {
    ++count;
  }
  return count;
}

void RuleReplacesUserAgentOfMatchingRequests() {
  LocalServer server(/*answers=*/true);
  int64_t handle = CreateMapWithRules(
      {"http://127.0.0.1:*/ruled/**", "User-Agent", "TilesClient/2.0", "X-Key",
       "k1"},
      {2});
  map_texture_load_style_url(handle, server.Url("/ruled/style.json").c_str());
  CHECK(WaitFor([&] { return server.Requests().size() == 1; }));
  map_texture_load_style_url(handle, server.Url("/other/style.json").c_str());
  CHECK(WaitFor([&] { return server.Requests().size() == 2; }));
  auto requests = server.Requests();
  REQUIRE(requests.size() == 2);
  CHECK(CountIn(requests[0], "\r\nUser-Agent:") == 1);
  CHECK(CountIn(requests[0], "\r\nUser-Agent: TilesClient/2.0\r\n") == 1);
  CHECK(CountIn(requests[0], "\r\nX-Key: k1\r\n") == 1);
  CHECK(CountIn(requests[1], "\r\nUser-Agent:") == 1);
  CHECK(CountIn(requests[1], "TilesClient") == 0);
  CHECK(CountIn(requests[1], "X-Key") == 0);
  map_texture_dispose(handle);
}

// Dart refuses a rule with a header that MapLibre manages. From the C ABI,
// such a rule makes the requests that it matches fail.
void ManagedHeaderOfARuleFailsItsRequests() {
  LocalServer server(/*answers=*/true);
  int64_t handle = CreateMapWithRules(
      {"http://127.0.0.1:*/**", "Host", "secret", "X-Key", "k1"}, {2});
  CHECK(handle > 0);
  map_texture_load_style_url(handle, server.Url("/style.json").c_str());
  CHECK(WaitFor([] { return !LoadFailures().empty(); }));
  for (const auto& message : LoadFailures()) {
    CHECK(message.find("secret") == std::string::npos);
  }
  CHECK(server.Requests().empty());
  map_texture_dispose(handle);
}

// The runtime calls the transform for a request until it releases the rules,
// also while the map is disposed (design D488 of the adopt-ffi-0-202612-3
// change).
void DisposeWhileARequestWaits() {
  LocalServer server(/*answers=*/false);
  for (int i = 0; i < 20; ++i) {
    int64_t handle =
        CreateMapWithRules({"http://127.0.0.1:*/**", "X-Key", "k1"}, {1});
    map_texture_load_style_url(handle, server.Url("/style.json").c_str());
    // Half of the maps are disposed while their request may still start.
    if (i % 2 == 0) {
      size_t requests = i / 2;
      CHECK(WaitFor([&] { return server.Requests().size() > requests; }));
    }
    map_texture_dispose(handle);
    FinishReleases();
  }
}

int64_t CreateMapWithUserAgent(const char* user_agent) {
  FinishReleases();
  ffi_wrappers::Reset();
  return map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 0,
                            user_agent, nullptr, nullptr, -1, nullptr);
}

void UserAgentSetsRuntimeOption() {
  int64_t handle = CreateMapWithUserAgent("ExampleApp/1.2 (+https://example.com)");
  CHECK(handle > 0);
  CHECK(ffi_wrappers::LastUserAgent() ==
        "ExampleApp/1.2 (+https://example.com)");
  map_texture_dispose(handle);
}

void NoUserAgentKeepsDefault() {
  for (const char* user_agent : {static_cast<const char*>(nullptr), ""}) {
    int64_t handle = CreateMapWithUserAgent(user_agent);
    CHECK(handle > 0);
    CHECK(ffi_wrappers::LastUserAgent() == "<null>");
    map_texture_dispose(handle);
  }
}

void DrapeMemoryLimitSetsMapOption() {
  for (int64_t limit : {int64_t{268435456}, int64_t{0}}) {
    FinishReleases();
    ffi_wrappers::Reset();
    int64_t handle = map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr,
                                        nullptr, 0, nullptr, nullptr, nullptr,
                                        limit, nullptr);
    CHECK(handle > 0);
    CHECK(ffi_wrappers::LastDrapeMemoryLimit() ==
          static_cast<uint64_t>(limit));
    map_texture_dispose(handle);
  }
}

void NegativeDrapeMemoryLimitSetsNone() {
  int64_t handle = CreateMapWithUserAgent(nullptr);
  CHECK(handle > 0);
  CHECK(!ffi_wrappers::LastDrapeMemoryLimit());
  map_texture_dispose(handle);
}

void EmptyAssetPathKeepsDefault() {
  int64_t handle = CreateMap(/*style=*/false);
  CHECK(ffi_wrappers::LastAssetPath() == "<null>");
  map_texture_dispose(handle);
}

void InvalidRuleArraysFailCreate() {
  std::string error;
  ffi_wrappers::Reset();
  char* message = nullptr;
  CHECK(map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 1, nullptr, nullptr, nullptr, -1,
                           &message) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(message != nullptr);
  map_texture_string_free(message);
  CHECK(CreateMapWithRules({"https://a.example.com/**"}, {-1}, &error) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(!error.empty());
  // A null out_error is allowed.
  CHECK(map_texture_create(kEngine, 2.0, 1, kEventPort, nullptr, nullptr, nullptr, 0, nullptr, nullptr, nullptr, -1,
                           nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(ffi_wrappers::Calls().empty());
}

void FailedInitReportsMessage() {
  ffi_wrappers::Reset();
  ffi_wrappers::SetRuntimeCreateResult(MLN_STATUS_NATIVE_ERROR, "no runtime");
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  char* message = nullptr;
  int64_t result = map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr,
                                      nullptr, 0, nullptr, nullptr, nullptr, -1, &message);
  ffi_wrappers::SetRuntimeCreateResult(MLN_STATUS_OK, "");
  std::string error = message == nullptr ? "" : message;
  map_texture_string_free(message);
  CHECK(result == MAP_TEXTURE_ERROR_CREATE_FAILED);
  CHECK(error.find("mln_runtime_create") != std::string::npos);
  CHECK(error.find("no runtime") != std::string::npos);
}

// The start steps in the trace, without their times and map addresses.
std::vector<std::string> TracedStart() {
  char* trace = map_texture_trace_for_testing();
  std::istringstream lines(trace);
  map_texture_string_free(trace);
  const std::string marker = " start: ";
  std::vector<std::string> steps;
  for (std::string line; std::getline(lines, line);) {
    size_t at = line.find(marker);
    if (at != std::string::npos) steps.push_back(line.substr(at + marker.size()));
  }
  return steps;
}

void StartStepsAreTraced() {
  map_texture_set_trace_for_testing(1);
  int64_t handle = CreateMap(/*style=*/false);
  CHECK((TracedStart() == std::vector<std::string>{
                              "render target", "map thread", "paths",
                              "mln_runtime_create", "mln_runtime_create_map",
                              "mln_map_set_options", "done"}));
  map_texture_dispose(handle);
  map_texture_set_trace_for_testing(0);
}

void FailedStartIsTraced() {
  map_texture_set_trace_for_testing(1);
  ffi_wrappers::SetRuntimeCreateResult(MLN_STATUS_NATIVE_ERROR, "no runtime");
  map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 0, nullptr,
                     nullptr, nullptr, -1, nullptr);
  ffi_wrappers::SetRuntimeCreateResult(MLN_STATUS_OK, "");
  auto steps = TracedStart();
  map_texture_set_trace_for_testing(0);
  CHECK(steps.size() >= 2 && steps.back() == "released");
  CHECK(steps.size() >= 2 && steps[steps.size() - 2].starts_with("failed: ") &&
        steps[steps.size() - 2].find("no runtime") != std::string::npos);
}

// A style whose symbol layer needs glyphs of a font that the `glyphs` URL,
// a missing directory, doesn't have.
constexpr char kMissingGlyphsStyle[] = R"({"version": 8,
  "glyphs": "file:///mapigrade-missing-glyphs/{fontstack}/{range}.pbf",
  "sources": {"point": {"type": "geojson", "data": {
    "type": "Feature", "properties": {},
    "geometry": {"type": "Point", "coordinates": [0, 0]}}}},
  "layers": [{"id": "label", "type": "symbol", "source": "point",
    "layout": {"text-field": "A", "text-font": ["Missing Font"]}}]})";

void GlyphFailureIsReportedAsLoadFailure() {
  int64_t handle = CreateMap(/*style=*/false);
  map_texture_load_style_json(handle, kMissingGlyphsStyle);
  map_texture_resize(handle, 120, 90, 2.0);
  map_texture_set_camera(handle, 0, 0, 4, 0, 1);
  SurfaceDart dart(handle);
  CHECK(WaitFor([] { return !LoadFailures().empty(); }));
  auto reported = LoadFailures();
  CHECK(!reported.empty() &&
        reported[0].starts_with(
            "Failed to load glyph range 0-255 for font stack Missing Font: "));
  map_texture_dispose(handle);
}

void MapKeepsItsEngineToken() {
  int64_t handle = CreateMapWithRules({}, {}, nullptr, kOtherEngine);
  CHECK(handle > 0);
  CHECK(last_engine == kOtherEngine);
  auto owner = last_owner.lock();
  CHECK(owner && owner->engine() == kOtherEngine);
  owner.reset();
  map_texture_dispose(handle);
}

void DisposeEngineMapsDisposesOnlyThatEngine() {
  int64_t first = CreateMap(/*style=*/false);
  // Without the reset of CreateMapWithRules, which the live map uses.
  int64_t second =
      map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 0, nullptr, nullptr, nullptr, -1, nullptr);
  int64_t other = map_texture_create(kOtherEngine, 2.0, 1, kEventPort, FakePost, nullptr,
                                     nullptr, 0, nullptr, nullptr, nullptr, -1, nullptr);
  CHECK(second > 0);
  CHECK(other > 0);
  map_texture::DisposeEngineMaps(kEngine);
  map_texture_stats stats{};
  CHECK(map_texture_get_stats(first, &stats) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_get_stats(second, &stats) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_load_style_url(first, "https://example.com") ==
        MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_dispose(second) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_get_stats(other, &stats) == MAP_TEXTURE_OK);
  CHECK(map_texture_dispose(other) == MAP_TEXTURE_OK);
}

void DisposeEngineMapsFinishesEarlierDispose() {
  int64_t handle = CreateMap(/*style=*/false);
  FakeSurfaceTarget::unregister_calls = 0;
  map_texture_dispose(handle);
  map_texture::DisposeEngineMaps(kEngine);
  CHECK(FakeSurfaceTarget::unregister_calls == 1);
  // The unregistration that the release thread posted does nothing.
  RunPlatformTasks();
  CHECK(FakeSurfaceTarget::unregister_calls == 1);
}

void DisposeReturnsWhileMapThreadIsBlocked() {
  int64_t handle = CreateMap();
  CHECK(WaitFor([] { return !EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).empty(); }));
  auto blocked = std::make_shared<std::atomic<bool>>(true);
  auto entered = std::make_shared<std::atomic<bool>>(false);
  last_owner.lock()->RunTargetTask(
      [blocked, entered](bool, const TargetSize&) {
        entered->store(true);
        auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(10);
        while (blocked->load() && std::chrono::steady_clock::now() < deadline) {
          std::this_thread::sleep_for(std::chrono::milliseconds(1));
        }
      },
      /*wait=*/false);
  CHECK(WaitFor([entered] { return entered->load(); }));
  FakeSurfaceTarget::unregister_calls = 0;
  auto start = std::chrono::steady_clock::now();
  CHECK(map_texture_dispose(handle) == MAP_TEXTURE_OK);
  auto elapsed = std::chrono::steady_clock::now() - start;
  CHECK(elapsed < std::chrono::milliseconds(100));
  size_t events_before = 0;
  {
    std::lock_guard lock(events_mutex);
    events_before = events.size();
  }
  CHECK(map_texture_wait_for_releases_for_testing(50) == 0);
  CHECK(FakeSurfaceTarget::unregister_calls == 0);
  *blocked = false;
  FinishReleases();
  CHECK(FakeSurfaceTarget::unregister_calls == 1);
  std::lock_guard lock(events_mutex);
  CHECK(events.size() == events_before);
}

// Design D477 of the limit-session-waits change: an engine's detach waits at
// most 1 s for a map thread that doesn't stop, and the release thread
// finishes that map's release afterwards.
void DisposeEngineMapsReturnsWhileMapThreadIsBlocked() {
  CreateMap();
  CHECK(WaitFor([] { return !EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).empty(); }));
  auto blocked = std::make_shared<std::atomic<bool>>(true);
  auto entered = std::make_shared<std::atomic<bool>>(false);
  last_owner.lock()->RunTargetTask(
      [blocked, entered](bool, const TargetSize&) {
        entered->store(true);
        auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(10);
        while (blocked->load() && std::chrono::steady_clock::now() < deadline) {
          std::this_thread::sleep_for(std::chrono::milliseconds(1));
        }
      },
      /*wait=*/false);
  CHECK(WaitFor([entered] { return entered->load(); }));
  FakeSurfaceTarget::unregister_calls = 0;
  auto start = std::chrono::steady_clock::now();
  map_texture::DisposeEngineMaps(kEngine);
  auto elapsed = std::chrono::steady_clock::now() - start;
  CHECK(elapsed < std::chrono::milliseconds(1'500));
  CHECK(FakeSurfaceTarget::unregister_calls == 0);
  *blocked = false;
  CHECK(WaitFor([] {
    RunPlatformTasks();
    return FakeSurfaceTarget::unregister_calls == 1;
  }));
}

void ReleaseThreadStartsAgainAfterExit() {
  for (int i = 0; i < 3; ++i) {
    int64_t handle = CreateMap(/*style=*/false);
    FakeSurfaceTarget::unregister_calls = 0;
    map_texture_dispose(handle);
    // Exits the release thread; the next dispose starts it again.
    FinishReleases();
    CHECK(FakeSurfaceTarget::unregister_calls == 1);
  }
}

void UnknownEngineFailsCreate() {
  std::string error;
  int64_t result = CreateMapWithRules({}, {}, &error, /*engine=*/99);
  CHECK(result == MAP_TEXTURE_ERROR_CREATE_FAILED);
  CHECK(error == map_texture::kEngineDetachedError);
  // The map thread doesn't start.
  CHECK(ffi_wrappers::Calls().empty());
}

// Overlays (designs D198, D199, D201 and D203 of the
// add-mapigrade-polyline-layer change, D333 to D342 of the add-style-overlay
// change).

// A style with an empty GeoJSON source, so that it loads without network
// access: two non-symbol layers, then two symbol layers.
constexpr char kOverlayStyle[] = R"({"version": 8,
  "sources": {"s": {"type": "geojson", "data": {"type": "FeatureCollection", "features": []}}},
  "layers": [{"id": "background", "type": "background", "paint": {"background-color": "#ffffff"}},
    {"id": "water", "type": "fill", "source": "s"},
    {"id": "road", "type": "line", "source": "s"},
    {"id": "road_label", "type": "symbol", "source": "s"},
    {"id": "poi", "type": "symbol", "source": "s"}]})";

// Another style, with other layer IDs.
constexpr char kOverlayStyle2[] = R"({"version": 8,
  "sources": {"s": {"type": "geojson", "data": {"type": "FeatureCollection", "features": []}}},
  "layers": [{"id": "land", "type": "background", "paint": {"background-color": "#eeeeee"}},
    {"id": "street", "type": "line", "source": "s"},
    {"id": "label", "type": "symbol", "source": "s"}]})";

// A line along the meridian from 20 degrees south to 20 degrees north, as
// kLineStyle has, with the property v = `v`.
std::string LineGeoJson(int v) {
  return R"({"type": "FeatureCollection", "features": [{"type": "Feature", "id": 1,)"
         R"( "properties": {"v": )" +
         std::to_string(v) +
         R"(}, "geometry": {"type": "LineString", "coordinates": [[0, -20], [0, 20]]}}]})";
}

// The IDs that the tests give the layer `index` and the source `index` of the
// overlay `id`. The core takes any ID (design D333).
std::string LayerId(int64_t id, int index) {
  return "o" + std::to_string(id) + "-" + std::to_string(index);
}

std::string SourceId(int64_t id, int index = 0) {
  return "o" + std::to_string(id) + "-s" + std::to_string(index);
}

// The line layer `index` of the overlay `id`, from the source `source`.
std::string LineLayerJson(int64_t id, int index, const std::string& source,
                          const char* width = "4") {
  return R"({"id": ")" + LayerId(id, index) +
         R"(", "type": "line", "source": ")" + source +
         R"(", "paint": {"line-width": )" + width + R"(, "line-color": "#0000ff"}})";
}

// `count` line layers of the overlay `id` from its source 0, each 4 logical
// pixels wide.
std::string LineLayersJson(int64_t id, int count, const char* width = "4") {
  std::string json = "[";
  for (int i = 0; i < count; ++i) {
    if (i > 0) json += ", ";
    json += LineLayerJson(id, i, SourceId(id), width);
  }
  return json + "]";
}

// The JSON of a GeoJSON source without data, as Dart sends it (design D335).
std::string GeoJsonSourceJson(bool line_metrics = false) {
  return std::string(R"({"type": "geojson", "data": {"type": "FeatureCollection", "features": []})") +
         (line_metrics ? R"(, "lineMetrics": true})" : "}");
}

int32_t SetJsonSource(int64_t handle, int64_t id, const std::string& source_id,
                      const std::string& json, std::string* error = nullptr) {
  char* message = nullptr;
  int32_t status = map_texture_overlay_set_source(
      handle, id, source_id.c_str(), MAP_TEXTURE_SOURCE_JSON, json.c_str(),
      nullptr, 0, &message);
  if (error != nullptr) *error = message == nullptr ? "" : message;
  map_texture_string_free(message);
  return status;
}

// Sets the GeoJSON source `index` of the overlay `id` and its data.
int32_t SetOverlaySource(int64_t handle, int64_t id, const std::string& geojson,
                         std::string* error = nullptr, int index = 0,
                         bool line_metrics = false) {
  char* message = nullptr;
  int32_t status = map_texture_overlay_set_source(
      handle, id, SourceId(id, index).c_str(), MAP_TEXTURE_SOURCE_GEOJSON,
      GeoJsonSourceJson(line_metrics).c_str(),
      reinterpret_cast<const uint8_t*>(geojson.data()),
      static_cast<int64_t>(geojson.size()), &message);
  if (error != nullptr) *error = message == nullptr ? "" : message;
  map_texture_string_free(message);
  return status;
}

int32_t SetOverlayLayers(int64_t handle, int64_t id, const std::string& layers,
                         int32_t placement = 0, const char* below = nullptr,
                         int64_t child = 0, int64_t seq = 0) {
  return map_texture_overlay_set_layers(handle, id, layers.c_str(), placement,
                                        below, child, seq);
}

// The IDs of the style's layers in style order.
std::vector<std::string> LayerIds() {
  auto owner = last_owner.lock();
  std::vector<std::string> ids;
  if (!owner) return ids;
  auto layers = owner->ListStyleLayersForTesting();
  if (!layers) return ids;
  for (const auto& layer : *layers) ids.push_back(layer.id);
  return ids;
}

std::string OverlaySourceOfLayer(const std::string& layer_id) {
  auto owner = last_owner.lock();
  auto layers = owner->ListStyleLayersForTesting();
  if (!layers) return "<no list>";
  for (const auto& layer : *layers) {
    if (layer.id == layer_id) return layer.source;
  }
  return "<no layer>";
}

bool WaitForLayers(const std::vector<std::string>& expected) {
  return WaitFor([&] { return LayerIds() == expected; });
}

std::vector<std::string> RenderErrors() {
  std::vector<std::string> messages;
  for (const Event& event : EventsOfType(MAP_TEXTURE_EVENT_RENDER_ERROR)) {
    messages.push_back(event.message);
  }
  return messages;
}

std::vector<Event> OverlayFailures() {
  return EventsOfType(MAP_TEXTURE_EVENT_OVERLAY_FAILED);
}

// Waits for `count` overlay reported, then for 200 ms more, and returns the
// reported.
std::vector<Event> WaitForOverlayFailures(size_t count) {
  CHECK(WaitFor([count] { return OverlayFailures().size() >= count; }));
  Sleep(200);
  return OverlayFailures();
}

// A surface map with kOverlayStyle loaded, at kQueryZoom over the meridian.
int64_t CreateOverlayMap() {
  int64_t handle = CreateMap(false);
  map_texture_load_style_json(handle, kOverlayStyle);
  map_texture_resize(handle, 120, 90, 2.0);
  map_texture_set_camera(handle, 0, 0, kQueryZoom, 0, 1);
  CHECK(WaitForStyleLoaded());
  // The style-loaded event comes from the runtime's event thread, so the map
  // thread may update the camera after it; the calls that the test records
  // start after that update.
  CHECK(WaitFor([] {
    return !ffi_wrappers::CallNames("mln_map_update_camera").empty();
  }));
  ffi_wrappers::Reset();
  return handle;
}

const std::vector<std::string> kStyleIds = {"background", "water", "road",
                                            "road_label", "poi"};

void OverlayAppearsInStyleBelowLabels() {
  int64_t handle = CreateOverlayMap();
  CHECK(WaitForLayers(kStyleIds));
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(1)) == MAP_TEXTURE_OK);
  // A source alone is added with its data, and adds no layer.
  CHECK(WaitFor([] { return ffi_wrappers::Calls().size() >= 2; }));
  CHECK(LayerIds() == kStyleIds);
  CHECK(SetOverlayLayers(handle, 1, LineLayersJson(1, 2)) == MAP_TEXTURE_OK);
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o1-1",
                       "road_label", "poi"})));
  CHECK(OverlaySourceOfLayer("o1-0") == "o1-s0");
  auto calls = ffi_wrappers::Calls();
  REQUIRE(calls.size() == 4);
  CHECK(calls[0].name == "mln_map_add_style_source_json");
  CHECK(calls[0].id == "o1-s0");
  CHECK(calls[1].name == "mln_map_set_geo_json_source_data");
  CHECK(calls[1].id == "o1-s0");
  // From the top layer down, each before the one above it.
  CHECK(calls[2].name == "mln_map_add_style_layer_json");
  CHECK(calls[2].id == "o1-1");
  CHECK(calls[2].before == "road_label");
  CHECK(calls[3].id == "o1-0");
  CHECK(calls[3].before == "o1-1");
  // The map draws it: a rendered query at the line finds the feature.
  {
    SurfaceDart dart(handle);
    REQUIRE(Settled(handle, 1));
    Event hit = Query(handle, QuerySquare(2));
    CHECK(hit.status == 0);
    CHECK(hit.message.find(R"("source":"o1-s0")") != std::string::npos);
    CHECK(hit.message.find(R"("v":1)") != std::string::npos);
  }
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

void OverlayDataChangeSendsOnlyData() {
  int64_t handle = CreateOverlayMap();
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 2));
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o1-1",
                       "road_label", "poi"})));
  ffi_wrappers::Reset();
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(2)) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] {
    return !ffi_wrappers::CallNames("mln_map_set_geo_json_source_data").empty();
  }));
  Sleep(200);
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{"mln_map_set_geo_json_source_data"}));
  // The same layers again, with the same placement and order key, submit
  // nothing; neither does the source without data.
  SetOverlayLayers(handle, 1, LineLayersJson(1, 2));
  CHECK(map_texture_overlay_set_source(
            handle, 1, "o1-s0", MAP_TEXTURE_SOURCE_GEOJSON,
            GeoJsonSourceJson().c_str(), nullptr, 0, nullptr) == MAP_TEXTURE_OK);
  Sleep(200);
  CHECK(ffi_wrappers::Calls().size() == 1);
  {
    SurfaceDart dart(handle);
    REQUIRE(Settled(handle, 1));
    CHECK(Query(handle, QuerySquare(2)).message.find(R"("v":2)") !=
          std::string::npos);
  }
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

void OverlayRemoveDeletesLayersThenSource() {
  int64_t handle = CreateOverlayMap();
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 2));
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o1-1",
                       "road_label", "poi"})));
  ffi_wrappers::Reset();
  CHECK(map_texture_overlay_remove(handle, 1) == MAP_TEXTURE_OK);
  CHECK(WaitForLayers(kStyleIds));
  CHECK(WaitFor([] { return ffi_wrappers::Calls().size() >= 3; }));
  auto calls = ffi_wrappers::Calls();
  REQUIRE(calls.size() == 3);
  CHECK(calls[0].name == "mln_map_remove_style_layer");
  CHECK(calls[1].name == "mln_map_remove_style_layer");
  CHECK(calls[2].name == "mln_map_remove_style_source");
  CHECK(calls[2].id == "o1-s0");
  // Removing a source that a layer still uses fails, so no error means the
  // layers were removed first; and the overlay can be added again under the
  // same ID.
  Sleep(200);
  CHECK(RenderErrors().empty());
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1));
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "road_label",
                       "poi"})));
  CHECK(map_texture_overlay_remove(handle, 2) == MAP_TEXTURE_OK);
  Sleep(100);
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

void InvalidOverlaySourceArgumentsAreRejected() {
  int64_t handle = CreateOverlayMap();
  const std::string json = GeoJsonSourceJson();
  const std::string data = LineGeoJson(1);
  const auto* bytes = reinterpret_cast<const uint8_t*>(data.data());
  const auto length = static_cast<int64_t>(data.size());
  auto set = [&](const char* source_id, int32_t kind, const char* source_json,
                 const uint8_t* geojson, int64_t geojson_length) {
    char* message = nullptr;
    int32_t status = map_texture_overlay_set_source(
        handle, 1, source_id, kind, source_json, geojson, geojson_length,
        &message);
    // An error message comes with a refusal for the arguments.
    CHECK((message != nullptr) == (status == MAP_TEXTURE_ERROR_INVALID_ARGUMENT));
    map_texture_string_free(message);
    return status;
  };
  const int32_t invalid = MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  CHECK(set(nullptr, MAP_TEXTURE_SOURCE_GEOJSON, json.c_str(), bytes, length) == invalid);
  CHECK(set("", MAP_TEXTURE_SOURCE_GEOJSON, json.c_str(), bytes, length) == invalid);
  CHECK(set("a", -1, json.c_str(), bytes, length) == invalid);
  CHECK(set("a", 2, json.c_str(), bytes, length) == invalid);
  CHECK(set("a", MAP_TEXTURE_SOURCE_GEOJSON, nullptr, bytes, length) == invalid);
  CHECK(set("a", MAP_TEXTURE_SOURCE_GEOJSON, "", bytes, length) == invalid);
  CHECK(set("a", MAP_TEXTURE_SOURCE_GEOJSON, json.c_str(), bytes, 0) == invalid);
  CHECK(set("a", MAP_TEXTURE_SOURCE_GEOJSON, json.c_str(), nullptr, length) == invalid);
  // Only a GeoJSON source takes data.
  CHECK(set("a", MAP_TEXTURE_SOURCE_JSON, json.c_str(), bytes, length) == invalid);
  CHECK(map_texture_overlay_set_source(handle, 1, nullptr, 0, nullptr, nullptr, 0,
                                       nullptr) == invalid);
  CHECK(map_texture_overlay_remove_source(handle, 1, nullptr) == invalid);
  CHECK(map_texture_overlay_remove_source(handle, 1, "none") == MAP_TEXTURE_OK);
  CHECK(set("a", MAP_TEXTURE_SOURCE_GEOJSON, json.c_str(), bytes, length) ==
        MAP_TEXTURE_OK);
  CHECK(set("b", MAP_TEXTURE_SOURCE_GEOJSON, json.c_str(), nullptr, 0) ==
        MAP_TEXTURE_OK);
  CHECK(set("c", MAP_TEXTURE_SOURCE_JSON, json.c_str(), nullptr, 0) ==
        MAP_TEXTURE_OK);
  map_texture_dispose(handle);
  CHECK(SetOverlaySource(handle, 1, data) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_overlay_remove_source(handle, 1, "a") ==
        MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_overlay_remove(handle, 1) == MAP_TEXTURE_ERROR_DISPOSED);
}

// MapLibre prepares the GeoJSON in the background (design D224), so GeoJSON
// that it can't use is reported once the source is installed. The overlay's
// layers stay.
void InvalidGeoJsonIsReportedAsRejected() {
  int64_t handle = CreateOverlayMap();
  CHECK(WaitForLayers(kStyleIds));
  CHECK(SetOverlaySource(handle, 1, "not geojson") == MAP_TEXTURE_OK);
  CHECK(SetOverlayLayers(handle, 1, LineLayersJson(1, 1)) == MAP_TEXTURE_OK);
  auto reported = WaitForOverlayFailures(1);
  REQUIRE(reported.size() == 1);
  CHECK(reported[0].status == MAP_TEXTURE_OVERLAY_REJECTED);
  CHECK(reported[0].id == "o1-s0");
  CHECK(reported[0].message.find("mln_map_set_geo_json_source_data") !=
        std::string::npos);
  CHECK((LayerIds() == std::vector<std::string>{"background", "water", "road",
                                                "o1-0", "road_label", "poi"}));
  // Valid data afterwards is drawn.
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(3)) == MAP_TEXTURE_OK);
  {
    SurfaceDart dart(handle);
    CHECK(WaitFor([handle] {
      return Query(handle, QuerySquare(2)).message.find(R"("v":3)") !=
             std::string::npos;
    }));
  }
  CHECK(OverlayFailures().size() == 1);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void InvalidOverlayLayersAreRejected() {
  int64_t handle = CreateOverlayMap();
  const int32_t invalid = MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  CHECK(SetOverlayLayers(handle, 1, R"([{"type": "line"}])") == invalid);
  CHECK(SetOverlayLayers(handle, 1, R"([{"id": "", "type": "line"}])") == invalid);
  CHECK(SetOverlayLayers(handle, 1, R"([{"id": 4, "type": "line"}])") == invalid);
  CHECK(SetOverlayLayers(handle, 1, R"([{"id": "a", "source": 4}])") == invalid);
  CHECK(SetOverlayLayers(handle, 1, R"([{"id": "a"}, {"id": "a"}])") == invalid);
  CHECK(SetOverlayLayers(handle, 1, "{}") == invalid);
  CHECK(map_texture_overlay_set_layers(handle, 1, nullptr, 0, nullptr, 0, 0) ==
        invalid);
  CHECK(SetOverlayLayers(handle, 1, LineLayersJson(1, 1), 3) == invalid);
  CHECK(SetOverlayLayers(handle, 1, LineLayersJson(1, 1), 1, nullptr) == invalid);
  CHECK(SetOverlayLayers(handle, 1, LineLayersJson(1, 1), 1, "") == invalid);
  CHECK(SetOverlayLayers(handle, 1, "[]") == MAP_TEXTURE_OK);

  CHECK(map_texture_overlay_set_layer_properties(handle, 1, nullptr, "{}", "{}") ==
        invalid);
  CHECK(map_texture_overlay_set_layer_properties(handle, 1, "a", nullptr, "{}") ==
        invalid);
  CHECK(map_texture_overlay_set_layer_properties(handle, 1, "a", "{}", nullptr) ==
        invalid);
  CHECK(map_texture_overlay_set_layer_properties(handle, 1, "a", "{}", "[]") ==
        invalid);
  // Properties of a layer that the overlay doesn't have change nothing.
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "a", "{}", R"({"line-width": 2})") == MAP_TEXTURE_OK);

  const std::vector<uint8_t> pixels(2 * 2 * 4, 255);
  CHECK(map_texture_overlay_set_image(handle, 1, nullptr, pixels.data(), 16, 2, 2,
                                      1.0, 0) == invalid);
  CHECK(map_texture_overlay_set_image(handle, 1, "", pixels.data(), 16, 2, 2, 1.0,
                                      0) == invalid);
  CHECK(map_texture_overlay_set_image(handle, 1, "i", nullptr, 16, 2, 2, 1.0, 0) ==
        invalid);
  CHECK(map_texture_overlay_set_image(handle, 1, "i", pixels.data(), 15, 2, 2, 1.0,
                                      0) == invalid);
  CHECK(map_texture_overlay_set_image(handle, 1, "i", pixels.data(), 16, 2, 2, 0.0,
                                      0) == invalid);
  CHECK(map_texture_overlay_remove_image(handle, 1, nullptr) == invalid);
  CHECK(map_texture_overlay_remove_image(handle, 1, "none") == MAP_TEXTURE_OK);

  Sleep(100);
  CHECK(LayerIds() == kStyleIds);
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
  CHECK(SetOverlayLayers(handle, 1, "[]") == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_overlay_set_layer_properties(handle, 1, "a", "{}", "{}") ==
        MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_overlay_set_image(handle, 1, "i", pixels.data(), 16, 2, 2, 1.0,
                                      0) == MAP_TEXTURE_ERROR_DISPOSED);
  CHECK(map_texture_overlay_remove_image(handle, 1, "i") ==
        MAP_TEXTURE_ERROR_DISPOSED);
}

void OverlaysAtSameAnchorFollowOrderKeyInStyle() {
  int64_t handle = CreateOverlayMap();
  for (int64_t id : {1, 3}) {
    SetOverlaySource(handle, id, LineGeoJson(1));
    SetOverlayLayers(handle, id, LineLayersJson(id, 1), 0, nullptr, id, id);
  }
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o3-0",
                       "road_label", "poi"})));
  // Added later, between the two by its order key.
  SetOverlaySource(handle, 2, LineGeoJson(1));
  SetOverlayLayers(handle, 2, LineLayersJson(2, 2), 0, nullptr, 2, 2);
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o2-0", "o2-1",
                       "o3-0", "road_label", "poi"})));
  // An order key change moves the layers without adding them again.
  ffi_wrappers::Reset();
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1), 0, nullptr, 9, 1);
  CHECK((WaitForLayers({"background", "water", "road", "o2-0", "o2-1", "o3-0",
                       "o1-0", "road_label", "poi"})));
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{"mln_map_move_style_layer"}));
  // A placement change moves them too.
  ffi_wrappers::Reset();
  SetOverlayLayers(handle, 2, LineLayersJson(2, 2), 1, "water", 2, 2);
  CHECK((WaitForLayers({"background", "o2-0", "o2-1", "water", "road", "o3-0",
                       "o1-0", "road_label", "poi"})));
  CHECK(ffi_wrappers::CallNames("mln_map_add_style_layer_json").empty());
  CHECK(ffi_wrappers::CallNames("mln_map_remove_style_layer").empty());
  // A changed layer is removed and added again, in place; the other layer of
  // its overlay stays (design D338).
  ffi_wrappers::Reset();
  SetOverlayLayers(handle, 2,
                   "[" + LineLayerJson(2, 0, SourceId(2), "8") + ", " +
                       LineLayerJson(2, 1, SourceId(2)) + "]",
                   1, "water", 2, 2);
  CHECK(WaitFor([] {
    return !ffi_wrappers::CallNames("mln_map_add_style_layer_json").empty();
  }));
  CHECK((WaitForLayers({"background", "o2-0", "o2-1", "water", "road", "o3-0",
                       "o1-0", "road_label", "poi"})));
  auto calls = ffi_wrappers::Calls();
  REQUIRE(calls.size() == 2);
  CHECK(calls[0].name == "mln_map_remove_style_layer" && calls[0].id == "o2-0");
  CHECK(calls[1].name == "mln_map_add_style_layer_json" && calls[1].id == "o2-0" &&
        calls[1].before == "o2-1");
  Sleep(200);
  CHECK(ffi_wrappers::Calls().size() == 2);
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

void OverlaysAreInstalledAgainAfterStyleLoad() {
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  for (int64_t id : {1, 2}) {
    SetOverlaySource(handle, id, LineGeoJson(1));
    SetOverlayLayers(handle, id, LineLayersJson(id, 1), 0, nullptr, id, id);
  }
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o2-0",
                       "road_label", "poi"})));
  REQUIRE(Settled(handle, 1));
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  map_texture_load_style_json(handle, kOverlayStyle2);
  // Commands between the load and the install apply: new data for 1, and 2
  // moves to the top.
  SetOverlaySource(handle, 1, LineGeoJson(2));
  SetOverlayLayers(handle, 2, LineLayersJson(2, 1), 2, nullptr, 2, 2);
  CHECK(WaitForStyleLoaded());
  CHECK((WaitForLayers({"land", "street", "o1-0", "label", "o2-0"})));
  CHECK(OverlaySourceOfLayer("o1-0") == "o1-s0");
  REQUIRE(Settled(handle, 1));
  Event hit = Query(handle, QuerySquare(2));
  CHECK(hit.message.find(R"("source":"o1-s0")") != std::string::npos);
  CHECK(hit.message.find(R"("v":2)") != std::string::npos);
  CHECK(hit.message.find(R"("source":"o2-s0")") != std::string::npos);
  // Loading the first style again puts them back below its labels.
  map_texture_load_style_json(handle, kOverlayStyle);
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "road_label",
                       "poi", "o2-0"})));
  Sleep(200);
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

void OverlaySetBeforeStyleLoadsIsInstalledWhenItLoads() {
  int64_t handle = CreateMap(false);
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1), 1, "water");
  map_texture_resize(handle, 120, 90, 2.0);
  Sleep(200);
  // Nothing is placed, and no missing layer is reported, before a style.
  CHECK(ffi_wrappers::CallNames("mln_map_").empty());
  CHECK(OverlayFailures().empty());
  map_texture_load_style_json(handle, kOverlayStyle);
  CHECK((WaitForLayers({"background", "o1-0", "water", "road", "road_label",
                       "poi"})));
  CHECK(LoadFailures().empty());
  CHECK(OverlayFailures().empty());
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void MissingBelowLayerIsReportedOncePerStyleLoad() {
  int64_t handle = CreateOverlayMap();
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1), 1, "road-label");
  // On top, and reported.
  CHECK((WaitForLayers({"background", "water", "road", "road_label", "poi",
                       "o1-0"})));
  auto reported = WaitForOverlayFailures(1);
  REQUIRE(reported.size() == 1);
  CHECK(reported[0].status == MAP_TEXTURE_OVERLAY_ANCHOR_MISSING);
  CHECK(reported[0].id == "road-label");
  CHECK(reported[0].message.find("road-label") != std::string::npos);
  // Later changes don't report it again.
  SetOverlaySource(handle, 1, LineGeoJson(2));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 2), 1, "road-label");
  CHECK((WaitForLayers({"background", "water", "road", "road_label", "poi",
                       "o1-0", "o1-1"})));
  Sleep(200);
  CHECK(OverlayFailures().size() == 1);
  // The next style load does.
  map_texture_load_style_json(handle, kOverlayStyle2);
  CHECK(WaitForOverlayFailures(2).size() == 2);
  // A style with the layer places the overlay below it.
  std::string with_label = kOverlayStyle2;
  with_label.replace(with_label.find(R"("id": "label")"), 13, R"("id": "road-label")");
  map_texture_load_style_json(handle, with_label.c_str());
  CHECK((WaitForLayers({"land", "street", "o1-0", "o1-1", "road-label"})));
  Sleep(200);
  CHECK(OverlayFailures().size() == 2);
  CHECK(LoadFailures().empty());
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// An overlay with two sources, one with line metrics, as the polyline layer
// sends for a list with a gradient polyline.
void OverlayWithTwoSourcesIsDrawnOnceBothExist() {
  int64_t handle = CreateOverlayMap();
  const std::string source0 = SourceId(1, 0);
  const std::string source1 = SourceId(1, 1);
  const std::string both_layers = "[" + LineLayerJson(1, 0, source0) + ", " +
                                  LineLayerJson(1, 1, source1) + "]";
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(1)) == MAP_TEXTURE_OK);
  CHECK(SetOverlayLayers(handle, 1, both_layers) == MAP_TEXTURE_OK);
  // The layers name a source that nothing has: the overlay gets no layer, and
  // the source is reported once (design D336).
  auto reported = WaitForOverlayFailures(1);
  REQUIRE(reported.size() == 1);
  CHECK(reported[0].status == MAP_TEXTURE_OVERLAY_SOURCE_MISSING);
  CHECK(reported[0].id == source1);
  CHECK(reported[0].message.find(source1) != std::string::npos);
  CHECK(LayerIds() == kStyleIds);
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{"mln_map_add_style_source_json",
                                  "mln_map_set_geo_json_source_data"}));
  ffi_wrappers::Reset();
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(2), nullptr, 1, true) ==
        MAP_TEXTURE_OK);
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "o1-1",
                       "road_label", "poi"})));
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{
             "mln_map_add_style_source_json", "mln_map_set_geo_json_source_data",
             "mln_map_add_style_layer_json", "mln_map_add_style_layer_json"}));
  CHECK(OverlaySourceOfLayer("o1-0") == source0);
  CHECK(OverlaySourceOfLayer("o1-1") == source1);
  {
    SurfaceDart dart(handle);
    REQUIRE(Settled(handle, 1));
    Event hit = Query(handle, QuerySquare(2));
    CHECK(hit.message.find("\"source\":\"" + source0 + "\"") != std::string::npos);
    CHECK(hit.message.find("\"source\":\"" + source1 + "\"") != std::string::npos);
  }
  // Only the first source's data changes: one data command.
  ffi_wrappers::Reset();
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(3)) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return ffi_wrappers::Calls().size() >= 1; }));
  Sleep(200);
  auto calls = ffi_wrappers::Calls();
  REQUIRE(calls.size() == 1);
  CHECK(calls[0].name == "mln_map_set_geo_json_source_data" &&
        calls[0].id == source0);

  // Layers that name only source 0, then the removal of source 1, as Dart
  // sends them: the source is removed after the layer that named it, and the
  // other layer stays.
  ffi_wrappers::Reset();
  CHECK(SetOverlayLayers(handle, 1, LineLayersJson(1, 1)) == MAP_TEXTURE_OK);
  CHECK(map_texture_overlay_remove_source(handle, 1, source1.c_str()) ==
        MAP_TEXTURE_OK);
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "road_label",
                       "poi"})));
  CHECK(WaitFor([] {
    return !ffi_wrappers::CallNames("mln_map_remove_style_source").empty();
  }));
  Sleep(200);
  calls = ffi_wrappers::Calls();
  REQUIRE(calls.size() == 2);
  CHECK(calls[0].name == "mln_map_remove_style_layer" && calls[0].id == "o1-1");
  CHECK(calls[1].name == "mln_map_remove_style_source" && calls[1].id == source1);
  CHECK(RenderErrors().empty());
  // Removing it again changes nothing.
  CHECK(map_texture_overlay_remove_source(handle, 1, source1.c_str()) ==
        MAP_TEXTURE_OK);
  Sleep(200);
  CHECK(ffi_wrappers::Calls().size() == 2);

  // Changed JSON of a source adds the source again, with the layers that
  // name it removed before and added after (design D335).
  ffi_wrappers::Reset();
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(4), nullptr, 0, true) ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] {
    return !ffi_wrappers::CallNames("mln_map_add_style_layer_json").empty();
  }));
  Sleep(200);
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{
             "mln_map_remove_style_layer", "mln_map_remove_style_source",
             "mln_map_add_style_source_json", "mln_map_set_geo_json_source_data",
             "mln_map_add_style_layer_json"}));
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "road_label",
                       "poi"})));
  {
    SurfaceDart dart(handle);
    REQUIRE(Settled(handle, 1));
    CHECK(Query(handle, QuerySquare(2)).message.find(R"("v":4)") !=
          std::string::npos);
  }
  CHECK(RenderErrors().empty());
  // Removing the overlay removes its layers, then its remaining source.
  ffi_wrappers::Reset();
  CHECK(map_texture_overlay_remove(handle, 1) == MAP_TEXTURE_OK);
  CHECK(WaitForLayers(kStyleIds));
  CHECK(WaitFor([] { return ffi_wrappers::Calls().size() >= 2; }));
  Sleep(200);
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{"mln_map_remove_style_layer",
                                  "mln_map_remove_style_source"}));
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().size() == 1);
  map_texture_dispose(handle);
}

// A layer that MapLibre rejects is reported once, and its overlay leaves the
// style until it changes (design D341).
void RejectedLayerJsonIsReportedAsRejected() {
  int64_t handle = CreateOverlayMap();
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1, R"("wide")"));
  auto reported = WaitForOverlayFailures(1);
  // New data doesn't add the rejected layer again.
  SetOverlaySource(handle, 1, LineGeoJson(2));
  Sleep(500);
  reported = OverlayFailures();
  REQUIRE(reported.size() == 1);
  CHECK(reported[0].status == MAP_TEXTURE_OVERLAY_REJECTED);
  CHECK(reported[0].id == "o1-0");
  CHECK(reported[0].message.find("mln_map_add_style_layer_json") !=
        std::string::npos);
  CHECK(LayerIds() == kStyleIds);
  CHECK(!ffi_wrappers::CallNames("mln_map_remove_style_source").empty());
  // Valid layers afterwards are installed.
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1));
  CHECK((WaitForLayers({"background", "water", "road", "o1-0", "road_label",
                       "poi"})));
  {
    SurfaceDart dart(handle);
    CHECK(WaitFor([handle] {
      return Query(handle, QuerySquare(2)).message.find(R"("v":2)") !=
             std::string::npos;
    }));
  }
  // A source that MapLibre rejects is reported with the source's ID.
  CHECK(SetJsonSource(handle, 2, "bad", R"({"type": "no-such-type"})") ==
        MAP_TEXTURE_OK);
  reported = WaitForOverlayFailures(2);
  REQUIRE(reported.size() == 2);
  CHECK(reported[1].status == MAP_TEXTURE_OVERLAY_REJECTED);
  CHECK(reported[1].id == "bad");
  CHECK(reported[1].message.find("mln_map_add_style_source_json") !=
        std::string::npos);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// An overlay with an ID that the style has is left out, and reported once
// per style load (design D334).
void CollidingLayerIdLeavesTheOverlayOut() {
  int64_t handle = CreateOverlayMap();
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1,
                   R"([{"id": "road", "type": "line", "source": "o1-s0"}])");
  // Another overlay is installed.
  SetOverlaySource(handle, 2, LineGeoJson(1));
  SetOverlayLayers(handle, 2, LineLayersJson(2, 1));
  auto reported = WaitForOverlayFailures(1);
  REQUIRE(reported.size() == 1);
  CHECK(reported[0].status == MAP_TEXTURE_OVERLAY_ID_CONFLICT);
  CHECK(reported[0].id == "road");
  CHECK(reported[0].message.find("\"road\"") != std::string::npos);
  CHECK((WaitForLayers({"background", "water", "road", "o2-0", "road_label",
                       "poi"})));
  // The style's layer is untouched, and nothing of the overlay was added.
  CHECK(OverlaySourceOfLayer("road") == "s");
  for (const auto& call : ffi_wrappers::Calls()) {
    CHECK(call.id != "o1-s0" && call.id != "road");
  }
  // A source ID of the style collides too.
  SetJsonSource(handle, 3, "s", GeoJsonSourceJson());
  reported = WaitForOverlayFailures(2);
  REQUIRE(reported.size() == 2);
  CHECK(reported[1].status == MAP_TEXTURE_OVERLAY_ID_CONFLICT);
  CHECK(reported[1].id == "s");
  map_texture_overlay_remove(handle, 3);
  // A style without the layer gets the overlay.
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  map_texture_load_style_json(handle, kOverlayStyle2);
  CHECK((WaitForLayers({"land", "street", "road", "o2-0", "label"})));
  CHECK(OverlaySourceOfLayer("road") == "o1-s0");
  Sleep(200);
  CHECK(OverlayFailures().empty());
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// A raster tile for every tile of zoom 0, red, written once to a temporary
// directory. Returns the tile URL template.
std::string RedTileTemplate() {
  static std::string url = [] {
    std::string dir = std::string(NSTemporaryDirectory().UTF8String) +
                      "mapigrade-raster-test";
    std::string tile_dir = dir + "/0/0";
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[NSString stringWithUTF8String:tile_dir.c_str()]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:nil];
    const int size = 256;
    std::vector<uint8_t> pixels(size * size * 4);
    for (int i = 0; i < size * size; ++i) {
      pixels[i * 4] = 255;
      pixels[i * 4 + 3] = 255;
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(
        pixels.data(), size, size, 8, size * 4, space,
        kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    std::string path = tile_dir + "/0.png";
    NSURL* file = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path.c_str()]];
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)file, CFSTR("public.png"), 1, nullptr);
    CGImageDestinationAddImage(destination, image, nullptr);
    CGImageDestinationFinalize(destination);
    CFRelease(destination);
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return "file://" + dir + "/{z}/{x}/{y}.png";
  }();
  return url;
}

std::string RasterSourceJson(const std::string& tiles) {
  return R"({"type": "raster", "tileSize": 256, "maxzoom": 0, "tiles": [")" +
         tiles + R"("]})";
}

std::string RasterLayerJson(const std::string& id, const std::string& source,
                            const char* opacity = "1") {
  return R"({"id": ")" + id + R"(", "type": "raster", "source": ")" + source +
         R"(", "paint": {"raster-fade-duration": 0, "raster-opacity": )" + opacity +
         R"(, "raster-opacity-transition": {"duration": 0, "delay": 0}}})";
}

// The pixel of the surface target `dx` physical pixels east of its center,
// as blue, green, red and alpha.
using Pixel = std::array<uint8_t, 4>;
Pixel PixelAt(int dx = 0) { return last_target->PixelAt(dx); }

bool IsColor(const Pixel& pixel, int red, int green, int blue) {
  return std::abs(pixel[2] - red) < 40 && std::abs(pixel[1] - green) < 40 &&
         std::abs(pixel[0] - blue) < 40;
}

// The map draws a raster source added as JSON and a GeoJSON source (design
// D335).
void RasterAndGeoJsonSourcesAreDrawn() {
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  REQUIRE(Settled(handle, 1));
  CHECK(IsColor(PixelAt(), 255, 255, 255));
  CHECK(SetJsonSource(handle, 1, "radar", RasterSourceJson(RedTileTemplate())) ==
        MAP_TEXTURE_OK);
  CHECK(SetOverlaySource(handle, 1, LineGeoJson(1)) == MAP_TEXTURE_OK);
  CHECK(SetOverlayLayers(handle, 1,
                         "[" + RasterLayerJson("radar-layer", "radar") + ", " +
                             LineLayerJson(1, 0, SourceId(1)) + "]") ==
        MAP_TEXTURE_OK);
  CHECK((WaitForLayers({"background", "water", "road", "radar-layer", "o1-0",
                       "road_label", "poi"})));
  CHECK(OverlaySourceOfLayer("radar-layer") == "radar");
  // The raster beside the line, and the blue line over it at the meridian.
  CHECK(WaitFor([] { return IsColor(PixelAt(40), 255, 0, 0); }));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 255); }));
  auto names = ffi_wrappers::CallNames("mln_map_add_style_source_json");
  CHECK(names.size() == 2);
  CHECK(ffi_wrappers::CallNames("mln_map_set_geo_json_source_data").size() == 1);
  // Without the overlay, the style's background again.
  map_texture_overlay_remove(handle, 1);
  CHECK(WaitFor([] { return IsColor(PixelAt(40), 255, 255, 255); }));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 255, 255, 255); }));
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  CHECK(LoadFailures().empty());
  map_texture_dispose(handle);
}

// A tile of an overlay's source that fails to load is a load failure (design
// D341). Nothing listens on the port, so the connection is refused.
void OverlayTileFailureIsReportedAsLoadFailure() {
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  SetJsonSource(handle, 1, "radar",
                RasterSourceJson("http://127.0.0.1:1/{z}/{x}/{y}.png"));
  SetOverlayLayers(handle, 1, "[" + RasterLayerJson("radar-layer", "radar") + "]");
  CHECK(WaitFor([] { return !LoadFailures().empty(); }));
  auto load_failures = LoadFailures();
  REQUIRE(!load_failures.empty());
  CHECK(load_failures[0] ==
        "Failed to load the tile 0/0/0 of the source \"radar\"");
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

// Changed properties of an overlay's layer are set on the layer, which stays
// in the style (design D338).
void LayerPropertyChangeKeepsTheLayer() {
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  SetJsonSource(handle, 1, "radar", RasterSourceJson(RedTileTemplate()));
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1,
                   "[" + RasterLayerJson("radar-layer", "radar") + ", " +
                       LineLayerJson(1, 0, SourceId(1)) + "]");
  CHECK(WaitFor([] { return IsColor(PixelAt(40), 255, 0, 0); }));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 255); }));
  ffi_wrappers::Reset();

  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "radar-layer",
            RasterLayerJson("radar-layer", "radar", "0.5").c_str(),
            R"({"raster-opacity": 0.5})") == MAP_TEXTURE_OK);
  // Half of the red over the white background.
  CHECK(WaitFor([] { return IsColor(PixelAt(40), 255, 128, 128); }));
  // A filter that excludes the line's feature.
  std::string filtered = LineLayerJson(1, 0, SourceId(1));
  filtered.insert(filtered.size() - 1, R"(, "filter": ["==", ["get", "v"], 7])");
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "o1-0", filtered.c_str(),
            R"({"filter": ["==", ["get", "v"], 7]})") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 255, 128, 128); }));
  // A removed member is set to null, which restores its default.
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "o1-0", LineLayerJson(1, 0, SourceId(1)).c_str(),
            R"({"filter": null})") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 255); }));
  // A zoom range that excludes the camera's zoom, then none.
  std::string ranged = LineLayerJson(1, 0, SourceId(1));
  ranged.insert(ranged.size() - 1, R"(, "minzoom": 10, "maxzoom": 12)");
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "o1-0", ranged.c_str(),
            R"({"minzoom": 10, "maxzoom": 12})") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 255, 128, 128); }));
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "o1-0", LineLayerJson(1, 0, SourceId(1)).c_str(),
            R"({"minzoom": null, "maxzoom": null})") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 255); }));
  // A paint property set to null is the default: a black line.
  std::string plain = LineLayerJson(1, 0, SourceId(1));
  plain.replace(plain.find(R"(, "line-color": "#0000ff")"), 25, "");
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "o1-0", plain.c_str(), R"({"line-color": null})") ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 0); }));
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "o1-0", LineLayerJson(1, 0, SourceId(1)).c_str(),
            R"({"line-color": "#0000ff"})") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 255); }));
  auto calls = ffi_wrappers::Calls();
  REQUIRE(calls.size() == 9);
  for (const auto& call : calls) {
    CHECK(call.name == "mln_map_set_style_layer_property");
  }
  CHECK(calls[0].id == "radar-layer" && calls[0].before == "raster-opacity");
  CHECK(calls[1].id == "o1-0" && calls[1].before == "filter");
  CHECK((LayerIds() == std::vector<std::string>{"background", "water", "road",
                                                "radar-layer", "o1-0",
                                                "road_label", "poi"}));

  // A style load adds the layer with its last properties.
  map_texture_load_style_json(handle, kOverlayStyle2);
  CHECK((WaitForLayers({"land", "street", "radar-layer", "o1-0", "label"})));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 0, 255); }));
  // Half of the red over the background #eeeeee.
  CHECK(WaitFor([] { return IsColor(PixelAt(40), 246, 119, 119); }));

  // A property value that MapLibre rejects is reported.
  CHECK(map_texture_overlay_set_layer_properties(
            handle, 1, "radar-layer",
            RasterLayerJson("radar-layer", "radar", R"("opaque")").c_str(),
            R"({"raster-opacity": "opaque"})") == MAP_TEXTURE_OK);
  auto reported = WaitForOverlayFailures(1);
  REQUIRE(reported.size() == 1);
  CHECK(reported[0].status == MAP_TEXTURE_OVERLAY_REJECTED);
  CHECK(reported[0].id == "radar-layer");
  CHECK(reported[0].message.find("mln_map_set_style_layer_property") !=
        std::string::npos);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

constexpr char kPointGeoJson[] =
    R"({"type": "Feature", "id": 1, "properties": {},)"
    R"( "geometry": {"type": "Point", "coordinates": [0, 0]}})";

// `size` * `size` premultiplied RGBA pixels of one opaque color.
std::vector<uint8_t> SolidImage(int size, uint8_t red, uint8_t green,
                                uint8_t blue) {
  std::vector<uint8_t> pixels(static_cast<size_t>(size) * size * 4);
  for (size_t i = 0; i < pixels.size(); i += 4) {
    pixels[i] = red;
    pixels[i + 1] = green;
    pixels[i + 2] = blue;
    pixels[i + 3] = 255;
  }
  return pixels;
}

int32_t SetSolidImage(int64_t handle, int64_t id, const char* image_id,
                      uint8_t red, uint8_t green, uint8_t blue) {
  auto pixels = SolidImage(16, red, green, blue);
  return map_texture_overlay_set_image(
      handle, id, image_id, pixels.data(), static_cast<int64_t>(pixels.size()),
      16, 16, 1.0, 0);
}

// A symbol layer draws an overlay's image, also after a style switch (design
// D337).
void OverlayImageIsDrawnAfterStyleSwitch() {
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  CHECK(SetSolidImage(handle, 1, "pin", 0, 255, 0) == MAP_TEXTURE_OK);
  CHECK(SetOverlaySource(handle, 1, kPointGeoJson) == MAP_TEXTURE_OK);
  CHECK(SetOverlayLayers(
            handle, 1,
            R"([{"id": "pins", "type": "symbol", "source": "o1-s0",)"
            R"( "layout": {"icon-image": "pin", "icon-allow-overlap": true}}])",
            2) == MAP_TEXTURE_OK);
  CHECK((WaitForLayers({"background", "water", "road", "road_label", "poi",
                       "pins"})));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 0, 255, 0); }));
  // The image before the source and the layer that names it.
  auto names = ffi_wrappers::CallNames();
  REQUIRE(!names.empty());
  CHECK(names[0] == "mln_map_set_style_image");
  CHECK(ffi_wrappers::Calls()[0].id == "pin");

  // New pixels replace the image without a change to the layer.
  ffi_wrappers::Reset();
  CHECK(SetSolidImage(handle, 1, "pin", 255, 0, 255) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return IsColor(PixelAt(), 255, 0, 255); }));
  CHECK((ffi_wrappers::CallNames() ==
         std::vector<std::string>{"mln_map_set_style_image"}));

  ffi_wrappers::Reset();
  map_texture_load_style_json(handle, kOverlayStyle2);
  CHECK((WaitForLayers({"land", "street", "label", "pins"})));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 255, 0, 255); }));
  names = ffi_wrappers::CallNames("mln_map_set_style_image");
  CHECK(names.size() == 1);

  // A removed image leaves the style.
  ffi_wrappers::Reset();
  CHECK(map_texture_overlay_remove_image(handle, 1, "pin") == MAP_TEXTURE_OK);
  CHECK(WaitFor([] {
    return !ffi_wrappers::CallNames("mln_map_remove_style_image").empty();
  }));
  CHECK(WaitFor([] { return IsColor(PixelAt(), 238, 238, 238); }));
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

// The feature state of an overlay's source is set again after the core adds
// the source (design D342).
void OverlayFeatureStateSurvivesStyleSwitch() {
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  // State set before the source exists.
  CHECK(map_texture_set_feature_state(handle, "o1-s0", nullptr, "1",
                                      R"({"selected":true})") == MAP_TEXTURE_OK);
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1));
  CHECK(WaitFor([handle] {
    return HasState(Query(handle, QuerySquare(2)), R"({"selected":true})");
  }));
  CHECK(map_texture_set_feature_state(handle, "o1-s0", nullptr, "1",
                                      R"({"hover":true})") == MAP_TEXTURE_OK);
  CHECK(WaitFor([handle] {
    return HasState(Query(handle, QuerySquare(2)),
                    R"({"hover":true,"selected":true})");
  }));
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  map_texture_load_style_json(handle, kOverlayStyle2);
  CHECK(WaitForStyleLoaded());
  CHECK((WaitForLayers({"land", "street", "o1-0", "label"})));
  CHECK(WaitFor([handle] {
    return HasState(Query(handle, QuerySquare(2)),
                    R"({"hover":true,"selected":true})");
  }));
  // New data keeps the state, and so does a replaced source.
  SetOverlaySource(handle, 1, LineGeoJson(2));
  CHECK(WaitFor([handle] {
    Event hit = Query(handle, QuerySquare(2));
    return hit.message.find(R"("v":2)") != std::string::npos &&
           HasState(hit, R"({"hover":true,"selected":true})");
  }));
  SetOverlaySource(handle, 1, LineGeoJson(3), nullptr, 0, true);
  CHECK(WaitFor([handle] {
    Event hit = Query(handle, QuerySquare(2));
    return hit.message.find(R"("v":3)") != std::string::npos &&
           HasState(hit, R"({"hover":true,"selected":true})");
  }));
  CHECK(RenderErrors().empty());
  CHECK(OverlayFailures().empty());
  map_texture_dispose(handle);
}

}  // namespace

namespace map_texture {

std::unique_ptr<RenderTarget> CreatePlatformRenderTarget(
    std::weak_ptr<MapTexture> owner, bool, int64_t engine,
    std::string* out_error) {
  if (engine != kEngine && engine != kOtherEngine) {
    *out_error = kEngineDetachedError;
    return nullptr;
  }
  last_engine = engine;
  last_owner = std::move(owner);
  if (use_buffer_target) {
    auto target = std::make_unique<FakeBufferTarget>();
    last_buffer_target = target.get();
    return target;
  }
  auto target = std::make_unique<FakeSurfaceTarget>();
  last_target = target.get();
  return target;
}

void PostToPlatformThread(std::function<void()> task) {
  std::lock_guard lock(platform_tasks_mutex);
  platform_tasks.push_back(std::move(task));
}

std::string PlatformCachePath() { return {}; }

std::string PlatformAssetPath() { return {}; }

void RunInPlatformScope(const std::function<void()>& work) {
  @autoreleasepool {
    work();
  }
}

}  // namespace map_texture

// Maps that own their camera (designs D235 to D237, D241, D243 and D247).

map_texture_limits WideLimits() {
  map_texture_limits limits{};
  limits.min_zoom = 0;
  limits.max_zoom = 22;
  limits.min_pitch = 0;
  limits.max_pitch = 85;
  return limits;
}

// Creates a map that owns its camera, starting at `camera` within `limits`,
// with a style that renders without network access.
int64_t CreateOwnedMap(const map_texture_camera& camera,
                       const map_texture_limits& limits = WideLimits(),
                       bool buffer_target = false) {
  FinishReleases();
  ffi_wrappers::Reset();
  {
    std::lock_guard lock(events_mutex);
    events.clear();
  }
  use_buffer_target = buffer_target;
  char* message = nullptr;
  int64_t handle = map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr,
                                      nullptr, 0, nullptr, &camera, &limits, -1, &message);
  use_buffer_target = false;
  CHECK(handle > 0);
  if (message != nullptr) std::fprintf(stderr, "%s\n", message);
  map_texture_string_free(message);
  map_texture_load_style_json(handle, NextStyle().c_str());
  return handle;
}

map_texture_camera CenterCamera(double latitude, double longitude,
                                double zoom) {
  map_texture_camera camera{};
  camera.fields = MAP_TEXTURE_CAMERA_CENTER | MAP_TEXTURE_CAMERA_ZOOM;
  camera.latitude = latitude;
  camera.longitude = longitude;
  camera.zoom = zoom;
  return camera;
}

std::vector<Event> TransitionEnds(int64_t request_id) {
  std::vector<Event> ends;
  for (const Event& event :
       EventsOfType(MAP_TEXTURE_EVENT_CAMERA_TRANSITION_ENDED)) {
    if (event.request_id == request_id) ends.push_back(event);
  }
  return ends;
}

size_t CallCount(const std::string& name) {
  auto names = ffi_wrappers::CallNames(name);
  return names.size();
}

void OwnedMapRendersItsInitialCamera() {
  map_texture_camera camera = CenterCamera(10, 20, 5);
  camera.fields |= MAP_TEXTURE_CAMERA_BEARING | MAP_TEXTURE_CAMERA_PITCH |
                   MAP_TEXTURE_CAMERA_ROLL | MAP_TEXTURE_CAMERA_FIELD_OF_VIEW |
                   MAP_TEXTURE_CAMERA_FOCUS;
  camera.bearing = 30;
  camera.pitch = 40;
  camera.roll = 10;
  camera.field_of_view = 50;
  camera.focus_x = 0.5;
  camera.focus_y = 0.75;
  int64_t handle = CreateOwnedMap(camera);
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  CHECK(WaitFor([] { return !ReadyEvents().empty(); }));
  REQUIRE(Settled(handle, 1));
  Event ready = NewestReady();
  CHECK(std::abs(ready.latitude - 10) < 1e-6);
  CHECK(std::abs(ready.longitude - 20) < 1e-6);
  CHECK(std::abs(ready.zoom - 5) < 1e-9);
  CHECK(std::abs(ready.view.pitch - 40) < 1e-6);
  CHECK(std::abs(ready.view.roll - 10) < 1e-6);
  CHECK(std::abs(ready.view.field_of_view - 50) < 1e-6);
  CHECK(std::abs(ready.view.focus_x - 0.5) < 1e-9);
  CHECK(std::abs(ready.view.focus_y - 0.75) < 1e-9);
  // The camera slot is never submitted: only the initial jump reached the FFI.
  size_t updates = CallCount("mln_map_update_camera");
  CHECK(updates == 1);
  CHECK(map_texture_set_camera(handle, 0, 0, 3, 0, 1) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  owner->SetCamera({0, 0, 3, 0}, 2);
  Sleep(300);
  CHECK(CallCount("mln_map_update_camera") == updates);
  CHECK(std::abs(owner->CameraForTesting()->zoom - 5) < 1e-9);
  owner.reset();
  map_texture_dispose(handle);
}

void OwnedMapRejectsInvalidStart() {
  FinishReleases();
  map_texture_camera camera = CenterCamera(0, 0, 3);
  map_texture_limits limits = WideLimits();
  limits.min_zoom = 10;
  limits.max_zoom = 5;
  char* message = nullptr;
  CHECK(map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 0, nullptr,
                           &camera, &limits, -1, &message) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(message != nullptr && std::string(message) == "invalid camera limits");
  map_texture_string_free(message);
  CHECK(map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 0, nullptr,
                           &camera, nullptr, -1, nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  camera.zoom = NAN;
  limits = WideLimits();
  CHECK(map_texture_create(kEngine, 2.0, 1, kEventPort, FakePost, nullptr, nullptr, 0, nullptr,
                           &camera, &limits, -1, nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
}

void CameraCommandsAreRefusedWhenDartOwnsTheCamera() {
  int64_t handle = CreateMap();
  map_texture_camera camera = CenterCamera(0, 0, 3);
  CHECK(map_texture_camera_command(handle, 1, 0, &camera, -1) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_cancel_transitions(handle) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_gesture_options options{};
  options.pan = 1;
  CHECK(map_texture_gesture_create(handle, &options) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_dispose(handle);
}

void JumpReportsCompleted() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_camera target{};
  target.fields = MAP_TEXTURE_CAMERA_ZOOM;
  target.zoom = 7;
  CHECK(map_texture_camera_command(handle, 11, 0, &target, -1) ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(11).empty(); }));
  CHECK(TransitionEnds(11).size() == 1);
  CHECK(TransitionEnds(11).front().status == MAP_TEXTURE_OUTCOME_COMPLETED);
  CHECK(WaitFor([] {
    auto ready = ReadyEvents();
    return !ready.empty() && ready.back().zoom == 7;
  }));
  // The command set only the zoom.
  CHECK(std::abs(NewestReady().latitude) < 1e-9);
  map_texture_dispose(handle);
}

// Designs D482 and D483 of the adopt-ffi-0-202612-3 change: MapLibre's defaults
// lock the bearing and lower the maximum pitch at low zoom.
void LayerMapKeepsItsBearingAtLowZoom() {
  int64_t handle = CreateBufferMap();
  map_texture_set_camera(handle, 10, 20, 3, 330, 1);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  double bearing = NewestReady().bearing;
  CHECK(std::abs(std::remainder(bearing - 330, 360)) < 1e-6);
  map_texture_dispose(handle);
}

void MapsHaveTheReducedTileDetail() {
  for (bool owned : {false, true}) {
    int64_t handle =
        owned ? CreateOwnedMap(CenterCamera(0, 0, 3)) : CreateBufferMap();
    auto owner = last_owner.lock();
    map_texture_resize(handle, 200, 200, 2.0);
    if (!owned) map_texture_set_camera(handle, 0, 0, 3, 0, 1);
    REQUIRE(Settled(handle, 1));
    CHECK(owner->LodZoomToleranceForTesting() == 1.0);
    owner.reset();
    map_texture_dispose(handle);
  }
}

void OwnedMapKeepsPitchAndBearingAtLowZoom() {
  map_texture_limits limits = WideLimits();
  limits.max_pitch = 60;
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 8), limits);
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  auto jump = [handle, &owner](int64_t request, double zoom) {
    map_texture_camera target = CenterCamera(0, 0, zoom);
    target.fields |= MAP_TEXTURE_CAMERA_PITCH | MAP_TEXTURE_CAMERA_BEARING;
    target.pitch = 50;
    target.bearing = 90;
    CHECK(map_texture_camera_command(handle, request, 0, &target, -1) ==
          MAP_TEXTURE_OK);
    CHECK(WaitFor([request] { return !TransitionEnds(request).empty(); }));
    auto camera = owner->CameraForTesting();
    REQUIRE(camera.has_value());
    CHECK(std::abs(camera->zoom - zoom) < 1e-9);
    CHECK(std::abs(camera->pitch - 50) < 1e-6);
    CHECK(std::abs(camera->bearing - 90) < 1e-6);
  };
  jump(51, 2);
  // Limits set later leave the bearing free and the maximum pitch fixed.
  CHECK(map_texture_set_limits(handle, &limits) == MAP_TEXTURE_OK);
  jump(52, 1);
  owner.reset();
  map_texture_dispose(handle);
}

void CancelledEaseReportsCancelled() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_camera target{};
  target.fields = MAP_TEXTURE_CAMERA_ZOOM;
  target.zoom = 10;
  CHECK(map_texture_camera_command(handle, 12, 1, &target, 5000) ==
        MAP_TEXTURE_OK);
  Sleep(200);
  CHECK(TransitionEnds(12).empty());
  CHECK(map_texture_cancel_transitions(handle) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(12).empty(); }));
  CHECK(TransitionEnds(12).front().status == MAP_TEXTURE_OUTCOME_CANCELLED);
  // A later ease of the same field replaces an earlier one.
  CHECK(map_texture_camera_command(handle, 13, 1, &target, 5000) ==
        MAP_TEXTURE_OK);
  target.zoom = 4;
  CHECK(map_texture_camera_command(handle, 14, 1, &target, 100) ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(13).empty(); }));
  CHECK(TransitionEnds(13).front().status == MAP_TEXTURE_OUTCOME_REPLACED);
  CHECK(WaitFor([] { return !TransitionEnds(14).empty(); }));
  CHECK(TransitionEnds(14).front().status == MAP_TEXTURE_OUTCOME_COMPLETED);
  map_texture_dispose(handle);
}

void LimitsKeepJumpWithinBounds() {
  int64_t handle = CreateOwnedMap(CenterCamera(0.5, 0.5, 8));
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_limits limits = WideLimits();
  limits.has_bounds = 1;
  limits.south = 0;
  limits.west = 0;
  limits.north = 1;
  limits.east = 1;
  limits.max_pitch = 30;
  CHECK(map_texture_set_limits(handle, &limits) == MAP_TEXTURE_OK);
  map_texture_camera target = CenterCamera(30, 30, 8);
  target.fields |= MAP_TEXTURE_CAMERA_PITCH;
  target.pitch = 60;
  CHECK(map_texture_camera_command(handle, 21, 0, &target, -1) ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(21).empty(); }));
  REQUIRE(Settled(handle, 1));
  auto camera = owner->CameraForTesting();
  CHECK(camera.has_value());
  if (camera) {
    CHECK(camera->latitude <= 1 + 1e-9 && camera->latitude >= -1e-9);
    CHECK(camera->longitude <= 1 + 1e-9 && camera->longitude >= -1e-9);
    CHECK(camera->pitch <= 30 + 1e-9);
  }
  // Invalid limits are refused.
  limits.min_pitch = 40;
  CHECK(map_texture_set_limits(handle, &limits) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  owner.reset();
  map_texture_dispose(handle);
}

void FitBoundsWithoutRoomIsCancelled() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_fit fit{};
  fit.south = -1;
  fit.west = -1;
  fit.north = 1;
  fit.east = 1;
  fit.fields = 1;
  fit.padding_left = 150;
  fit.padding_right = 150;
  CHECK(map_texture_fit_bounds(handle, 31, 0, &fit, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(31).empty(); }));
  CHECK(TransitionEnds(31).front().status == MAP_TEXTURE_OUTCOME_CANCELLED);
  fit.padding_left = 10;
  fit.padding_right = 10;
  CHECK(map_texture_fit_bounds(handle, 32, 0, &fit, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(32).empty(); }));
  CHECK(TransitionEnds(32).front().status == MAP_TEXTURE_OUTCOME_COMPLETED);
  map_texture_dispose(handle);
}

map_texture_gesture_result Gesture(int64_t handle,
                                   map_texture_gesture_input input,
                                   double time_ms) {
  map_texture_gesture_result result{};
  CHECK(map_texture_gesture_handle(handle, &input, time_ms, &result) ==
        MAP_TEXTURE_OK);
  return result;
}

map_texture_gesture_input Pointer(int32_t type, double x, double y) {
  map_texture_gesture_input input{};
  input.type = type;
  input.pointer_id = 1;
  input.pointer_kind = MLN_POINTER_KIND_TOUCH;
  input.drag_action = MLN_GESTURE_DRAG_PAN;
  input.flags =
      MLN_GESTURE_POINTER_ALLOW_PINCH | MLN_GESTURE_POINTER_ALLOW_TAP_DRAG;
  input.x = x;
  input.y = y;
  return input;
}

// Waits until the newest ready frame is the last rendered one, so that
// ProjectForTesting() uses its view.
bool NewestReadyIsLastRendered(int64_t handle) {
  return WaitFor([handle] {
    auto ready = ReadyEvents();
    return !ready.empty() &&
           ready.back().frame_id == Stats(handle).rendered_frames;
  });
}

// A camera with focus (0.5, 0.75) draws its center 200 logical pixels below
// the middle of an 800-pixel map, and a command moves the focus.
void FocusMovesTheCenter() {
  map_texture_camera camera = CenterCamera(10, 20, 5);
  camera.fields |= MAP_TEXTURE_CAMERA_FOCUS;
  camera.focus_x = 0.5;
  camera.focus_y = 0.75;
  int64_t handle = CreateOwnedMap(camera);
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 300, 800, 2.0);
  REQUIRE(Settled(handle, 1));
  REQUIRE(NewestReadyIsLastRendered(handle));
  CHECK(std::abs(NewestReady().view.focus_y - 0.75) < 1e-9);
  auto center = owner->ProjectForTesting(10, 20);
  REQUIRE(center.has_value());
  CHECK(std::abs(center->x - 150) < 0.5);
  CHECK(std::abs(center->y - 600) < 0.5);
  map_texture_camera target{};
  target.fields = MAP_TEXTURE_CAMERA_FOCUS;
  target.focus_x = 0.25;
  target.focus_y = 0.5;
  CHECK(map_texture_camera_command(handle, 41, 0, &target, -1) ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(41).empty(); }));
  REQUIRE(Settled(handle, 1));
  REQUIRE(NewestReadyIsLastRendered(handle));
  CHECK(std::abs(NewestReady().view.focus_x - 0.25) < 1e-9);
  center = owner->ProjectForTesting(10, 20);
  REQUIRE(center.has_value());
  CHECK(std::abs(center->x - 75) < 0.5);
  CHECK(std::abs(center->y - 400) < 0.5);
  owner.reset();
  map_texture_dispose(handle);
}

// The fit of the map-widget scenario "Fit with uneven padding".
void FitWithUnevenPaddingCentersTheAreaInTheRest() {
  int64_t handle = CreateOwnedMap(CenterCamera(30, 30, 3));
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 400, 800, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_fit fit{};
  fit.south = -1;
  fit.west = -1;
  fit.north = 1;
  fit.east = 1;
  fit.fields = MAP_TEXTURE_FIT_PADDING;
  fit.padding_top = 400;
  fit.padding_left = 20;
  fit.padding_bottom = 20;
  fit.padding_right = 20;
  CHECK(map_texture_fit_bounds(handle, 42, 0, &fit, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(42).empty(); }));
  CHECK(TransitionEnds(42).front().status == MAP_TEXTURE_OUTCOME_COMPLETED);
  REQUIRE(Settled(handle, 1));
  REQUIRE(NewestReadyIsLastRendered(handle));
  CHECK(std::abs(NewestReady().view.focus_x - 0.5) < 1e-3);
  CHECK(std::abs(NewestReady().view.focus_y - 0.7375) < 1e-3);
  auto middle = owner->ProjectForTesting(0, 0);
  REQUIRE(middle.has_value());
  CHECK(std::abs(middle->x - 200) < 1);
  CHECK(std::abs(middle->y - 590) < 1);
  const double corners[][2] = {{-1, -1}, {-1, 1}, {1, -1}, {1, 1}};
  for (const auto& c : corners) {
    auto corner = owner->ProjectForTesting(c[0], c[1]);
    REQUIRE(corner.has_value());
    CHECK(corner->y >= 400 - 1 && corner->y <= 780 + 1);
    CHECK(corner->x >= 20 - 1 && corner->x <= 380 + 1);
  }
  owner.reset();
  map_texture_dispose(handle);
}

// The momentum and detents that the map has after its creation are those
// that the FFI's header states.
void BaseMotionIsTheFfisDefault() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  auto base = owner->BaseMotionForTesting();
  REQUIRE(base.has_value());
  const mln_camera_momentum& momentum = base->momentum;
  for (const mln_axis_momentum* axis :
       {&momentum.pan, &momentum.zoom, &momentum.bearing, &momentum.pitch}) {
    CHECK(axis->model == MLN_MOMENTUM_MODEL_FRICTION);
    CHECK(axis->data.friction.half_life_ms == 140);
  }
  CHECK(momentum.pan.data.friction.stop_speed == 10);
  CHECK(momentum.pan.min_speed == 200 && momentum.pan.max_speed == 10000);
  CHECK(std::isinf(momentum.pan.max_distance));
  CHECK(momentum.zoom.data.friction.stop_speed == 0.01);
  CHECK(momentum.zoom.max_distance == 2.5);
  CHECK(momentum.bearing.data.friction.stop_speed == 1);
  CHECK(momentum.bearing.min_speed == 60);
  CHECK(momentum.pitch.data.friction.stop_speed == 1);
  CHECK(momentum.pitch.min_speed == 5);
  const mln_axis_detent& bearing = base->detents.bearing;
  CHECK(bearing.offset == 0 && bearing.width == 12 && bearing.strength == 0.5);
  CHECK(bearing.snap_tolerance == 7 && bearing.snap_duration_ms == 300);
  CHECK(base->detents.zoom.strength == 0 &&
        base->detents.zoom.snap_tolerance == 0);
  CHECK(base->detents.pitch.strength == 0 &&
        base->detents.pitch.snap_tolerance == 0);
  owner.reset();
  map_texture_dispose(handle);
}

// The recognizer's options set the map's momentum and detents.
void GestureOptionsSetTheMapsMotion() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_gesture_options options{};
  options.pan = options.zoom = options.rotate = options.pitch = 1;
  options.glides = 1;
  options.snap_to_north = 0;
  options.half_life_ms = 346;
  CHECK(map_texture_gesture_create(handle, &options) == MAP_TEXTURE_OK);
  CHECK(WaitFor([&owner] {
    auto motion = owner->MotionForTesting();
    return motion && motion->momentum.pan.data.friction.half_life_ms == 346;
  }));
  auto motion = owner->MotionForTesting();
  REQUIRE(motion.has_value());
  CHECK(motion->momentum.pan.data.friction.stop_speed == 10);
  CHECK(motion->momentum.pitch.data.friction.half_life_ms == 346);
  CHECK(motion->detents.bearing.snap_tolerance == 0 &&
        motion->detents.bearing.strength == 0);
  options.glides = 0;
  options.snap_to_north = 1;
  CHECK(map_texture_gesture_set_options(handle, &options) == MAP_TEXTURE_OK);
  CHECK(WaitFor([&owner] {
    auto motion = owner->MotionForTesting();
    return motion && motion->momentum.pan.model == MLN_MOMENTUM_MODEL_NONE;
  }));
  motion = owner->MotionForTesting();
  REQUIRE(motion.has_value());
  CHECK(motion->momentum.bearing.model == MLN_MOMENTUM_MODEL_NONE);
  CHECK(motion->detents.bearing.snap_tolerance == 7);
  options.half_life_ms = -1;
  CHECK(map_texture_gesture_set_options(handle, &options) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  owner.reset();
  map_texture_dispose(handle);
}

// A twist from a bearing of 20 degrees across north reports one notch.
void TwistAcrossNorthReportsOneNotch() {
  map_texture_camera camera = CenterCamera(10, 20, 6);
  camera.fields |= MAP_TEXTURE_CAMERA_BEARING;
  camera.bearing = 20;
  int64_t handle = CreateOwnedMap(camera);
  SurfaceDart dart(handle);
  map_texture_resize(handle, 400, 400, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_gesture_options options{};
  options.pan = options.zoom = options.rotate = options.pitch = 1;
  options.snap_to_north = 1;
  CHECK(map_texture_gesture_create(handle, &options) == MAP_TEXTURE_OK);
  auto rotate = [](int32_t type, double x) {
    map_texture_gesture_input input = Pointer(type, x, 200);
    input.pointer_kind = MLN_POINTER_KIND_MOUSE;
    input.drag_action = MLN_GESTURE_DRAG_ROTATE;
    return input;
  };
  Gesture(handle, rotate(MLN_GESTURE_INPUT_POINTER_DOWN, 300), 0);
  for (int i = 1; i <= 20; ++i) {
    Gesture(handle, rotate(MLN_GESTURE_INPUT_POINTER_MOVE, 300 - 10 * i),
            16.0 * i);
    Sleep(16);
  }
  Gesture(handle, rotate(MLN_GESTURE_INPUT_POINTER_UP, 100), 336);
  REQUIRE(WaitFor([] {
    return !EventsOfType(MAP_TEXTURE_EVENT_NOTCH).empty();
  }));
  REQUIRE(Settled(handle, 1));
  auto notches = EventsOfType(MAP_TEXTURE_EVENT_NOTCH);
  CHECK(notches.size() == 1);
  CHECK(notches.front().notch_axis == MLN_CAMERA_AXIS_BEARING);
  CHECK(notches.front().notch_kind == 0);
  CHECK(std::abs(notches.front().notch_value) < 1e-9);
  CHECK(std::abs(NewestReady().bearing - 20) > 15);
  map_texture_dispose(handle);
}

void DragMovesCameraByItsDistance() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 4));
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 400, 400, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_gesture_options options{};
  options.pan = options.zoom = options.rotate = options.pitch = 1;
  options.glides = 0;
  options.snap_to_north = 1;
  options.double_tap_zoom = 1;
  options.two_finger_tap_zoom = -1;
  options.half_life_ms = 346;
  CHECK(map_texture_gesture_create(handle, &options) == MAP_TEXTURE_OK);
  // One recognizer per map.
  CHECK(map_texture_gesture_create(handle, &options) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  size_t settled = EventsOfType(MAP_TEXTURE_EVENT_CAMERA_SETTLED).size();
  Gesture(handle, Pointer(MLN_GESTURE_INPUT_POINTER_DOWN, 200, 200), 0);
  for (int i = 1; i <= 10; ++i) {
    Gesture(handle, Pointer(MLN_GESTURE_INPUT_POINTER_MOVE, 200 + 10 * i, 200),
            16.0 * i);
    Sleep(16);
  }
  map_texture_gesture_result up =
      Gesture(handle, Pointer(MLN_GESTURE_INPUT_POINTER_UP, 300, 200), 176);
  CHECK(up.handled == 1);
  // No glide, and a pan is no tap.
  for (int i = 0; i < up.event_count; ++i) {
    CHECK(up.events[i].type != MLN_GESTURE_EVENT_TAP);
  }
  CHECK(WaitFor([settled] {
    return EventsOfType(MAP_TEXTURE_EVENT_CAMERA_SETTLED).size() > settled;
  }));
  REQUIRE(Settled(handle, 1));
  auto camera = owner->CameraForTesting();
  CHECK(camera.has_value());
  // The content moved 100 logical pixels to the east, so the center moved
  // 100 pixels to the west, within 1 pixel.
  double degrees_per_pixel = 360 / map_texture::WorldSize(4);
  if (camera) {
    CHECK(std::abs(camera->longitude - -100 * degrees_per_pixel) <
          degrees_per_pixel);
    CHECK(std::abs(camera->latitude) < degrees_per_pixel);
  }
  // Frames that a gesture moved report it.
  CHECK(NewestReady().view.camera_source ==
        MAP_TEXTURE_CAMERA_SOURCE_GESTURE);
  owner.reset();
  map_texture_dispose(handle);
}

void TapIsReportedByRecognizer() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 4));
  SurfaceDart dart(handle);
  map_texture_resize(handle, 400, 400, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_gesture_options options{};
  options.pan = options.zoom = options.rotate = options.pitch = 1;
  CHECK(map_texture_gesture_create(handle, &options) == MAP_TEXTURE_OK);
  Gesture(handle, Pointer(MLN_GESTURE_INPUT_POINTER_DOWN, 120, 80), 0);
  map_texture_gesture_result up =
      Gesture(handle, Pointer(MLN_GESTURE_INPUT_POINTER_UP, 120, 80), 50);
  CHECK(up.event_count == 1);
  if (up.event_count == 1) {
    CHECK(up.events[0].type == MLN_GESTURE_EVENT_TAP);
    CHECK(up.events[0].pointer_id == 1);
    CHECK(up.events[0].x == 120 && up.events[0].y == 80);
  }
  map_texture_dispose(handle);
}

void FrameReportsItsMatrix() {
  map_texture_camera camera = CenterCamera(10, 20, 4);
  camera.fields |= MAP_TEXTURE_CAMERA_PITCH | MAP_TEXTURE_CAMERA_BEARING;
  camera.pitch = 45;
  camera.bearing = 30;
  int64_t handle = CreateOwnedMap(camera, WideLimits(), true);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  auto transforms = ffi_wrappers::RenderedTransforms();
  REQUIRE(!transforms.empty());
  map_texture_frame frame{};
  CHECK(SelectNewest(handle, &frame) == MAP_TEXTURE_OK);
  if (!transforms.empty()) {
    const mln_frame_transform& expected = transforms.back();
    const mln_vec4* columns[] = {&expected.matrix.x, &expected.matrix.y,
                                 &expected.matrix.z, &expected.matrix.w};
    for (int c = 0; c < 4; ++c) {
      CHECK(frame.view.matrix[c * 4 + 0] == columns[c]->x);
      CHECK(frame.view.matrix[c * 4 + 1] == columns[c]->y);
      CHECK(frame.view.matrix[c * 4 + 2] == columns[c]->z);
      CHECK(frame.view.matrix[c * 4 + 3] == columns[c]->w);
    }
    CHECK(frame.view.clip_depth_range ==
          static_cast<int32_t>(expected.clip_depth_range));
    // The ready event reports the same view.
    CHECK(std::memcmp(NewestReady().view.matrix, frame.view.matrix,
                      sizeof(frame.view.matrix)) == 0);
  }
  CHECK(frame.view.clip_depth_range == MLN_CLIP_DEPTH_RANGE_ZERO_TO_ONE);
  CHECK(std::abs(frame.view.pitch - 45) < 1e-9);
  CHECK(std::abs(frame.bearing - 30) < 1e-9);
  CHECK(frame.view.map_update_generation > 0);
  CHECK(frame.view.camera_source == MAP_TEXTURE_CAMERA_SOURCE_COMMAND);
  CHECK(frame.view.globe == 0);
  // The matrix draws the center at the middle of the frame.
  map_texture::RenderedView view{{10, 20, 4, 30, 45}, 100, 100, {}};
  std::copy(std::begin(frame.view.matrix), std::end(frame.view.matrix),
            view.matrix.begin());
  auto center = map_texture::MatrixScreenPosition(
      view.matrix, 100, 100, (20.0 + 180) / 360, map_texture::Mercator(10, 20));
  CHECK(center.has_value());
  if (center) {
    CHECK(std::abs(center->x - 50) < 1e-6);
    CHECK(std::abs(center->y - 50) < 1e-6);
  }
  map_texture_dispose(handle);
}


// A DEM tile for tile 0/0/0 in terrarium encoding: a cone of 3,000 m around
// the coordinate 0, 0, written once to a temporary directory. Returns the
// tile URL template of a source whose only zoom level is 0.
std::string TerrainTileTemplate() {
  static std::string url = [] {
    std::string dir = std::string(NSTemporaryDirectory().UTF8String) +
                      "mapigrade-terrain-test";
    std::string tile_dir = dir + "/0/0";
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[NSString stringWithUTF8String:tile_dir.c_str()]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:nil];
    const int size = 256;
    std::vector<uint8_t> pixels(size * size * 4);
    for (int y = 0; y < size; ++y) {
      for (int x = 0; x < size; ++x) {
        double r = std::hypot(x + 0.5 - size / 2.0, y + 0.5 - size / 2.0);
        double elevation = 3000 * std::max(0.0, 1 - r / 100);
        double v = elevation + 32768;
        uint8_t* p = &pixels[(y * size + x) * 4];
        p[0] = static_cast<uint8_t>(std::floor(v / 256));
        p[1] = static_cast<uint8_t>(static_cast<int>(std::floor(v)) % 256);
        p[2] = static_cast<uint8_t>((v - std::floor(v)) * 256);
        p[3] = 255;
      }
    }
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(
        pixels.data(), size, size, 8, size * 4, space,
        kCGImageAlphaPremultipliedLast);
    CGImageRef image = CGBitmapContextCreateImage(context);
    std::string path = tile_dir + "/0.png";
    NSURL* file = [NSURL fileURLWithPath:[NSString stringWithUTF8String:path.c_str()]];
    CGImageDestinationRef destination = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)file, CFSTR("public.png"), 1, nullptr);
    CGImageDestinationAddImage(destination, image, nullptr);
    CGImageDestinationFinalize(destination);
    CFRelease(destination);
    CGImageRelease(image);
    CGContextRelease(context);
    CGColorSpaceRelease(space);
    return "file://" + dir + "/{z}/{x}/{y}.png";
  }();
  return url;
}

std::string TerrainStyle() {
  return std::string(R"({"version": 8, "transition": {"duration": 0, "delay": 0},)"
                     R"( "sources": {"dem": {"type": "raster-dem", "encoding": "terrarium",)"
                     R"( "tileSize": 256, "maxzoom": 0, "tiles": [")") +
         TerrainTileTemplate() +
         R"("]}}, "terrain": {"source": "dem", "exaggeration": 1},)"
         R"( "layers": [{"id": "background", "type": "background",)"
         R"( "paint": {"background-color": "#ffffff"}}]})";
}

// An owned map at pitch 50 that loads TerrainStyle().
int64_t CreateTerrainMap() {
  map_texture_camera camera = CenterCamera(0, 0, 3);
  camera.fields |= MAP_TEXTURE_CAMERA_PITCH;
  camera.pitch = 50;
  int64_t handle = CreateOwnedMap(camera);
  map_texture_load_style_json(handle, TerrainStyle().c_str());
  return handle;
}

double NewestFrameElevation(int64_t handle, double latitude,
                            double longitude) {
  auto ready = ReadyEvents();
  if (ready.empty()) return -1;
  double x = 0, y = 0, elevation = -1;
  if (map_texture_frame_project(handle, ready.back().frame_id, latitude,
                                longitude, &x, &y, &elevation) !=
      MAP_TEXTURE_OK) {
    return -1;
  }
  return elevation;
}

// A frame drawn as a globe reports it, and its lookups hide the coordinates on
// the far side.
void FrameReportsAGlobe() {
  int64_t handle = CreateOwnedMap(CenterCamera(45, 10, 1));
  SurfaceDart dart(handle);
  // The globe's radius at zoom 1 is about 163 logical pixels, so the view's
  // corners are outside it.
  map_texture_resize(handle, 400, 400, 1.0);
  map_texture_load_style_json(
      handle,
      R"({"version": 8, "transition": {"duration": 0, "delay": 0},)"
      R"( "projection": {"type": "vertical-perspective"}, "sources": {},)"
      R"( "layers": [{"id": "background", "type": "background",)"
      R"( "paint": {"background-color": "#ffffff"}}]})");
  CHECK(WaitFor([] {
    auto ready = ReadyEvents();
    return !ready.empty() && ready.back().view.globe == 1;
  }));
  int64_t frame = NewestReady().frame_id;
  double x = 0, y = 0, elevation = 0;
  CHECK(map_texture_frame_project(handle, frame, 40.4168, -3.7038, &x, &y,
                                  &elevation) == MAP_TEXTURE_OK);
  CHECK(!std::isnan(x) && !std::isnan(y));
  CHECK(map_texture_frame_project(handle, frame, -34.9285, 138.6007, &x, &y,
                                  &elevation) == MAP_TEXTURE_OK);
  CHECK(std::isnan(x) && std::isnan(y));
  double latitude = 0, longitude = 0;
  CHECK(map_texture_frame_unproject(handle, frame, 1, 1, &latitude,
                                    &longitude) != MAP_TEXTURE_OK);
  map_texture_dispose(handle);
}

// The lookups of a frame's view agree with the FFI's projection of the view
// of the last rendered frame, over terrain.
void FrameLookupsFollowTerrain() {
  int64_t handle = CreateTerrainMap();
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  CHECK(WaitFor([handle] { return NewestFrameElevation(handle, 0, 0) > 2000; }));
  REQUIRE(Settled(handle, 1));
  // ProjectForTesting() uses the last rendered frame's view, so compare once
  // that frame is the newest ready one (frame k is the k-th rendered).
  CHECK(WaitFor([handle] {
    auto ready = ReadyEvents();
    return !ready.empty() &&
           ready.back().frame_id == Stats(handle).rendered_frames;
  }));
  int64_t frame = NewestReady().frame_id;
  const double coordinates[][2] = {{0, 0}, {5, 3}, {-4, -6}};
  for (const auto& c : coordinates) {
    double x = 0, y = 0, elevation = 0;
    CHECK(map_texture_frame_project(handle, frame, c[0], c[1], &x, &y,
                                    &elevation) == MAP_TEXTURE_OK);
    auto theirs = owner->ProjectForTesting(c[0], c[1]);
    CHECK(theirs.has_value());
    if (theirs) {
      CHECK(std::abs(theirs->x - x) < 1e-6);
      CHECK(std::abs(theirs->y - y) < 1e-6);
    }
    double latitude = 0, longitude = 0;
    CHECK(map_texture_frame_unproject(handle, frame, x, y, &latitude,
                                      &longitude) == MAP_TEXTURE_OK);
    CHECK(std::abs(latitude - c[0]) < 0.01);
    CHECK(std::abs(longitude - c[1]) < 0.01);
  }
  CHECK(NewestFrameElevation(handle, 0, 0) > 2000);
  CHECK(std::abs(NewestFrameElevation(handle, 60, 120)) < 1);
  map_texture_dispose(handle);
}

// The lookups of a frame at a negative pitch, where the camera looks from the
// other side. Only a gesture that tilts past a flat map reaches one (design
// D484 of the adopt-ffi-0-202612-3 change).
void FrameLookupsFollowANegativePitch() {
  map_texture_camera camera = CenterCamera(10, 20, 6);
  camera.fields |= MAP_TEXTURE_CAMERA_BEARING;
  camera.bearing = 30;
  int64_t handle = CreateOwnedMap(camera);
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_gesture_options options{};
  options.pan = options.zoom = options.rotate = options.pitch = 1;
  CHECK(map_texture_gesture_create(handle, &options) == MAP_TEXTURE_OK);
  auto rotate = [](int32_t type, double y) {
    map_texture_gesture_input input = Pointer(type, 100, y);
    input.pointer_kind = MLN_POINTER_KIND_MOUSE;
    input.drag_action = MLN_GESTURE_DRAG_ROTATE;
    return input;
  };
  Gesture(handle, rotate(MLN_GESTURE_INPUT_POINTER_DOWN, 20), 0);
  for (int i = 1; i <= 10; ++i) {
    Gesture(handle, rotate(MLN_GESTURE_INPUT_POINTER_MOVE, 20 + 16 * i),
            16.0 * i);
    Sleep(16);
  }
  REQUIRE(WaitFor([] { return NewestReady().view.pitch < -1; }));
  // The drag holds the camera, so the map is not at rest.
  REQUIRE(WaitFor([handle] {
    return NewestReady().frame_id == Stats(handle).rendered_frames;
  }));
  Event ready = NewestReady();
  const double coordinates[][2] = {{10, 20}, {10.5, 20.5}, {9.6, 19.7}};
  for (const auto& c : coordinates) {
    double x = 0, y = 0, elevation = 0;
    CHECK(map_texture_frame_project(handle, ready.frame_id, c[0], c[1], &x, &y,
                                    &elevation) == MAP_TEXTURE_OK);
    CHECK(elevation == 0);
    std::array<double, 16> matrix;
    std::copy(std::begin(ready.view.matrix), std::end(ready.view.matrix),
              matrix.begin());
    auto drawn = map_texture::MatrixScreenPosition(
        matrix, 200, 200, (20.0 + 180) / 360,
        map_texture::Mercator(c[0], c[1]));
    REQUIRE(drawn.has_value());
    CHECK(std::abs(drawn->x - x) < 1e-3 && std::abs(drawn->y - y) < 1e-3);
    double latitude = 0, longitude = 0;
    CHECK(map_texture_frame_unproject(handle, ready.frame_id, x, y, &latitude,
                                      &longitude) == MAP_TEXTURE_OK);
    CHECK(std::abs(latitude - c[0]) < 1e-6);
    CHECK(std::abs(longitude - c[1]) < 1e-6);
  }
  owner.reset();
  map_texture_dispose(handle);
}

// A frame's lookups end when its entry is reused by a later frame.
void FrameLookupsEndForOldFrames() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t first = NewestReady().frame_id;
  double x = 0, y = 0, elevation = 0;
  CHECK(map_texture_frame_project(handle, first, 0, 0, &x, &y, &elevation) ==
        MAP_TEXTURE_OK);
  for (int i = 1; i <= map_texture::FrameGround::kFrames; ++i) {
    map_texture_camera target{};
    target.fields = MAP_TEXTURE_CAMERA_ZOOM;
    target.zoom = 3 + 0.1 * i;
    CHECK(map_texture_camera_command(handle, 100 + i, 0, &target, -1) ==
          MAP_TEXTURE_OK);
    CHECK(WaitFor([first, i] {
      auto ready = ReadyEvents();
      return !ready.empty() && ready.back().frame_id >= first + i;
    }));
  }
  CHECK(map_texture_frame_project(handle, first, 0, 0, &x, &y, &elevation) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_dispose(handle);
}

std::vector<double> Positions(int64_t handle, int64_t frame, int64_t list,
                              int64_t* version) {
  std::vector<double> out(3 * 16);
  int32_t count = 0;
  if (map_texture_marker_positions(handle, frame, list, out.data(), 16, &count,
                                   version) != MAP_TEXTURE_OK) {
    return {};
  }
  out.resize(3 * count);
  return out;
}

// Waits until a frame with `bearing` is ready, and returns the ID of the first
// one. Such a frame rendered after the camera command that set the bearing, so
// after anything the test did before that command; the newest frame-ready
// event after a call isn't, because a frame that rendered earlier can report
// ready later.
int64_t WaitForReadyWithBearing(double bearing) {
  int64_t frame = 0;
  WaitFor([bearing, &frame] {
    for (const auto& ready : ReadyEvents()) {
      if (std::abs(ready.bearing - bearing) < 1e-6) {
        frame = ready.frame_id;
        return true;
      }
    }
    return false;
  });
  REQUIRE(frame > 0);
  return frame;
}

// The positions of a registered list are those of the frame's projection, from
// the first frame rendered after the list was set.
void MarkerPositionsFollowTheList() {
  int64_t handle = CreateTerrainMap();
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  CHECK(WaitFor([handle] { return NewestFrameElevation(handle, 0, 0) > 2000; }));
  REQUIRE(Settled(handle, 1));
  int64_t version = -1;
  CHECK(Positions(handle, NewestReady().frame_id, 7, &version).empty());
  const double three[] = {0, 0, 5, 3, -4, -6};
  int64_t v1 = map_texture_set_markers(handle, 7, three, 3);
  CHECK(v1 > 0);
  map_texture_camera target{};
  target.fields = MAP_TEXTURE_CAMERA_BEARING;
  target.bearing = 10;
  CHECK(map_texture_camera_command(handle, 21, 0, &target, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(21).empty(); }));
  int64_t frame = WaitForReadyWithBearing(10);
  auto points = Positions(handle, frame, 7, &version);
  REQUIRE(points.size() == 9);
  CHECK(version == v1);
  for (size_t i = 0; i < points.size() / 3; ++i) {
    double x = 0, y = 0, elevation = 0;
    CHECK(map_texture_frame_project(handle, frame, three[2 * i],
                                    three[2 * i + 1], &x, &y, &elevation) ==
          MAP_TEXTURE_OK);
    CHECK(std::abs(points[3 * i] - x) < 1e-9);
    CHECK(std::abs(points[3 * i + 1] - y) < 1e-9);
    CHECK(std::abs(points[3 * i + 2] - elevation) < 1e-9);
  }
  CHECK(points[2] > 2000);
  const double one[] = {1, 1};
  int64_t v2 = map_texture_set_markers(handle, 7, one, 1);
  CHECK(v2 > v1);
  CHECK(Positions(handle, frame, 7, &version).size() == 9);
  target.bearing = 20;
  CHECK(map_texture_camera_command(handle, 22, 0, &target, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(22).empty(); }));
  CHECK(Positions(handle, WaitForReadyWithBearing(20), 7, &version).size() == 3);
  CHECK(version == v2);
  CHECK(map_texture_set_markers(handle, 7, nullptr, 0) > v2);
  target.bearing = 30;
  CHECK(map_texture_camera_command(handle, 23, 0, &target, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(23).empty(); }));
  CHECK(Positions(handle, WaitForReadyWithBearing(30), 7, &version).empty());
  map_texture_dispose(handle);
}

// Without marker lists and lookups, frames convert nothing.
void FramesWithoutMarkersConvertNothing() {
  int64_t handle = CreateOwnedMap(CenterCamera(0, 0, 3));
  auto owner = last_owner.lock();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_camera target{};
  target.fields = MAP_TEXTURE_CAMERA_ZOOM;
  target.zoom = 4;
  CHECK(map_texture_camera_command(handle, 31, 0, &target, -1) == MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return !TransitionEnds(31).empty(); }));
  REQUIRE(Settled(handle, 1));
  CHECK(Stats(handle).rendered_frames >= 2);
  CHECK(owner->ground().ConversionsForTesting() == 0);
  map_texture_dispose(handle);
}

// Lookups on another thread while the map renders an ease succeed.
void FrameLookupsRunWhileTheMapRenders() {
  int64_t handle = CreateOwnedMap(CenterCamera(10, 20, 4));
  SurfaceDart dart(handle);
  map_texture_resize(handle, 200, 200, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_camera target = CenterCamera(12, 24, 6);
  CHECK(map_texture_camera_command(handle, 43, 1, &target, 800) ==
        MAP_TEXTURE_OK);
  std::atomic<int> lookups{0};
  std::atomic<int> failures{0};
  std::thread lookup([&] {
    while (TransitionEnds(43).empty()) {
      int64_t frame = NewestReady().frame_id;
      double x = 0, y = 0, elevation = 0;
      if (map_texture_frame_project(handle, frame, 11, 22, &x, &y,
                                    &elevation) != MAP_TEXTURE_OK) {
        // A frame can leave the kept frames between the two calls.
        continue;
      }
      double latitude = 0, longitude = 0;
      if (map_texture_frame_unproject(handle, frame, x, y, &latitude,
                                      &longitude) == MAP_TEXTURE_OK &&
          (std::abs(latitude - 11) > 1e-6 || std::abs(longitude - 22) > 1e-6)) {
        ++failures;
      }
      ++lookups;
    }
  });
  CHECK(WaitFor([] { return !TransitionEnds(43).empty(); }));
  lookup.join();
  CHECK(lookups.load() > 10);
  CHECK(failures.load() == 0);
  CHECK(TransitionEnds(43).front().status == MAP_TEXTURE_OUTCOME_COMPLETED);
  map_texture_dispose(handle);
}

// Sets or reads a style property and waits for the result event.
Event StyleCall(int64_t handle, bool set, int32_t target, const char* layer_id,
                const char* name, const char* value = nullptr) {
  int64_t id = ++next_request_id;
  int32_t status =
      set ? map_texture_style_set(handle, id, target, layer_id, name, value)
          : map_texture_style_get(handle, id, target, layer_id, name);
  CHECK(status == MAP_TEXTURE_OK);
  Event result{};
  result.status = 1;
  CHECK(WaitFor([&] {
    for (const Event& event : EventsOfType(MAP_TEXTURE_EVENT_STYLE_RESULT)) {
      if (event.request_id == id) {
        result = event;
        return true;
      }
    }
    return false;
  }));
  return result;
}

Event SetStyle(int64_t handle, int32_t target, const char* layer_id,
               const char* name, const char* value) {
  return StyleCall(handle, true, target, layer_id, name, value);
}

Event GetStyle(int64_t handle, int32_t target, const char* layer_id,
               const char* name) {
  return StyleCall(handle, false, target, layer_id, name);
}

bool Contains(const std::string& text, const std::string& part) {
  return text.find(part) != std::string::npos;
}

void StylePropertiesRoundTrip() {
  int64_t handle = CreateMap(false);
  map_texture_load_style_json(handle, TerrainStyle().c_str());
  CHECK(WaitForStyleLoaded());

  Event set = SetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "terrain",
                       R"({"source": "dem", "exaggeration": 2})");
  CHECK(set.status == MLN_STATUS_OK);
  CHECK(set.message.empty());
  Event terrain = GetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "terrain");
  CHECK(terrain.status == MLN_STATUS_OK);
  CHECK(Contains(terrain.message, R"("exaggeration":2)"));

  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background", "visibility",
                 R"("none")")
            .status == MLN_STATUS_OK);
  Event visibility =
      GetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background", "visibility");
  CHECK(visibility.status == MLN_STATUS_OK);
  CHECK(visibility.message == R"("none")");
  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background",
                 "background-color", R"("#00ff00")")
            .status == MLN_STATUS_OK);
  CHECK(GetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background",
                 "background-color")
            .message == R"json("rgba(0,255,0,1)")json");

  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_GLOBAL_STATE, nullptr, "theme",
                 R"("dark")")
            .status == MLN_STATUS_OK);
  Event state = GetStyle(handle, MAP_TEXTURE_STYLE_GLOBAL_STATE, nullptr,
                         nullptr);
  CHECK(state.status == MLN_STATUS_OK);
  CHECK(Contains(state.message, R"("theme":"dark")"));

  // A null value resets the property; terrain then has no value.
  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "terrain", "null")
            .status == MLN_STATUS_OK);
  Event removed = GetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "terrain");
  CHECK(removed.status == MLN_STATUS_OK);
  CHECK(removed.message.empty());
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void StyleFailuresAreReportedWithTheirStatus() {
  int64_t handle = CreateMap(false);
  map_texture_load_style_json(handle, TerrainStyle().c_str());
  CHECK(WaitForStyleLoaded());

  Event missing = SetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "missing",
                           "visibility", R"("none")");
  CHECK(missing.status == MLN_STATUS_NOT_FOUND);
  CHECK(Contains(missing.message, "missing"));
  CHECK(GetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "missing", "visibility")
            .status == MLN_STATUS_NOT_FOUND);

  Event sprite = SetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "sprite",
                          R"("https://example.com/sprite")");
  CHECK(sprite.status == MLN_STATUS_UNSUPPORTED);
  CHECK(!sprite.message.empty());

  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "terrain", R"("dem")")
            .status == MLN_STATUS_INVALID_ARGUMENT);

  // Failures complete only the call: none is a render error.
  CHECK(RenderErrors().empty());

  CHECK(map_texture_style_set(handle, 1, 7, nullptr, "terrain", "null") ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_style_set(handle, 1, MAP_TEXTURE_STYLE_LAYER, nullptr,
                              "visibility", "null") ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_style_set(handle, 1, MAP_TEXTURE_STYLE_ROOT, nullptr,
                              "terrain", nullptr) ==
        MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  CHECK(map_texture_style_get(handle, 1, MAP_TEXTURE_STYLE_ROOT, nullptr,
                              nullptr) == MAP_TEXTURE_ERROR_INVALID_ARGUMENT);
  map_texture_dispose(handle);
  CHECK(map_texture_style_get(handle, 1, MAP_TEXTURE_STYLE_GLOBAL_STATE,
                              nullptr, nullptr) == MAP_TEXTURE_ERROR_DISPOSED);
}

void StyleSetBeforeStyleLoadsIsInvalidState() {
  int64_t handle = CreateMap(false);
  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_ROOT, nullptr, "terrain", "null")
            .status == MLN_STATUS_INVALID_STATE);
  map_texture_dispose(handle);
}

// Style properties belong to the loaded style: a style loaded later has the
// value its document sets.
void StyleLoadDiscardsLayerProperty() {
  int64_t handle = CreateMap(false);
  map_texture_load_style_json(handle, TerrainStyle().c_str());
  CHECK(WaitForStyleLoaded());
  constexpr char kGreen[] = R"json("rgba(0,255,0,1)")json";
  CHECK(SetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background",
                 "background-color", R"("#00ff00")")
            .status == MLN_STATUS_OK);
  CHECK(GetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background",
                 "background-color")
            .message == kGreen);

  map_texture_load_style_json(handle, TerrainStyle().c_str());
  CHECK(WaitFor(
      [] { return EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).size() >= 2; }));
  Event color = GetStyle(handle, MAP_TEXTURE_STYLE_LAYER, "background",
                         "background-color");
  CHECK(color.status == MLN_STATUS_OK);
  CHECK(color.message == R"json("rgba(255,255,255,1)")json");
  map_texture_dispose(handle);
}


// Sleep and wake (design D289 to D294 of the sleep-maps-when-hidden change).

// Wakes every map at the end of a test, also when it stops early.
struct WakeAtEnd {
  ~WakeAtEnd() { map_texture_set_asleep_for_testing(0); }
};

int CountOfType(int32_t type) {
  return static_cast<int>(EventsOfType(type).size());
}

void BufferMapSleepReleasesSessionAndBuffers() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateBufferMap();
  FakeBufferTarget* target = last_buffer_target;
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  CHECK(Stats(handle).session_attachments == 1);

  map_texture_set_asleep_for_testing(1);
  CHECK(target->will_sleep.load() == 1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  CHECK(target->buffer_releases.load() == 1);
  int64_t rendered = Stats(handle).rendered_frames;
  size_t ready = ReadyEvents().size();
  // Commands while asleep are accepted and render nothing; a second sleep
  // does nothing.
  map_texture_set_camera(handle, 10, 20, 5, 0, 2);
  map_texture_resize(handle, 120, 100, 2.0);
  map_texture_set_asleep_for_testing(1);
  Sleep(300);
  CHECK(Stats(handle).rendered_frames == rendered);
  CHECK(ReadyEvents().size() == ready);
  CHECK(target->will_sleep.load() == 1);

  map_texture_set_asleep_for_testing(0);
  CHECK(target->will_wake.load() == 1);
  CHECK(WaitFor([] {
    auto frames = ReadyEvents();
    return !frames.empty() && frames.back().zoom == 5 &&
           frames.back().physical_width == 240;
  }));
  auto stats = Stats(handle);
  CHECK(stats.session_attachments == 2);
  CHECK(stats.sleeps == 1);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void SurfaceMapSleepsAndWakesWithItsWindow() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));

  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  int64_t rendered = Stats(handle).rendered_frames;
  map_texture_set_camera(handle, 0, 0, 6, 0, 2);
  Sleep(300);
  CHECK(Stats(handle).rendered_frames == rendered);
  CHECK(!target->can_present.load());

  map_texture_set_asleep_for_testing(0);
  CHECK(WaitFor([] {
    auto frames = FrameEvents();
    return !frames.empty() && frames.back().zoom == 6;
  }));
  CHECK(Stats(handle).session_attachments == 2);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

using SessionEndCalls = std::vector<std::string>;

// A sleep detaches the session, and discards its frame results once the detach
// has completed.
void SleepDetachesSession() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));

  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  CHECK((ffi_wrappers::SessionEndCalls() ==
         SessionEndCalls{"detach", "drain"}));
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// Designs D333 and D334 of the service-session-after-abandon change: a sleep
// whose detach `arrange` makes fail abandons the session and services it
// once before it discards the frame results and releases the buffers, reports
// `errors`, and the map renders after the wake through a new session.
void CheckSleepAbandonsSession(void (*arrange)(),
                               const std::vector<std::string>& errors) {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateBufferMap();
  FakeBufferTarget* target = last_buffer_target;
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  size_t ready = ReadyEvents().size();

  arrange();
  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  ffi_wrappers::SetDetachStatus(MLN_STATUS_OK);
  ffi_wrappers::SetDetachCompletionStatus(MLN_STATUS_OK);
  ffi_wrappers::FailServiceAfterDetach(false);
  SessionEndCalls expected{"detach", "abandon", "service", "drain"};
  CHECK(target->SessionEndCallsAtRelease() == expected);
  CHECK(ffi_wrappers::SessionEndCalls() == expected);
  CHECK(RenderErrors() == errors);
  CHECK(ReadyEvents().size() == ready);

  map_texture_set_asleep_for_testing(0);
  map_texture_set_camera(handle, 0, 0, 7, 0, 2);
  CHECK(WaitForReadyZoom(handle, 7));
  CHECK(Stats(handle).session_attachments == 2);
  CHECK(RenderErrors() == errors);
  map_texture_dispose(handle);
}

void RefusedDetachAbandonsSession() {
  CheckSleepAbandonsSession(
      [] { ffi_wrappers::SetDetachStatus(MLN_STATUS_INVALID_STATE); }, {});
}

void DetachThatDoesNotCompleteAbandonsSession() {
  CheckSleepAbandonsSession([] { ffi_wrappers::FailServiceAfterDetach(true); },
                            {"detach didn't complete"});
}

void DetachOfLostTargetAbandonsSession() {
  CheckSleepAbandonsSession(
      [] { ffi_wrappers::SetDetachCompletionStatus(MLN_STATUS_TARGET_LOST); },
      {});
}

void SleepThenImmediateWakeEndsAttached() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  map_texture_set_asleep_for_testing(1);
  map_texture_set_asleep_for_testing(0);
  map_texture_set_camera(handle, 0, 0, 7, 0, 2);
  CHECK(WaitForReadyZoom(handle, 7));
  auto stats = Stats(handle);
  CHECK(stats.sleeps == 1);
  CHECK(stats.session_attachments == 2);
  map_texture_dispose(handle);
}

void FeatureStateAndQueriesSurviveSleep() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  map_texture_set_feature_state(handle, kLineSource, nullptr, "1",
                                R"({"selected":true})");
  CHECK(HasState(Query(handle, QuerySquare(2)), R"({"selected":true})"));
  int style_loads = CountOfType(MAP_TEXTURE_EVENT_STYLE_LOADED);

  map_texture_set_asleep_for_testing(1);
  // A query while asleep waits for a frame of the session after the wake.
  int64_t id = ++next_request_id;
  CHECK(map_texture_query_rendered_features(handle, id, QuerySquare(2).data(),
                                            nullptr, 0, nullptr) ==
        MAP_TEXTURE_OK);
  Sleep(300);
  for (const Event& event : EventsOfType(MAP_TEXTURE_EVENT_QUERY_RESULT)) {
    CHECK(event.request_id != id);
  }
  map_texture_set_asleep_for_testing(0);
  // The first frame of the new session may not draw the line yet: the session
  // builds its tiles again.
  CHECK(WaitForQueryResult(id).status == 0);
  REQUIRE(Settled(handle, 1));
  CHECK(HasState(Query(handle, QuerySquare(2)), R"({"selected":true})"));
  CHECK(CountOfType(MAP_TEXTURE_EVENT_STYLE_LOADED) == style_loads);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void OverlaysSurviveSleep() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateOverlayMap();
  SurfaceDart dart(handle);
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1));
  const std::vector<std::string> with_overlay = {
      "background", "water", "road", "o1-0", "road_label", "poi"};
  CHECK(WaitForLayers(with_overlay));
  REQUIRE(Settled(handle, 1));
  int style_loads = CountOfType(MAP_TEXTURE_EVENT_STYLE_LOADED);

  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  map_texture_set_asleep_for_testing(0);
  REQUIRE(Settled(handle, 1));
  CHECK(LayerIds() == with_overlay);
  Event hit = Query(handle, QuerySquare(2));
  CHECK(hit.message.find(R"("source":"o1-s0")") != std::string::npos);
  CHECK(CountOfType(MAP_TEXTURE_EVENT_STYLE_LOADED) == style_loads);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void MapCreatedAsleepAttachesAtWake() {
  WakeAtEnd wake_at_end;
  map_texture_set_asleep_for_testing(1);
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitForStyleLoaded());
  Sleep(300);
  auto stats = Stats(handle);
  CHECK(stats.session_attachments == 0);
  CHECK(stats.rendered_frames == 0);
  map_texture_set_asleep_for_testing(0);
  CHECK(WaitFor([] { return !ReadyEvents().empty(); }));
  CHECK(Stats(handle).session_attachments == 1);
  map_texture_dispose(handle);
}

void EngineSleepLeavesOtherEngineRendering() {
  WakeAtEnd wake_at_end;
  use_buffer_target = true;
  int64_t first = CreateMapWithRules({}, {}, nullptr, kEngine);
  // CreateMapWithRules finishes the releases and clears the events, so the
  // second map is created before either loads a style.
  char* message = nullptr;
  int64_t second = map_texture_create(kOtherEngine, 2.0, 1, kEventPort, FakePost, nullptr,
                                      nullptr, 0, nullptr, nullptr, nullptr, -1, &message);
  map_texture_string_free(message);
  use_buffer_target = false;
  REQUIRE(first > 0 && second > 0);
  for (int64_t handle : {first, second}) {
    map_texture_load_style_json(handle, NextStyle().c_str());
    map_texture_resize(handle, 100, 100, 2.0);
  }
  CHECK(WaitFor([&] {
    return Stats(first).rendered_frames >= 1 &&
           Stats(second).rendered_frames >= 1;
  }));

  map_texture::SetEngineAsleep(kEngine, true);
  CHECK(WaitFor([first] { return Stats(first).sleeps == 1; }));
  // A buffer map renders the next frame after Dart has chosen the latest.
  SelectNewest(second);
  int64_t first_rendered = Stats(first).rendered_frames;
  int64_t second_rendered = Stats(second).rendered_frames;
  for (int64_t handle : {first, second}) {
    map_texture_set_camera(handle, 0, 0, 4, 0, 2);
  }
  CHECK(WaitFor([&] {
    return Stats(second).rendered_frames > second_rendered;
  }));
  CHECK(Stats(second).sleeps == 0);
  CHECK(Stats(first).rendered_frames == first_rendered);
  map_texture::SetEngineAsleep(kEngine, false);
  CHECK(WaitFor([&] {
    return Stats(first).rendered_frames > first_rendered;
  }));
  map_texture_dispose(first);
  map_texture_dispose(second);
}

void MemoryWarningWhileAsleepReleasesNothing() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  map_texture_set_asleep_for_testing(1);
  map_texture_reduce_memory_use_for_testing();
  Sleep(300);
  CHECK(Stats(handle).memory_reductions == 0);
  map_texture_set_asleep_for_testing(0);
  map_texture_set_camera(handle, 0, 0, 3, 0, 2);
  CHECK(WaitForReadyZoom(handle, 3));
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// Design D578 of the post-events-without-isolate-entry change: an event whose
// post is refused is freed, and later events reach Dart.
void RefusedPostDropsEvent() {
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  SelectNewest(handle);
  size_t ready = ReadyEvents().size();
  int64_t rendered = Stats(handle).rendered_frames;
  posts_refused = true;
  map_texture_set_camera(handle, 0, 0, 5, 0, 2);
  CHECK(WaitFor(
      [handle, rendered] { return Stats(handle).rendered_frames > rendered; }));
  Sleep(100);
  posts_refused = false;
  CHECK(ReadyEvents().size() == ready);
  map_texture_set_camera(handle, 0, 0, 7, 0, 3);
  CHECK(WaitForReadyZoom(handle, 7));
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// Design D579: the end message follows every event of the map.
void DisposePostsEndMessageLast() {
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  int ends = 0;
  {
    std::lock_guard lock(events_mutex);
    ends = end_messages;
  }
  auto owner = last_owner.lock();
  // Chooses and presents frames, as Dart and the raster thread do, until the
  // dispose.
  std::thread render([handle, owner] {
    for (int i = 0;; ++i) {
      map_texture_set_camera(handle, 0, 0, 1 + (i % 10), 0, i + 2);
      map_texture_frame frame{};
      int32_t status = SelectNewest(handle, &frame);
      if (status == MAP_TEXTURE_ERROR_DISPOSED) return;
      if (status == MAP_TEXTURE_OK) owner->Present(frame.slot);
      Sleep(2);
    }
  });
  CHECK(WaitFor([] { return ReadyEvents().size() > 5; }));
  map_texture_dispose(handle);
  render.join();
  Sleep(300);
  std::lock_guard lock(events_mutex);
  CHECK(end_messages == ends + 1);
  CHECK(events_before_end == events.size());
}

void DisposeWhileAsleep() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  map_texture_set_asleep_for_testing(1);
  map_texture_set_camera(handle, 0, 0, 3, 0, 2);
  map_texture_dispose(handle);
  size_t count = 0;
  {
    std::lock_guard lock(events_mutex);
    count = events.size();
  }
  FinishReleases();
  map_texture_set_asleep_for_testing(0);
  Sleep(200);
  std::lock_guard lock(events_mutex);
  CHECK(events.size() == count);
}

// Maps hidden in a shown application (design D297 to D299 of the
// light-sleep-when-covered change).

void BufferMapHiddenKeepsDisplayedFrame() {
  int64_t handle = CreateBufferMap();
  FakeBufferTarget* target = last_buffer_target;
  auto owner = last_owner.lock();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  Event shown = NewestReady();
  Choose(handle, shown);
  void* shown_buffer = reinterpret_cast<void*>(intptr_t{shown.slot + 1});
  CHECK(owner->Present(shown.slot) == shown_buffer);
  int style_loads = CountOfType(MAP_TEXTURE_EVENT_STYLE_LOADED);

  CHECK(map_texture_set_hidden(handle, 1) == MAP_TEXTURE_OK);
  CHECK(target->will_sleep.load() == 1);
  CHECK(target->last_sleep_kind.load() == SleepKind::kKeepDisplayed);
  CHECK(target->last_displayed_slot.load() == shown.slot);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  CHECK(target->has_fallback.load());
  // The kept frame is displayed in place of the slot's released buffer.
  void* fallback = reinterpret_cast<void*>(intptr_t{100});
  CHECK(owner->Present(shown.slot) == fallback);
  int64_t rendered = Stats(handle).rendered_frames;
  size_t ready = ReadyEvents().size();
  map_texture_set_camera(handle, 10, 20, 6, 0, 2);
  Sleep(300);
  CHECK(Stats(handle).rendered_frames == rendered);
  CHECK(ReadyEvents().size() == ready);
  CHECK(SelectNewest(handle) == MAP_TEXTURE_NOT_SELECTED);

  CHECK(map_texture_set_hidden(handle, 0) == MAP_TEXTURE_OK);
  CHECK(target->will_wake.load() == 1);
  CHECK(WaitFor([] {
    auto frames = ReadyEvents();
    return !frames.empty() && frames.back().zoom == 6;
  }));
  // Until Dart chooses a frame rendered after the wake, the kept frame is
  // displayed, whichever slot the new frame is in.
  CHECK(owner->Present(shown.slot) == fallback);
  CHECK(target->has_fallback.load());
  Event woken = NewestReady();
  // Flutter's raster thread can still draw the scene built before the choice,
  // so the kept frame stays until the chosen frame is presented.
  Choose(handle, woken);
  int other_slot = (woken.slot + 1) % map_texture::kBufferCount;
  CHECK(owner->Present(other_slot) == fallback);
  CHECK(owner->Present(woken.slot) ==
        reinterpret_cast<void*>(intptr_t{woken.slot + 1}));
  CHECK(!target->has_fallback.load());
  CHECK(Stats(handle).session_attachments == 2);
  CHECK(CountOfType(MAP_TEXTURE_EVENT_STYLE_LOADED) == style_loads);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

// Restores the default hold of partial frames after a wake.
struct DefaultWakeTimeoutAtEnd {
  ~DefaultWakeTimeoutAtEnd() {
    map_texture_set_wake_full_frame_timeout_for_testing(-1);
  }
};

int64_t MsSince(std::chrono::steady_clock::time_point start) {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             std::chrono::steady_clock::now() - start)
      .count();
}

void WrapperReportsPartialFrames() {
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  int64_t rendered = Stats(handle).rendered_frames;
  ffi_wrappers::ReportPartialFrames(2);
  for (int i = 0; i < 3; ++i) {
    map_texture_set_camera(handle, 0, 0, 3 + i, 0, 2 + i);
    CHECK(WaitFor([handle, rendered, i] {
      return Stats(handle).rendered_frames > rendered + i;
    }));
  }
  CHECK(ffi_wrappers::PartialFramesReported() == 2);
  // Outside the hold after a wake, partial frames are published.
  CHECK(Stats(handle).wake_partial_frames_held == 0);
  map_texture_dispose(handle);
}

void BufferMapHoldsPartialFramesAfterWake() {
  WakeAtEnd wake_at_end;
  DefaultWakeTimeoutAtEnd timeout_at_end;
  map_texture_set_wake_full_frame_timeout_for_testing(10'000);
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));

  // The new session may render more than one frame, as labels fade in.
  ffi_wrappers::ReportPartialFrames(1'000);
  size_t ready = ReadyEvents().size();
  map_texture_set_asleep_for_testing(0);
  CHECK(WaitFor([] { return ffi_wrappers::PartialFramesReported() >= 1; }));
  map_texture_set_camera(handle, 0, 0, 4, 0, 2);
  CHECK(WaitFor([] { return ffi_wrappers::PartialFramesReported() >= 2; }));
  Sleep(100);
  CHECK(ReadyEvents().size() == ready);

  ffi_wrappers::ReportPartialFrames(0);
  map_texture_set_camera(handle, 0, 0, 5, 0, 3);
  CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
  CHECK(ReadyEvents()[ready].zoom == 5);
  auto stats = Stats(handle);
  CHECK(stats.wake_partial_frames_held == ffi_wrappers::PartialFramesReported());
  CHECK(stats.wake_timeouts == 0);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void BufferMapPacesRendersWhileItKeepsPartialFrame() {
  WakeAtEnd wake_at_end;
  DefaultWakeTimeoutAtEnd timeout_at_end;
  map_texture_set_wake_full_frame_timeout_for_testing(1'000);
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  int64_t rendered = Stats(handle).rendered_frames;
  ffi_wrappers::ReportPartialFrames(1'000'000, /*needs_repaint=*/true);
  size_t ready = ReadyEvents().size();
  map_texture_set_asleep_for_testing(0);
  CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
  // At most one render per refresh interval of 1/60 s during the hold of 1 s.
  int64_t during = Stats(handle).rendered_frames - rendered;
  CHECK(during >= 2);
  CHECK(during <= 75);
  CHECK(Stats(handle).wake_timeouts == 1);
  map_texture_dispose(handle);
}

void SleepDuringHoldReleasesKeptPartialFrame() {
  WakeAtEnd wake_at_end;
  DefaultWakeTimeoutAtEnd timeout_at_end;
  map_texture_set_wake_full_frame_timeout_for_testing(10'000);
  int64_t handle = CreateBufferMap();
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  ffi_wrappers::ReportPartialFrames(1'000);
  size_t ready = ReadyEvents().size();
  map_texture_set_asleep_for_testing(0);
  CHECK(WaitFor([] { return ffi_wrappers::PartialFramesReported() >= 1; }));

  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 2; }));
  CHECK(ReadyEvents().size() == ready);
  ffi_wrappers::ReportPartialFrames(0);
  int held = ffi_wrappers::PartialFramesReported();
  map_texture_set_asleep_for_testing(0);
  map_texture_set_camera(handle, 0, 0, 6, 0, 2);
  CHECK(WaitForReadyZoom(handle, 6));
  auto stats = Stats(handle);
  CHECK(stats.session_attachments == 3);
  CHECK(stats.wake_partial_frames_held == held);
  CHECK(stats.wake_timeouts == 0);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void SurfaceMapPublishesKeptPartialFrameAtDeadline() {
  WakeAtEnd wake_at_end;
  DefaultWakeTimeoutAtEnd timeout_at_end;
  map_texture_set_wake_full_frame_timeout_for_testing(300);
  int64_t handle = CreateMap();
  SurfaceDart dart(handle);
  map_texture_resize(handle, 100, 100, 2.0);
  REQUIRE(Settled(handle, 1));
  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));

  ffi_wrappers::ReportPartialFrames(1'000);
  size_t ready = ReadyEvents().size();
  auto woke = std::chrono::steady_clock::now();
  map_texture_set_asleep_for_testing(0);
  CHECK(WaitFor([ready] { return ReadyEvents().size() > ready; }));
  int64_t elapsed = MsSince(woke);
  CHECK(elapsed >= 250);
  CHECK(elapsed < 2'000);
  CHECK(ffi_wrappers::PartialFramesReported() >= 1);
  CHECK(Stats(handle).wake_timeouts == 1);

  // After the deadline, partial frames are published as they render.
  map_texture_set_camera(handle, 0, 0, 6, 0, 2);
  CHECK(WaitFor([] {
    auto frames = ReadyEvents();
    return !frames.empty() && frames.back().zoom == 6;
  }));
  CHECK(Stats(handle).wake_timeouts == 1);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void QueryAfterWakeWaitsForPublishedFrame() {
  WakeAtEnd wake_at_end;
  DefaultWakeTimeoutAtEnd timeout_at_end;
  map_texture_set_wake_full_frame_timeout_for_testing(10'000);
  int64_t handle = CreateLineMap();
  SurfaceDart dart(handle);
  CHECK(WaitForStyleLoaded());
  REQUIRE(Settled(handle, 1));
  CHECK(FindsLine(Query(handle, QuerySquare(2))));
  map_texture_set_asleep_for_testing(1);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));

  // The new session may render more than one frame, as labels fade in.
  ffi_wrappers::ReportPartialFrames(1'000);
  map_texture_set_asleep_for_testing(0);
  int64_t id = ++next_request_id;
  CHECK(map_texture_query_rendered_features(handle, id, QuerySquare(2).data(),
                                            nullptr, 0, nullptr) ==
        MAP_TEXTURE_OK);
  CHECK(WaitFor([] { return ffi_wrappers::PartialFramesReported() == 1; }));
  Sleep(200);
  for (const Event& event : EventsOfType(MAP_TEXTURE_EVENT_QUERY_RESULT)) {
    CHECK(event.request_id != id);
  }

  ffi_wrappers::ReportPartialFrames(0);
  map_texture_set_camera(handle, 0, 0, kQueryZoom + 0.01, 0, 2);
  CHECK(FindsLine(WaitForQueryResult(id)));
  CHECK(Stats(handle).wake_partial_frames_held >= 1);
  CHECK(Stats(handle).wake_timeouts == 0);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void HiddenMapSleepKindFollowsEngine() {
  WakeAtEnd wake_at_end;
  int64_t handle = CreateBufferMap();
  FakeBufferTarget* target = last_buffer_target;
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(ReadySettled(1));
  Choose(handle, NewestReady());

  map_texture_set_hidden(handle, 1);
  CHECK(target->last_sleep_kind.load() == SleepKind::kKeepDisplayed);
  CHECK(WaitFor([target] { return target->has_fallback.load(); }));

  // The application is hidden: the kept frame is released.
  map_texture::SetEngineAsleep(kEngine, true);
  CHECK(target->will_sleep.load() == 2);
  CHECK(target->last_sleep_kind.load() == SleepKind::kKeepNothing);
  CHECK(WaitFor([target] { return !target->has_fallback.load(); }));
  CHECK(Stats(handle).sleeps == 1);

  // The application is shown while the map is still hidden: it stays
  // asleep with nothing kept.
  int64_t rendered = Stats(handle).rendered_frames;
  map_texture::SetEngineAsleep(kEngine, false);
  map_texture_set_camera(handle, 0, 0, 5, 0, 2);
  Sleep(300);
  CHECK(target->will_wake.load() == 0);
  CHECK(target->will_sleep.load() == 2);
  CHECK(Stats(handle).rendered_frames == rendered);

  map_texture_set_hidden(handle, 0);
  CHECK(target->will_wake.load() == 1);
  CHECK(WaitFor([] {
    auto frames = ReadyEvents();
    return !frames.empty() && frames.back().zoom == 5;
  }));
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void MapHiddenBeforeItsFirstFrameKeepsNothing() {
  int64_t handle = CreateBufferMap();
  FakeBufferTarget* target = last_buffer_target;
  map_texture_set_hidden(handle, 1);
  map_texture_resize(handle, 100, 100, 2.0);
  CHECK(WaitForStyleLoaded());
  Sleep(300);
  CHECK(Stats(handle).session_attachments == 0);
  CHECK(Stats(handle).rendered_frames == 0);
  CHECK(target->last_displayed_slot.load() == -1);
  CHECK(!target->has_fallback.load());
  map_texture_set_hidden(handle, 0);
  CHECK(WaitFor([] { return !ReadyEvents().empty(); }));
  map_texture_dispose(handle);
}

void SurfaceMapHiddenKeepsDisplayedImage() {
  int64_t handle = CreateMap();
  FakeSurfaceTarget* target = last_target;
  uint64_t shown = 0;
  {
    SurfaceDart dart(handle);
    map_texture_resize(handle, 100, 100, 2.0);
    REQUIRE(Settled(handle, 1));
    REQUIRE(WaitFor([target] {
      std::lock_guard lock(target->mutex);
      return !target->pushed.empty();
    }));
  }
  {
    std::lock_guard lock(target->mutex);
    shown = target->pushed.back();
  }
  map_texture_set_hidden(handle, 1);
  CHECK(target->last_sleep_kind.load() == SleepKind::kKeepDisplayed);
  CHECK(WaitFor([handle] { return Stats(handle).sleeps == 1; }));
  CHECK(target->kept_image.load() == shown);
  {
    std::lock_guard lock(target->mutex);
    CHECK(std::find(target->closed.begin(), target->closed.end(), shown) ==
          target->closed.end());
    CHECK(target->images.empty());
  }
  SurfaceDart dart(handle);
  map_texture_set_camera(handle, 0, 0, 6, 0, 2);
  map_texture_set_hidden(handle, 0);
  CHECK(WaitFor([] {
    auto frames = FrameEvents();
    return !frames.empty() && frames.back().zoom == 6;
  }));
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

void SetHiddenAfterDisposeIsRefused() {
  int64_t handle = CreateBufferMap();
  map_texture_dispose(handle);
  CHECK(map_texture_set_hidden(handle, 1) == MAP_TEXTURE_ERROR_DISPOSED);
}

// Attribution (design D325 of the add-attribution-api change).

std::vector<std::string> AttributionMessages() {
  std::vector<std::string> messages;
  for (const Event& event : EventsOfType(MAP_TEXTURE_EVENT_ATTRIBUTION)) {
    messages.push_back(event.message);
  }
  return messages;
}

// A style with a GeoJSON source with `attribution`, used by a line layer, and
// a source without attribution.
std::string AttributedStyle(const std::string& attribution) {
  std::string escaped;
  for (char c : attribution) {
    if (c == '"') escaped += '\\';
    escaped += c;
  }
  return R"({"version": 8, "sources": {)"
         R"("a": {"type": "geojson", "attribution": ")" + escaped +
         R"(", "data": {"type": "FeatureCollection", "features": []}},)"
         R"( "b": {"type": "geojson", "data": {"type": "FeatureCollection", "features": []}}},)"
         R"( "layers": [{"id": "background", "type": "background"},)"
         R"( {"id": "a", "type": "line", "source": "a"},)"
         R"( {"id": "b", "type": "line", "source": "b"}]})";
}

// A surface map at kQueryZoom that has loaded `style`.
int64_t CreateMapWithStyle(const std::string& style) {
  int64_t handle = CreateMap(false);
  map_texture_load_style_json(handle, style.c_str());
  map_texture_resize(handle, 120, 90, 2.0);
  map_texture_set_camera(handle, 0, 0, kQueryZoom, 0, 1);
  return handle;
}

void InlineAttributionIsEmittedOnce() {
  int64_t handle = CreateMapWithStyle(
      AttributedStyle(R"(<a href="https://a.example">&copy; A</a>)"));
  SurfaceDart dart(handle);
  REQUIRE(Settled(handle, 1));
  CHECK(AttributionMessages() ==
        std::vector<std::string>{R"(["<a href=\"https://a.example\">&copy; A</a>"])"});
  map_texture_dispose(handle);
}

void AttributionsKeepTheOrderOfTheStylesSources() {
  int64_t handle = CreateMapWithStyle(
      R"({"version": 8, "sources": {)"
      R"("z": {"type": "geojson", "attribution": "Z \u00a9 \"1\"",)"
      R"( "data": {"type": "FeatureCollection", "features": []}},)"
      R"( "none": {"type": "geojson",)"
      R"( "data": {"type": "FeatureCollection", "features": []}},)"
      R"( "a": {"type": "geojson", "attribution": "A",)"
      R"( "data": {"type": "FeatureCollection", "features": []}}},)"
      R"( "layers": [{"id": "z", "type": "line", "source": "z"},)"
      R"( {"id": "none", "type": "line", "source": "none"},)"
      R"( {"id": "a", "type": "line", "source": "a"}]})");
  SurfaceDart dart(handle);
  REQUIRE(Settled(handle, 1));
  CHECK(AttributionMessages() ==
        std::vector<std::string>{"[\"Z \u00a9 \\\"1\\\"\",\"A\"]"});
  map_texture_dispose(handle);
}

// A TileJSON file with an attribution, written once to a temporary directory.
// Returns its URL.
std::string AttributedTileJsonUrl() {
  static std::string url = [] {
    std::string path = std::string(NSTemporaryDirectory().UTF8String) +
                       "mapigrade-attribution-test.json";
    NSString* json = @"{\"tilejson\": \"2.2.0\", \"attribution\": \"Tile data\","
                     @" \"minzoom\": 0, \"maxzoom\": 0,"
                     @" \"tiles\": [\"file:///mapigrade-missing-tiles/{z}/{x}/{y}.pbf\"]}";
    [json writeToFile:[NSString stringWithUTF8String:path.c_str()]
           atomically:YES
             encoding:NSUTF8StringEncoding
                error:nil];
    return "file://" + path;
  }();
  return url;
}

void TileJsonAttributionIsEmittedAfterItLoads() {
  int64_t handle = CreateMapWithStyle(
      R"({"version": 8, "sources": {"t": {"type": "vector", "url": ")" +
      AttributedTileJsonUrl() +
      R"("}}, "layers": [{"id": "background", "type": "background"},)"
      R"( {"id": "t", "type": "line", "source": "t", "source-layer": "l"}]})");
  SurfaceDart dart(handle);
  CHECK(WaitFor([] { return !AttributionMessages().empty(); }));
  REQUIRE(Settled(handle, 1));
  CHECK(AttributionMessages() == std::vector<std::string>{R"(["Tile data"])"});
  map_texture_dispose(handle);
}

void StyleSwitchEmitsNewAttributionOnce() {
  int64_t handle = CreateMapWithStyle(AttributedStyle("A"));
  SurfaceDart dart(handle);
  REQUIRE(Settled(handle, 1));
  map_texture_load_style_json(handle, AttributedStyle("B").c_str());
  CHECK(WaitFor(
      [] { return EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).size() >= 2; }));
  REQUIRE(Settled(handle, 1));
  CHECK((AttributionMessages() ==
         std::vector<std::string>{R"(["A"])", R"(["B"])"}));
  // A style without attribution empties the list.
  map_texture_load_style_json(handle, NextStyle().c_str());
  CHECK(WaitFor(
      [] { return EventsOfType(MAP_TEXTURE_EVENT_STYLE_LOADED).size() >= 3; }));
  REQUIRE(Settled(handle, 1));
  CHECK((AttributionMessages() ==
         std::vector<std::string>{R"(["A"])", R"(["B"])", "[]"}));
  map_texture_dispose(handle);
}

void OverlayDataUpdateEmitsNoAttribution() {
  int64_t handle = CreateMapWithStyle(AttributedStyle("A"));
  SurfaceDart dart(handle);
  SetOverlaySource(handle, 1, LineGeoJson(1));
  SetOverlayLayers(handle, 1, LineLayersJson(1, 1));
  REQUIRE(Settled(handle, 1));
  CHECK(WaitFor([] {
    auto ids = LayerIds();
    return std::count(ids.begin(), ids.end(), "o1-0") == 1;
  }));
  REQUIRE(Settled(handle, 1));
  int lists = ffi_wrappers::SourceListCalls();
  for (int v = 2; v < 5; ++v) {
    SetOverlaySource(handle, 1, LineGeoJson(v));
    REQUIRE(Settled(handle, 1));
  }
  CHECK(AttributionMessages() == std::vector<std::string>{R"(["A"])"});
  CHECK(ffi_wrappers::SourceListCalls() == lists);
  CHECK(RenderErrors().empty());
  map_texture_dispose(handle);
}

int main(int argc, char** argv) {
  struct Test {
    const char* name;
    void (*run)();
  };
  const Test tests[] = {
      {"RefusedPostDropsEvent", RefusedPostDropsEvent},
      {"FrameChoiceSendsNoEvent", FrameChoiceSendsNoEvent},
      {"DisposePostsEndMessageLast", DisposePostsEndMessageLast},
      {"SurfaceFrameIsReportedWithoutDisplayTime",
       SurfaceFrameIsReportedWithoutDisplayTime},
      {"NoRenderWithoutSurface", NoRenderWithoutSurface},
      {"TaskWaitEndsAtDispose", TaskWaitEndsAtDispose},
      {"RendersArePacedByRefreshInterval", RendersArePacedByRefreshInterval},
      {"SurfaceFrameIsReadyWhenItsImageArrives",
       SurfaceFrameIsReadyWhenItsImageArrives},
      {"SurfaceImageBeforeRenderReturns", SurfaceImageBeforeRenderReturns},
      {"SurfaceFrameWithoutImageIsFreedByNewerFrame",
       SurfaceFrameWithoutImageIsFreedByNewerFrame},
      {"SurfaceSlotIsFreedAfterThreeLaterChoices",
       SurfaceSlotIsFreedAfterThreeLaterChoices},
      {"SurfaceImageOfUnknownFrameIsReportedOnce",
       SurfaceImageOfUnknownFrameIsReportedOnce},
      {"SurfaceTargetTaskFreesQueuedFrame", SurfaceTargetTaskFreesQueuedFrame},
      {"SurfaceResizeGivesArmedFrameIdDuringReplacement",
       SurfaceResizeGivesArmedFrameIdDuringReplacement},
      {"TargetTaskReplacesSessionTarget", TargetTaskReplacesSessionTarget},
      {"FailedTargetReplacementEndsSession",
       FailedTargetReplacementEndsSession},
      {"ResizeWithFailedTargetReplacementAttachesNewSession",
       ResizeWithFailedTargetReplacementAttachesNewSession},
      {"TargetReplacementThatNeverCompletesEndsSession",
       TargetReplacementThatNeverCompletesEndsSession},
      {"AttachThatNeverCompletesFails", AttachThatNeverCompletesFails}, {"FailedAttachIsDetached", FailedAttachIsDetached}, {"LostDeviceIsReplaced", LostDeviceIsReplaced},
      {"DisposeEndsWaitForPendingReplacement",
       DisposeEndsWaitForPendingReplacement},
      {"SurfaceResetSlotsReleasesImages", SurfaceResetSlotsReleasesImages},
      {"IdleMapRendersNothing", IdleMapRendersNothing},
      {"NoRenderWhilePaused", NoRenderWhilePaused},
      {"BufferMapSleepReleasesSessionAndBuffers",
       BufferMapSleepReleasesSessionAndBuffers},
      {"SurfaceMapSleepsAndWakesWithItsWindow",
       SurfaceMapSleepsAndWakesWithItsWindow},
      {"SleepDetachesSession", SleepDetachesSession},
      {"RefusedDetachAbandonsSession", RefusedDetachAbandonsSession},
      {"DetachThatDoesNotCompleteAbandonsSession",
       DetachThatDoesNotCompleteAbandonsSession},
      {"DetachOfLostTargetAbandonsSession", DetachOfLostTargetAbandonsSession},
      {"SleepThenImmediateWakeEndsAttached", SleepThenImmediateWakeEndsAttached},
      {"FeatureStateAndQueriesSurviveSleep", FeatureStateAndQueriesSurviveSleep},
      {"OverlaysSurviveSleep", OverlaysSurviveSleep},
      {"MapCreatedAsleepAttachesAtWake", MapCreatedAsleepAttachesAtWake},
      {"EngineSleepLeavesOtherEngineRendering",
       EngineSleepLeavesOtherEngineRendering},
      {"MemoryWarningWhileAsleepReleasesNothing",
       MemoryWarningWhileAsleepReleasesNothing},
      {"DisposeWhileAsleep", DisposeWhileAsleep},
      {"BufferMapHiddenKeepsDisplayedFrame",
       BufferMapHiddenKeepsDisplayedFrame},
      {"WrapperReportsPartialFrames", WrapperReportsPartialFrames},
      {"BufferMapHoldsPartialFramesAfterWake",
       BufferMapHoldsPartialFramesAfterWake},
      {"BufferMapPacesRendersWhileItKeepsPartialFrame",
       BufferMapPacesRendersWhileItKeepsPartialFrame},
      {"SleepDuringHoldReleasesKeptPartialFrame",
       SleepDuringHoldReleasesKeptPartialFrame},
      {"SurfaceMapPublishesKeptPartialFrameAtDeadline",
       SurfaceMapPublishesKeptPartialFrameAtDeadline},
      {"QueryAfterWakeWaitsForPublishedFrame",
       QueryAfterWakeWaitsForPublishedFrame},
      {"HiddenMapSleepKindFollowsEngine", HiddenMapSleepKindFollowsEngine},
      {"MapHiddenBeforeItsFirstFrameKeepsNothing",
       MapHiddenBeforeItsFirstFrameKeepsNothing},
      {"SurfaceMapHiddenKeepsDisplayedImage",
       SurfaceMapHiddenKeepsDisplayedImage},
      {"SetHiddenAfterDisposeIsRefused", SetHiddenAfterDisposeIsRefused},
      {"FrameReportsLatestCameraSequenceNumber",
       FrameReportsLatestCameraSequenceNumber},
      {"LastRenderedViewIsNewestFrame", LastRenderedViewIsNewestFrame},
      {"StyleTransitionRendersMoreThanOneFrame",
       StyleTransitionRendersMoreThanOneFrame},
      {"CameraChangesDeliverNoCameraEvents",
       CameraChangesDeliverNoCameraEvents},
      {"QueryBeforeFirstRenderIsEmpty", QueryBeforeFirstRenderIsEmpty},
      {"QueryFindsLineAtRest", QueryFindsLineAtRest},
      {"QueryReadsLastRenderedFrameWhileCameraMoves",
       QueryReadsLastRenderedFrameWhileCameraMoves},
      {"InvalidFilterFailsQuery", InvalidFilterFailsQuery},
      {"QueryResultsArriveInRequestOrder", QueryResultsArriveInRequestOrder},
      {"FeatureStateIsReturnedByQuery", FeatureStateIsReturnedByQuery},
      {"FeatureStateIsKeptAcrossStyleLoads", FeatureStateIsKeptAcrossStyleLoads},
      {"QueryWaitsForFeatureStateQueuedBeforeIt",
       QueryWaitsForFeatureStateQueuedBeforeIt},
      {"FeatureStateFailureIsReported", FeatureStateFailureIsReported},
      {"InvalidQueryArgumentsAreRejected", InvalidQueryArgumentsAreRejected},
      {"ReadyEventPrecedesDisplayedEvent", ReadyEventPrecedesDisplayedEvent},
      {"NewestFrameIsChosenAfterReplacement",
       NewestFrameIsChosenAfterReplacement},
      {"RenderWaitingForChoiceStartsAfterChoice",
       RenderWaitingForChoiceStartsAfterChoice},
      {"MapDoesNotRenderIntoHeldSlot", MapDoesNotRenderIntoHeldSlot},
      {"FrameIsPublishedAfterProducerSyncAndReleasedWhenSlotIsFree",
       FrameIsPublishedAfterProducerSyncAndReleasedWhenSlotIsFree},
      {"FrameWithUnwaitableProducerSyncIsNotPublished",
       FrameWithUnwaitableProducerSyncIsNotPublished},
      {"PublishedFrameKeepsItsProjection", PublishedFrameKeepsItsProjection},
      {"IdleBufferMapRendersNothing", IdleBufferMapRendersNothing},
      {"AllSlotsHeldWithoutPresent", AllSlotsHeldWithoutPresent},
      {"SelectAfterDisposeReportsDisposed", SelectAfterDisposeReportsDisposed},
      {"SurfaceMapHasSixSlotsWithOneTexture",
       SurfaceMapHasSixSlotsWithOneTexture},
      {"NoCacheSizeWithoutValue", NoCacheSizeWithoutValue},
      {"CacheSizeIsSetBeforeMapAndStyle", CacheSizeIsSetBeforeMapAndStyle},
      {"CacheSizeAppliesToMapsCreatedAfterIt",
       CacheSizeAppliesToMapsCreatedAfterIt},
      {"NegativeCacheSizeIsRejected", NegativeCacheSizeIsRejected},
      {"ZeroCacheSizeIsApplied", ZeroCacheSizeIsApplied},
      {"CacheSizeFailureIsReportedAndMapRenders",
       CacheSizeFailureIsReportedAndMapRenders},
      {"FirstMatchingHeaderRuleApplies", FirstMatchingHeaderRuleApplies},
      {"RuleWithoutHeadersAddsNone", RuleWithoutHeadersAddsNone}, {"RuleReplacesUserAgentOfMatchingRequests", RuleReplacesUserAgentOfMatchingRequests}, {"DisposeWhileARequestWaits", DisposeWhileARequestWaits},
      {"NoHeaderTransformWithoutRules", NoHeaderTransformWithoutRules},
      {"EmptyAssetPathKeepsDefault", EmptyAssetPathKeepsDefault},
      {"UserAgentSetsRuntimeOption", UserAgentSetsRuntimeOption},
      {"DrapeMemoryLimitSetsMapOption", DrapeMemoryLimitSetsMapOption},
      {"NegativeDrapeMemoryLimitSetsNone", NegativeDrapeMemoryLimitSetsNone},
      {"NoUserAgentKeepsDefault", NoUserAgentKeepsDefault},
      {"ManagedHeaderOfARuleFailsItsRequests", ManagedHeaderOfARuleFailsItsRequests},
      {"InvalidRuleArraysFailCreate", InvalidRuleArraysFailCreate},
      {"FailedInitReportsMessage", FailedInitReportsMessage},
      {"StartStepsAreTraced", StartStepsAreTraced},
      {"FailedStartIsTraced", FailedStartIsTraced},
      {"GlyphFailureIsReportedAsLoadFailure",
       GlyphFailureIsReportedAsLoadFailure},
      {"MapKeepsItsEngineToken", MapKeepsItsEngineToken},
      {"DisposeEngineMapsDisposesOnlyThatEngine",
       DisposeEngineMapsDisposesOnlyThatEngine},
      {"DisposeEngineMapsFinishesEarlierDispose",
       DisposeEngineMapsFinishesEarlierDispose},
      {"DisposeReturnsWhileMapThreadIsBlocked",
       DisposeReturnsWhileMapThreadIsBlocked},
      {"DisposeEngineMapsReturnsWhileMapThreadIsBlocked",
       DisposeEngineMapsReturnsWhileMapThreadIsBlocked},
      {"ReleaseThreadStartsAgainAfterExit", ReleaseThreadStartsAgainAfterExit},
      {"UnknownEngineFailsCreate", UnknownEngineFailsCreate},
      {"LoadedMapIsAtRest", LoadedMapIsAtRest},
      {"SettledWaitsForSlowFrame", SettledWaitsForSlowFrame},
      {"PausedMapWithPendingUpdateIsNotAtRest",
       PausedMapWithPendingUpdateIsNotAtRest},
      {"OverlayAppearsInStyleBelowLabels", OverlayAppearsInStyleBelowLabels},
      {"OverlayDataChangeSendsOnlyData", OverlayDataChangeSendsOnlyData},
      {"OverlayRemoveDeletesLayersThenSource",
       OverlayRemoveDeletesLayersThenSource},
      {"InvalidOverlaySourceArgumentsAreRejected",
       InvalidOverlaySourceArgumentsAreRejected},
      {"InvalidGeoJsonIsReportedAsRejected", InvalidGeoJsonIsReportedAsRejected},
      {"InvalidOverlayLayersAreRejected", InvalidOverlayLayersAreRejected},
      {"OverlaysAtSameAnchorFollowOrderKeyInStyle",
       OverlaysAtSameAnchorFollowOrderKeyInStyle},
      {"OverlaysAreInstalledAgainAfterStyleLoad",
       OverlaysAreInstalledAgainAfterStyleLoad},
      {"OverlaySetBeforeStyleLoadsIsInstalledWhenItLoads",
       OverlaySetBeforeStyleLoadsIsInstalledWhenItLoads},
      {"MissingBelowLayerIsReportedOncePerStyleLoad",
       MissingBelowLayerIsReportedOncePerStyleLoad},
      {"OverlayWithTwoSourcesIsDrawnOnceBothExist",
       OverlayWithTwoSourcesIsDrawnOnceBothExist},
      {"RejectedLayerJsonIsReportedAsRejected",
       RejectedLayerJsonIsReportedAsRejected},
      {"CollidingLayerIdLeavesTheOverlayOut",
       CollidingLayerIdLeavesTheOverlayOut},
      {"RasterAndGeoJsonSourcesAreDrawn", RasterAndGeoJsonSourcesAreDrawn},
      {"LayerPropertyChangeKeepsTheLayer", LayerPropertyChangeKeepsTheLayer},
      {"OverlayTileFailureIsReportedAsLoadFailure",
       OverlayTileFailureIsReportedAsLoadFailure},
      {"OverlayImageIsDrawnAfterStyleSwitch",
       OverlayImageIsDrawnAfterStyleSwitch},
      {"OverlayFeatureStateSurvivesStyleSwitch",
       OverlayFeatureStateSurvivesStyleSwitch},
      {"OwnedMapRendersItsInitialCamera", OwnedMapRendersItsInitialCamera},
      {"OwnedMapRejectsInvalidStart", OwnedMapRejectsInvalidStart},
      {"CameraCommandsAreRefusedWhenDartOwnsTheCamera",
       CameraCommandsAreRefusedWhenDartOwnsTheCamera},
      {"JumpReportsCompleted", JumpReportsCompleted}, {"LayerMapKeepsItsBearingAtLowZoom", LayerMapKeepsItsBearingAtLowZoom}, {"OwnedMapKeepsPitchAndBearingAtLowZoom", OwnedMapKeepsPitchAndBearingAtLowZoom}, {"MapsHaveTheReducedTileDetail", MapsHaveTheReducedTileDetail},
      {"CancelledEaseReportsCancelled", CancelledEaseReportsCancelled},
      {"LimitsKeepJumpWithinBounds", LimitsKeepJumpWithinBounds},
      {"FitBoundsWithoutRoomIsCancelled", FitBoundsWithoutRoomIsCancelled},
      {"FocusMovesTheCenter", FocusMovesTheCenter},
      {"FitWithUnevenPaddingCentersTheAreaInTheRest",
       FitWithUnevenPaddingCentersTheAreaInTheRest},
      {"BaseMotionIsTheFfisDefault", BaseMotionIsTheFfisDefault},
      {"GestureOptionsSetTheMapsMotion", GestureOptionsSetTheMapsMotion},
      {"TwistAcrossNorthReportsOneNotch", TwistAcrossNorthReportsOneNotch},
      {"DragMovesCameraByItsDistance", DragMovesCameraByItsDistance},
      {"TapIsReportedByRecognizer", TapIsReportedByRecognizer},
      {"FrameReportsItsMatrix", FrameReportsItsMatrix},
      {"FrameReportsAGlobe", FrameReportsAGlobe},
      {"FrameLookupsFollowTerrain", FrameLookupsFollowTerrain}, {"FrameLookupsFollowANegativePitch", FrameLookupsFollowANegativePitch},
      {"FrameLookupsEndForOldFrames", FrameLookupsEndForOldFrames},
      {"MarkerPositionsFollowTheList", MarkerPositionsFollowTheList},
      {"FramesWithoutMarkersConvertNothing",
       FramesWithoutMarkersConvertNothing},
      {"FrameLookupsRunWhileTheMapRenders",
       FrameLookupsRunWhileTheMapRenders},
      {"StylePropertiesRoundTrip", StylePropertiesRoundTrip},
      {"StyleFailuresAreReportedWithTheirStatus",
       StyleFailuresAreReportedWithTheirStatus},
      {"StyleSetBeforeStyleLoadsIsInvalidState",
       StyleSetBeforeStyleLoadsIsInvalidState},
      {"StyleLoadDiscardsLayerProperty", StyleLoadDiscardsLayerProperty},
      {"InlineAttributionIsEmittedOnce", InlineAttributionIsEmittedOnce}, {"AttributionsKeepTheOrderOfTheStylesSources", AttributionsKeepTheOrderOfTheStylesSources},
      {"TileJsonAttributionIsEmittedAfterItLoads",
       TileJsonAttributionIsEmittedAfterItLoads},
      {"StyleSwitchEmitsNewAttributionOnce", StyleSwitchEmitsNewAttributionOnce},
      {"OverlayDataUpdateEmitsNoAttribution",
       OverlayDataUpdateEmitsNoAttribution},
  };
  // A name as argument runs only the tests whose names contain it.
  const char* only = nullptr;
  if (argc > 1) only = argv[1];
  for (const Test& test : tests) {
    if (only != nullptr && std::strstr(test.name, only) == nullptr) continue;
    int before = failures;
    @autoreleasepool {
      try {
        test.run();
      } catch (const TestStopped&) {
        std::fprintf(stderr, "%s stopped at a failed REQUIRE\n", test.name);
        // Dispose the stopped test's maps, so that their map threads don't
        // report events into the next test. Handles count up from 1, the
        // suite creates far fewer than 100000, and disposing a disposed
        // handle does nothing.
        for (int64_t handle = 1; handle < 100000; ++handle) {
          map_texture_dispose(handle);
        }
      }
    }
    std::printf("%s %s\n", failures == before ? "PASS" : "FAIL", test.name);
    std::fflush(stdout);
  }
  FinishReleases();
  if (failures > 0) {
    std::fprintf(stderr, "%d check(s) failed\n", failures);
    return 1;
  }
  std::printf("map texture tests passed\n");
  return 0;
}
