// macOS and iOS render target. MapLibre renders on a GPU device that wraps the
// plugin's MTLDevice and command queue, into a borrowed ring of one private
// MTLTexture. Each rendered frame is copied on the GPU into one of four
// IOSurface-backed CVPixelBuffers, one per display slot, each wrapped as an
// MTLTexture made from its IOSurface. Each slot has its own registered
// FlutterTexture, and Flutter samples the IOSurface of the slot Dart displays.
// A copy-free map has no private texture: the ring is the buffers' textures,
// in slot order. No pixels pass through CPU memory.
//
// The textures are made directly from the IOSurfaces rather than through a
// CVMetalTextureCache: a cache keeps the IOSurfaces of released buffers alive
// until a flush after its maximum texture age, which kept the memory of
// replaced buffer sets alive after resizes.

#import <CoreVideo/CoreVideo.h>
#if TARGET_OS_OSX
#import <FlutterMacOS/FlutterMacOS.h>
#else
#import <Flutter/Flutter.h>
#endif
#import <Metal/Metal.h>
#include <mach/mach.h>

#import <IOSurface/IOSurfaceRef.h>

#include <array>
#include <functional>
#include <atomic>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

#include "MapTextureRegistry.h"
#include "MapTextureTesting.h"
#include "core/event_trace.h"
#include "core/map_texture.h"
#include "core/render_target.h"

using map_texture::kBufferCount;
using map_texture::MapTexture;
using map_texture::TargetSize;

// Records the buffer that Flutter gets for a slot, with the color of a pixel
// near its corner.
static void TraceBuffer(int slot, CVPixelBufferRef buffer) {
  char text[96];
  if (buffer == nullptr) {
    snprintf(text, sizeof(text), "slot %d gave Flutter no buffer", slot);
  } else {
    CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
    auto* base =
        static_cast<const uint8_t*>(CVPixelBufferGetBaseAddress(buffer));
    const uint8_t* pixel = base + 4 * CVPixelBufferGetBytesPerRow(buffer) + 16;
    snprintf(text, sizeof(text), "slot %d gave Flutter buffer %p, BGRA %d %d %d %d",
             slot, buffer, pixel[0], pixel[1], pixel[2], pixel[3]);
    CVPixelBufferUnlockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly);
  }
  map_texture::Events().Add(text);
}

// The FlutterTexture of one display slot, which Flutter's raster thread asks
// for frames.
@interface MLTFlutterTexture : NSObject <FlutterTexture>
- (instancetype)initWithOwner:(std::weak_ptr<MapTexture>)owner slot:(int)slot;
#if TARGET_OS_OSX
// A new texture of the same slot, which isn't closed.
- (MLTFlutterTexture*)openCopy;
// Stops giving frames to Flutter. Returns the run loop of the thread that read
// the texture last, or null if Flutter never read it. A read that has started
// continues on that thread.
- (CFRunLoopRef _Nullable)close CF_RETURNS_RETAINED;
#endif
@end

@implementation MLTFlutterTexture {
  std::weak_ptr<MapTexture> _owner;
  int _slot;
#if TARGET_OS_OSX
  // Protects the members below.
  std::mutex _mutex;
  bool _closed;
  CFRunLoopRef _readRunLoop;
#endif
}

- (instancetype)initWithOwner:(std::weak_ptr<MapTexture>)owner slot:(int)slot {
  self = [super init];
  if (self) {
    _owner = std::move(owner);
    _slot = slot;
  }
  return self;
}

#if TARGET_OS_OSX
- (void)dealloc {
  if (_readRunLoop != nullptr) CFRelease(_readRunLoop);
}

- (MLTFlutterTexture*)openCopy {
  return [[MLTFlutterTexture alloc] initWithOwner:_owner slot:_slot];
}

- (CFRunLoopRef _Nullable)close {
  std::lock_guard lock(_mutex);
  _closed = true;
  return std::exchange(_readRunLoop, nullptr);
}

// Returns false if the texture is closed.
- (BOOL)startRead {
  std::lock_guard lock(_mutex);
  if (_closed) return NO;
  CFRunLoopRef current = CFRunLoopGetCurrent();
  if (_readRunLoop != current) {
    if (_readRunLoop != nullptr) CFRelease(_readRunLoop);
    _readRunLoop = (CFRunLoopRef)CFRetain(current);
  }
  return YES;
}
#endif

- (CVPixelBufferRef _Nullable)copyPixelBuffer {
#if TARGET_OS_OSX
  if (![self startRead]) return nullptr;
#endif
  auto owner = _owner.lock();
  if (!owner) return nullptr;
  auto buffer = static_cast<CVPixelBufferRef>(owner->Present(_slot));
  if (map_texture::Events().enabled()) TraceBuffer(_slot, buffer);
  DelayTextureRead();
  return buffer;
}

@end

#if TARGET_OS_IOS
// A texture without frames. Destroying a texture makes Flutter flush its
// texture cache on iOS (D292).
@interface MLTEmptyTexture : NSObject <FlutterTexture>
@end

@implementation MLTEmptyTexture
- (CVPixelBufferRef _Nullable)copyPixelBuffer {
  return nullptr;
}
@end
#endif

namespace map_texture {
namespace {

void RunOnMainSync(dispatch_block_t block) {
  if ([NSThread isMainThread]) {
    block();
  } else {
    dispatch_sync(dispatch_get_main_queue(), block);
  }
}

#if TARGET_OS_IOS
// On iOS, Flutter's texture cache keeps the buffers that a texture sampled
// until a flush, and flushes only when it destroys a texture
// (flutter/flutter#197663). On macOS nothing flushes it.
// Main thread: 2 s after the last call of a burst, registers and unregisters
// an empty texture in each registry passed since the last flush, so that the
// cache releases the buffers of the textures unregistered before. A
// background task keeps the application awake until then (design D292 of the
// sleep-maps-when-hidden change).
constexpr int64_t kTextureCacheFlushDelayNs = 2'000'000'000;

void ScheduleTextureCacheFlush(NSObject<FlutterTextureRegistry>* registry) {
  static NSHashTable* registries = [NSHashTable weakObjectsHashTable];
  static uint64_t generation = 0;
  [registries addObject:registry];
  uint64_t scheduled = ++generation;
  static UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
  UIApplication* app = [UIApplication sharedApplication];
  void (^end_task)(void) = ^{
    if (task == UIBackgroundTaskInvalid) return;
    [app endBackgroundTask:task];
    task = UIBackgroundTaskInvalid;
  };
  if (task == UIBackgroundTaskInvalid) {
    task = [app beginBackgroundTaskWithName:@"mapigrade texture cache flush"
                          expirationHandler:end_task];
  }
  dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW, kTextureCacheFlushDelayNs),
      dispatch_get_main_queue(), ^{
        if (scheduled != generation) return;
        for (NSObject<FlutterTextureRegistry>* pending in registries
                 .allObjects) {
          int64_t texture_id =
              [pending registerTexture:[[MLTEmptyTexture alloc] init]];
          [pending unregisterTexture:texture_id];
        }
        [registries removeAllObjects];
        end_task();
      });
}
#endif

struct BufferSet {
  std::array<CVPixelBufferRef, kBufferCount> pixel_buffers{};
  // Textures made from the pixel buffers' IOSurfaces: the copy destinations,
  // or for a copy-free map, the render targets.
  std::array<id<MTLTexture>, kBufferCount> textures{};
  // The texture MapLibre renders into; nil for a copy-free map.
  id<MTLTexture> render_texture = nil;
  TargetSize size{};

  bool empty() const { return pixel_buffers[0] == nullptr; }

  void Release() {
    render_texture = nil;
    for (int i = 0; i < kBufferCount; ++i) {
      textures[i] = nil;
      if (pixel_buffers[i] != nullptr) {
        RecordReleased(pixel_buffers[i]);
        CVPixelBufferRelease(pixel_buffers[i]);
      }
      pixel_buffers[i] = nullptr;
    }
  }
};

struct SlotTextures {
  std::array<MLTFlutterTexture*, kBufferCount> textures{};
  std::array<int64_t, kBufferCount> ids{};
};

// Textures and their ids, in the same order.
struct Registrations {
  std::vector<MLTFlutterTexture*> textures;
  std::vector<int64_t> ids;
};

#if TARGET_OS_OSX
// Closes the textures, and unregisters each on the main thread once the reads
// of it that had started have finished: Flutter's unregisterTexture: frees
// what its raster thread still reads (flutter/flutter#195730). Flutter runs
// its raster tasks from a timer of the thread's run loop, so a block of that
// run loop can't run during a read (design D528 of the
// fix-macos-texture-unregister-crash change). The block retains the textures,
// so that no new texture gets the address of one, which is its id, before it
// is unregistered.
void UnregisterAfterReads(NSObject<FlutterTextureRegistry>* registry,
                          const Registrations& registrations) {
  std::map<CFRunLoopRef, Registrations> by_run_loop;
  for (size_t i = 0; i < registrations.textures.size(); ++i) {
    CFRunLoopRef run_loop = [registrations.textures[i] close];
    auto [entry, added] = by_run_loop.try_emplace(run_loop);
    if (!added && run_loop != nullptr) CFRelease(run_loop);
    entry->second.textures.push_back(registrations.textures[i]);
    entry->second.ids.push_back(registrations.ids[i]);
  }
  for (const auto& entry : by_run_loop) {
    CFRunLoopRef run_loop = entry.first;
    Registrations closed = entry.second;
    dispatch_block_t unregister = ^{
      for (int64_t texture_id : closed.ids) {
        [registry unregisterTexture:texture_id];
      }
      RecordRegistrations(-static_cast<int>(closed.ids.size()));
    };
    if (run_loop == nullptr) {
      RunOnMainSync(unregister);
      continue;
    }
    CFRunLoopPerformBlock(run_loop, kCFRunLoopDefaultMode, ^{
      dispatch_async(dispatch_get_main_queue(), unregister);
    });
    CFRunLoopWakeUp(run_loop);
    CFRelease(run_loop);
  }
}
#endif

class MetalRenderTarget : public BufferRenderTarget {
 public:
  MetalRenderTarget(id<MTLDevice> device,
                    NSObject<FlutterTextureRegistry>* registry,
                    SlotTextures slots, bool renders_into_buffers)
      : renders_into_buffers_(renders_into_buffers),
        device_(device),
        queue_([device newCommandQueue]),
        registry_(registry),
        slots_(slots) {}

  ~MetalRenderTarget() override {
    current_.Release();
    prepared_.Release();
    if (fallback_ != nullptr) CVPixelBufferRelease(fallback_);
    ReleaseDevice();
  }

  int slot_count() const override { return kBufferCount; }

  int64_t texture_id(int slot) const override {
    std::lock_guard lock(slots_mutex_);
    return slots_.ids[slot];
  }

  bool PrepareBuffers(const TargetSize& size) override {
    prepared_.Release();
    NSDictionary* attributes = @{
      (id)kCVPixelBufferIOSurfacePropertiesKey : @{},
      (id)kCVPixelBufferMetalCompatibilityKey : @YES,
    };
    MTLTextureDescriptor* buffer_descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                     width:size.physical_width
                                    height:size.physical_height
                                 mipmapped:NO];
    buffer_descriptor.usage =
        MTLTextureUsageShaderRead | MTLTextureUsageRenderTarget;
    for (int i = 0; i < kBufferCount; ++i) {
      CVReturn result = CVPixelBufferCreate(
          kCFAllocatorDefault, size.physical_width, size.physical_height,
          kCVPixelFormatType_32BGRA, (__bridge CFDictionaryRef)attributes,
          &prepared_.pixel_buffers[i]);
      if (result != kCVReturnSuccess) {
        prepared_.Release();
        return false;
      }
      prepared_.textures[i] = [device_
          newTextureWithDescriptor:buffer_descriptor
                         iosurface:CVPixelBufferGetIOSurface(
                                       prepared_.pixel_buffers[i])
                             plane:0];
      if (prepared_.textures[i] == nil) {
        prepared_.Release();
        return false;
      }
    }
    prepared_.size = size;
    // Rendering directly into the buffers needs no separate render texture.
    if (renders_into_buffers_) return true;
    MTLTextureDescriptor* descriptor = [MTLTextureDescriptor
        texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                     width:size.physical_width
                                    height:size.physical_height
                                 mipmapped:NO];
    descriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    descriptor.storageMode = MTLStorageModePrivate;
    prepared_.render_texture = [device_ newTextureWithDescriptor:descriptor];
    if (prepared_.render_texture == nil) {
      prepared_.Release();
      return false;
    }
    return true;
  }

  // Without a chosen slot in the outgoing set, the fallback from before
  // stays: it is still the frame Dart displays.
  void SwapBuffersLocked(int chosen) override {
    if (chosen >= 0 && !current_.empty()) {
      KeepAsFallback(current_.pixel_buffers[chosen]);
    }
    current_.Release();
    current_ = prepared_;
    prepared_ = BufferSet{};
  }

  void* CopyBufferLocked(int index) override {
    if (index >= 0 && !current_.empty()) {
      return CVPixelBufferRetain(current_.pixel_buffers[index]);
    }
    if (fallback_ != nullptr) return CVPixelBufferRetain(fallback_);
    return nullptr;
  }

  void ReleaseFallbackLocked() override { KeepAsFallback(nullptr); }

  // A copy-free map's ring holds the current set's buffers in slot order, so
  // ring slot n is display slot n. Otherwise the ring is the one render
  // texture.
  mln_status Attach(mln_map map, const TargetSize& size,
                    const mln_render_attach_options& options,
                    const AsyncCall& call) override {
    if (gpu_device_ == MLN_HANDLE_NULL) {
      mln_gpu_device_descriptor device{};
      device.size = sizeof(device);
      device.kind = MLN_GPU_DEVICE_KIND_METAL;
      device.data.metal.device = (__bridge void*)device_;
      device.data.metal.command_queue = (__bridge void*)queue_;
      mln_status status =
          mln_gpu_device_wrap(&device, &gpu_device_, call.diagnostic);
      if (status != MLN_STATUS_OK) return status;
    }
    Ring ring{};
    mln_render_target target = Target(size, &ring);
    return mln_map_attach_target(map, &target, gpu_device_, &options,
                                 call.completion, call.diagnostic);
  }

  // The replacement completes with the sync to wait for before the textures
  // that the new ring doesn't have are reused. The textures aren't reused,
  // and each frame's producer sync is MLN_GPU_SYNC_CPU_COMPLETE.
  mln_status SetTarget(mln_map map, const TargetSize& size,
                       const AsyncCall& call) override {
    Ring ring{};
    mln_render_target target = Target(size, &ring);
    return mln_map_set_target(map, &target, call.completion, call.diagnostic);
  }

  void ReleaseDevice() override {
    if (gpu_device_ == MLN_HANDLE_NULL) return;
    mln_handle_dispose(gpu_device_, nullptr);
    gpu_device_ = MLN_HANDLE_NULL;
  }

  bool RendersIntoBuffers() const override { return renders_into_buffers_; }

  int FrameSlot(mln_acquired_frame frame, bool* out_current) override {
    mln_acquired_frame_texture texture{};
    texture.size = sizeof(texture);
    mln_acquired_frame_info info{};
    info.size = sizeof(info);
    if (mln_acquired_frame_get_texture(frame,
                                       MLN_ACQUIRED_FRAME_TEXTURE_KIND_METAL,
                                       &texture, nullptr) != MLN_STATUS_OK ||
        mln_acquired_frame_get_info(frame, &info, nullptr) != MLN_STATUS_OK ||
        info.slot >= kBufferCount) {
      return -1;
    }
    *out_current =
        texture.data.metal.texture ==
        (__bridge void*)current_.textures[info.slot];
    return static_cast<int>(info.slot);
  }

  bool CopyToBuffer(int index) override {
    id<MTLCommandBuffer> commands = [queue_ commandBuffer];
    id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
    [blit copyFromTexture:current_.render_texture
                toTexture:current_.textures[index]];
    [blit endEncoding];
    [commands commit];
    // The frame's producer sync has been waited for, so this wait covers the
    // copy only.
    [commands waitUntilCompleted];
    return commands.status == MTLCommandBufferStatusCompleted;
  }

  // Dart chooses the slot on the platform thread, which is the main thread, so
  // the texture is marked before the raster thread composites the Flutter frame
  // that displays it. The engine asserts the platform thread, so a call from
  // another thread is dispatched to it.
  void FrameAvailable(int slot) override {
    int64_t texture_id = this->texture_id(slot);
    if ([NSThread isMainThread]) {
      [registry_ textureFrameAvailable:texture_id];
      return;
    }
    if (!logged_select_off_main_.exchange(true)) {
      NSLog(@"mapigrade: map_texture_select called off the main "
            @"thread; the slot's texture is marked available asynchronously");
    }
    NSObject<FlutterTextureRegistry>* registry = registry_;
    dispatch_async(dispatch_get_main_queue(), ^{
      [registry textureFrameAvailable:texture_id];
    });
  }

  void FrameAvailable() override {
    // Map thread; the engine asserts the platform thread.
    NSObject<FlutterTextureRegistry>* registry = registry_;
    std::vector<int64_t> ids = RegisteredIds();
    if (ids.empty()) return;
    dispatch_async(dispatch_get_main_queue(), ^{
      for (int64_t texture_id : ids) {
        [registry textureFrameAvailable:texture_id];
      }
    });
  }

  void ReleaseBuffersLocked(bool keep_displayed, int chosen) override {
    if (keep_displayed && chosen >= 0 && !current_.empty()) {
      KeepAsFallback(current_.pixel_buffers[chosen]);
    } else if (!keep_displayed) {
      KeepAsFallback(nullptr);
    }
    current_.Release();
    prepared_.Release();
    ReleaseDevice();
  }

  void Unregister() override {
#if TARGET_OS_OSX
    UnregisterAfterReads(registry_, TakeRegistrations(-1));
#else
    NSObject<FlutterTextureRegistry>* registry = registry_;
    std::vector<int64_t> ids = TakeRegisteredIds(-1);
    if (ids.empty()) return;
    RunOnMainSync(^{
      for (int64_t texture_id : ids) {
        [registry unregisterTexture:texture_id];
      }
    });
#endif
  }

  // Flutter keeps the last buffer that each registered texture sampled, so
  // a sleeping map unregisters its textures, and registers them again with
  // new ids when it wakes (design D291 of the sleep-maps-when-hidden change).
  // A map that keeps its displayed frame keeps that slot's texture
  // registered, so that Flutter keeps displaying it (design D298 of the
  // light-sleep-when-covered change).
  void WillSleep(map_texture::SleepKind kind, int displayed_slot) override {
    int keep = kind == map_texture::SleepKind::kKeepDisplayed ? displayed_slot
                                                              : -1;
#if TARGET_OS_OSX
    UnregisterAfterReads(registry_, TakeRegistrations(keep));
#else
    std::vector<int64_t> ids = TakeRegisteredIds(keep);
    if (ids.empty()) return;
    for (int64_t texture_id : ids) {
      [registry_ unregisterTexture:texture_id];
    }
    ScheduleTextureCacheFlush(registry_);
#endif
  }

  void WillWake() override {
    SlotTextures slots;
    std::array<bool, kBufferCount> registered;
    {
      std::lock_guard lock(slots_mutex_);
      slots = slots_;
      registered = registered_;
    }
    for (int slot = 0; slot < kBufferCount; ++slot) {
      if (registered[slot]) continue;
#if TARGET_OS_OSX
      // The texture from before the sleep is closed, and can still be
      // registered.
      slots.textures[slot] = [slots.textures[slot] openCopy];
#endif
      slots.ids[slot] = [registry_ registerTexture:slots.textures[slot]];
#if TARGET_OS_OSX
      RecordRegistrations(1);
#endif
    }
    std::lock_guard lock(slots_mutex_);
    slots_ = slots;
    registered_.fill(true);
  }

 private:
  using Ring = std::array<void*, kBufferCount>;

  std::vector<int64_t> RegisteredIds() const {
    std::lock_guard lock(slots_mutex_);
    std::vector<int64_t> ids;
    for (int slot = 0; slot < kBufferCount; ++slot) {
      if (registered_[slot]) ids.push_back(slots_.ids[slot]);
    }
    return ids;
  }

  // Marks every registered slot except `keep` unregistered, and returns their
  // registrations.
  Registrations TakeRegistrations(int keep) {
    std::lock_guard lock(slots_mutex_);
    Registrations registrations;
    for (int slot = 0; slot < kBufferCount; ++slot) {
      if (!registered_[slot] || slot == keep) continue;
      registered_[slot] = false;
      registrations.textures.push_back(slots_.textures[slot]);
      registrations.ids.push_back(slots_.ids[slot]);
    }
    return registrations;
  }

#if TARGET_OS_IOS
  std::vector<int64_t> TakeRegisteredIds(int keep) {
    return TakeRegistrations(keep).ids;
  }
#endif

  // The target of the current set's ring. `ring` stores its entries, which
  // the target points to; the call copies them.
  mln_render_target Target(const TargetSize& size, Ring* ring) {
    mln_render_target target{};
    target.size = sizeof(target);
    target.kind = MLN_RENDER_TARGET_KIND_METAL_BORROWED_TEXTURES;
    mln_metal_borrowed_textures_target& textures =
        target.data.metal_borrowed_textures;
    textures.logical_size = size.logical_size();
    textures.physical_width = size.physical_width;
    textures.physical_height = size.physical_height;
    if (renders_into_buffers_) {
      for (int i = 0; i < kBufferCount; ++i) {
        (*ring)[i] = (__bridge void*)current_.textures[i];
      }
      textures.texture_count = kBufferCount;
    } else {
      (*ring)[0] = (__bridge void*)current_.render_texture;
      textures.texture_count = 1;
    }
    textures.textures = ring->data();
    return target;
  }

  // Replaces the fallback with `buffer`, which it retains; nullptr leaves none.
  void KeepAsFallback(CVPixelBufferRef buffer) {
    if (fallback_ != nullptr) CVPixelBufferRelease(fallback_);
    fallback_ = buffer == nullptr ? nullptr : CVPixelBufferRetain(buffer);
  }

  const bool renders_into_buffers_;
  id<MTLDevice> device_;
  id<MTLCommandQueue> queue_;
  // Wraps device_ and queue_; made at the first attachment and after
  // ReleaseDevice().
  mln_gpu_device gpu_device_ = MLN_HANDLE_NULL;
  NSObject<FlutterTextureRegistry>* registry_;
  // The slots' textures and their ids, which the platform thread replaces at
  // a wake, and whether each is registered. The map thread reads them.
  mutable std::mutex slots_mutex_;
  SlotTextures slots_;
  std::array<bool, kBufferCount> registered_ = {true, true, true, true};
  std::atomic<bool> logged_select_off_main_{false};

  BufferSet current_;
  BufferSet prepared_;
  // The frame of the slot Dart chose last before the last resize or a sleep
  // that keeps the displayed frame, shown until Dart chooses a frame of the
  // current set.
  CVPixelBufferRef fallback_ = nullptr;
};

}  // namespace

std::unique_ptr<RenderTarget> CreatePlatformRenderTarget(
    std::weak_ptr<MapTexture> owner, bool copy_free, int64_t engine,
    std::string* out_error) {
  NSObject<FlutterTextureRegistry>* registry =
      MLTTextureRegistryForEngine(engine);
  if (registry == nil) {
    *out_error = kEngineDetachedError;
    return nullptr;
  }
  id<MTLDevice> device = MTLCreateSystemDefaultDevice();
  if (device == nil) return nullptr;
  __block SlotTextures slots;
  for (int slot = 0; slot < kBufferCount; ++slot) {
    slots.textures[slot] = [[MLTFlutterTexture alloc] initWithOwner:owner
                                                                slot:slot];
  }
  RunOnMainSync(^{
    for (int slot = 0; slot < kBufferCount; ++slot) {
      slots.ids[slot] = [registry registerTexture:slots.textures[slot]];
    }
#if TARGET_OS_OSX
    RecordRegistrations(kBufferCount);
#endif
  });
  return std::make_unique<MetalRenderTarget>(device, registry, slots,
                                             copy_free);
}

// The map thread is a std::thread with no autorelease pool, so objects
// autoreleased there, such as each frame's command buffer and with it the
// buffer it copied into, would stay alive until the thread exits at dispose.
void RunInPlatformScope(const std::function<void()>& work) {
  @autoreleasepool {
    work();
  }
}

void PostToPlatformThread(std::function<void()> task) {
  auto shared = std::make_shared<std::function<void()>>(std::move(task));
  dispatch_async(dispatch_get_main_queue(), ^{
    (*shared)();
  });
}

std::string PlatformCachePath() {
  NSURL* caches = [[NSFileManager defaultManager]
      URLsForDirectory:NSCachesDirectory
             inDomains:NSUserDomainMask]
      .firstObject;
  if (caches == nil) return {};
  NSURL* directory =
      [caches URLByAppendingPathComponent:@"mapigrade"
                              isDirectory:YES];
  [[NSFileManager defaultManager] createDirectoryAtURL:directory
                           withIntermediateDirectories:YES
                                            attributes:nil
                                                 error:nil];
  return [directory URLByAppendingPathComponent:@"cache.db"].path.UTF8String;
}

// App.framework's resourcePath is its root on iOS and Resources/ on macOS.
std::string PlatformAssetPath() {
  NSBundle* main = [NSBundle mainBundle];
  NSString* framework =
      [main.privateFrameworksPath stringByAppendingPathComponent:@"App.framework"];
  NSBundle* app = [NSBundle bundleWithPath:framework];
  if (app == nil || app.resourcePath == nil) return {};
  return [app.resourcePath stringByAppendingPathComponent:@"flutter_assets"]
      .UTF8String;
}

}  // namespace map_texture

extern "C" int32_t map_texture_process_thread_count(void) {
  thread_act_array_t threads = nullptr;
  mach_msg_type_number_t count = 0;
  if (task_threads(mach_task_self(), &threads, &count) != KERN_SUCCESS) {
    return -1;
  }
  for (mach_msg_type_number_t i = 0; i < count; ++i) {
    mach_port_deallocate(mach_task_self(), threads[i]);
  }
  vm_deallocate(mach_task_self(), reinterpret_cast<vm_address_t>(threads),
                count * sizeof(thread_act_t));
  return static_cast<int32_t>(count);
}

extern "C" int32_t map_texture_thermal_state(void) {
  return static_cast<int32_t>([NSProcessInfo processInfo].thermalState);
}

extern "C" int64_t map_texture_memory_footprint(void) {
  task_vm_info_data_t info{};
  mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
  if (task_info(mach_task_self(), TASK_VM_INFO,
                reinterpret_cast<task_info_t>(&info), &count) != KERN_SUCCESS) {
    return -1;
  }
  return static_cast<int64_t>(info.phys_footprint);
}
