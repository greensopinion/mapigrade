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
#include <pthread.h>

#import <IOSurface/IOSurfaceRef.h>

#include <array>
#include <algorithm>
#include <functional>
#include <map>
#include <atomic>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <vector>

#include "MapTextureRegistry.h"
#include "core/map_texture.h"
#include "core/render_target.h"

using map_texture::kBufferCount;
using map_texture::MapTexture;
using map_texture::TargetSize;

// The FlutterTexture of one display slot, which Flutter's raster thread asks
// for frames.
@interface MLTFlutterTexture : NSObject <FlutterTexture>
- (instancetype)initWithOwner:(std::weak_ptr<MapTexture>)owner slot:(int)slot;
@end

@implementation MLTFlutterTexture {
  std::weak_ptr<MapTexture> _owner;
  int _slot;
}

- (instancetype)initWithOwner:(std::weak_ptr<MapTexture>)owner slot:(int)slot {
  self = [super init];
  if (self) {
    _owner = std::move(owner);
    _slot = slot;
  }
  return self;
}

- (CVPixelBufferRef _Nullable)copyPixelBuffer {
  auto owner = _owner.lock();
  if (!owner) return nullptr;
  return static_cast<CVPixelBufferRef>(owner->Present(_slot));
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

// For tests: the IOSurfaces of released pixel buffers, to check that they are
// freed (map_texture_released_buffers_alive_for_testing).
static std::mutex gReleasedMutex;
static std::vector<std::pair<IOSurfaceID, size_t>> gReleased;

static void RecordReleased(CVPixelBufferRef buffer) {
  IOSurfaceRef surface = CVPixelBufferGetIOSurface(buffer);
  if (surface == nullptr) return;
  std::lock_guard lock(gReleasedMutex);
  gReleased.emplace_back(IOSurfaceGetID(surface),
                         IOSurfaceGetAllocSize(surface));
}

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
    if (gpu_device_ != MLN_HANDLE_NULL) mln_gpu_device_release(gpu_device_);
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
      if (fallback_ != nullptr) CVPixelBufferRelease(fallback_);
      fallback_ = CVPixelBufferRetain(current_.pixel_buffers[chosen]);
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

  void ReleaseFallbackLocked() override {
    if (fallback_ != nullptr) {
      CVPixelBufferRelease(fallback_);
      fallback_ = nullptr;
    }
  }

  // A copy-free map's ring holds the current set's buffers in slot order, so
  // ring slot n is display slot n. Otherwise the ring is the one render
  // texture.
  mln_status Attach(mln_map map, const TargetSize& size,
                    const mln_render_session_attach_options& options,
                    mln_render_session* out_session,
                    const AsyncCall& call) override {
    if (gpu_device_ == MLN_HANDLE_NULL) {
      mln_metal_device_descriptor device{};
      device.size = sizeof(device);
      device.device = (__bridge void*)device_;
      device.command_queue = (__bridge void*)queue_;
      mln_status status =
          mln_gpu_device_wrap_metal(&device, &gpu_device_, call.diagnostic);
      if (status != MLN_STATUS_OK) return status;
    }
    Ring ring{};
    mln_render_target target = Target(size, &ring);
    return mln_map_attach(map, &target, gpu_device_, &options, out_session,
                          call.completion, call.diagnostic);
  }

  // The replacement completes with the sync to wait for before the textures
  // that the new ring doesn't have are reused. The textures aren't reused,
  // and each frame's producer sync is MLN_GPU_SYNC_CPU_COMPLETE.
  mln_status SetTarget(mln_render_session session, const TargetSize& size,
                       const AsyncCall& call) override {
    Ring ring{};
    mln_render_target target = Target(size, &ring);
    return mln_render_session_set_target(session, &target, call.completion,
                                         call.diagnostic);
  }

  bool RendersIntoBuffers() const override { return renders_into_buffers_; }

  int FrameSlot(mln_acquired_frame frame, bool* out_current) override {
    mln_metal_texture_frame metal{};
    metal.size = sizeof(metal);
    if (mln_acquired_frame_get_metal_texture(frame, &metal, nullptr) !=
            MLN_STATUS_OK ||
        metal.slot >= kBufferCount) {
      return -1;
    }
    *out_current =
        metal.texture == (__bridge void*)current_.textures[metal.slot];
    return static_cast<int>(metal.slot);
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
      if (fallback_ != nullptr) CVPixelBufferRelease(fallback_);
      fallback_ = CVPixelBufferRetain(current_.pixel_buffers[chosen]);
    } else if (!keep_displayed && fallback_ != nullptr) {
      CVPixelBufferRelease(fallback_);
      fallback_ = nullptr;
    }
    current_.Release();
    prepared_.Release();
    if (gpu_device_ != MLN_HANDLE_NULL) mln_gpu_device_release(gpu_device_);
    gpu_device_ = MLN_HANDLE_NULL;
  }

  void Unregister() override {
    NSObject<FlutterTextureRegistry>* registry = registry_;
    std::vector<int64_t> ids = TakeRegisteredIds(-1);
    if (ids.empty()) return;
    RunOnMainSync(^{
      for (int64_t texture_id : ids) {
        [registry unregisterTexture:texture_id];
      }
    });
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
    std::vector<int64_t> ids = TakeRegisteredIds(keep);
    if (ids.empty()) return;
    for (int64_t texture_id : ids) {
      [registry_ unregisterTexture:texture_id];
    }
#if TARGET_OS_IOS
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
      slots.ids[slot] = [registry_ registerTexture:slots.textures[slot]];
    }
    std::lock_guard lock(slots_mutex_);
    slots_ = slots;
    registered_.fill(true);
  }

 private:
  using Ring = std::array<mln_metal_borrowed_texture, kBufferCount>;

  std::vector<int64_t> RegisteredIds() const {
    std::lock_guard lock(slots_mutex_);
    std::vector<int64_t> ids;
    for (int slot = 0; slot < kBufferCount; ++slot) {
      if (registered_[slot]) ids.push_back(slots_.ids[slot]);
    }
    return ids;
  }

  // Marks every registered slot except `keep` unregistered, and returns their
  // ids.
  std::vector<int64_t> TakeRegisteredIds(int keep) {
    std::lock_guard lock(slots_mutex_);
    std::vector<int64_t> ids;
    for (int slot = 0; slot < kBufferCount; ++slot) {
      if (!registered_[slot] || slot == keep) continue;
      registered_[slot] = false;
      ids.push_back(slots_.ids[slot]);
    }
    return ids;
  }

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
        (*ring)[i].texture = (__bridge void*)current_.textures[i];
      }
      textures.texture_count = kBufferCount;
    } else {
      (*ring)[0].texture = (__bridge void*)current_.render_texture;
      textures.texture_count = 1;
    }
    textures.textures = ring->data();
    return target;
  }

  const bool renders_into_buffers_;
  id<MTLDevice> device_;
  id<MTLCommandQueue> queue_;
  // Wraps device_ and queue_; made at the first attachment.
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

extern "C" char* map_texture_process_thread_names_for_testing(void) {
  thread_act_array_t threads = nullptr;
  mach_msg_type_number_t count = 0;
  if (task_threads(mach_task_self(), &threads, &count) != KERN_SUCCESS) {
    return nullptr;
  }
  std::string names;
  for (mach_msg_type_number_t i = 0; i < count; ++i) {
    char name[64] = {};
    pthread_t thread = pthread_from_mach_thread_np(threads[i]);
    if (thread != nullptr) pthread_getname_np(thread, name, sizeof(name));
    names += name;
    if (i + 1 < count) names += '\n';
    mach_port_deallocate(mach_task_self(), threads[i]);
  }
  vm_deallocate(mach_task_self(), reinterpret_cast<vm_address_t>(threads),
                count * sizeof(thread_act_t));
  return strdup(names.c_str());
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

namespace {

struct CensusPages {
  int64_t shared = 0;
  int64_t private_pages = 0;
};

// Counts as vm_map_freeze does (design D295 of the sleep-maps-when-hidden
// change): each VM object once, its dirty pages as the pages dirtied plus the
// compressed ones, shared when the object has more than one reference or is
// mapped shared, and without purgeable volatile or empty objects. Adds the
// pages of each region to the entry of its tag in `by_tag`.
CensusPages TakeCensus(std::map<uint32_t, CensusPages>* by_tag) {
  task_t task = mach_task_self();
  std::set<uint32_t> seen;
  CensusPages total;
  vm_address_t address = 0;
  natural_t depth = 0;
  while (true) {
    vm_size_t size = 0;
    vm_region_submap_info_data_64_t info{};
    mach_msg_type_number_t count = VM_REGION_SUBMAP_INFO_COUNT_64;
    if (vm_region_recurse_64(task, &address, &size, &depth,
                             reinterpret_cast<vm_region_recurse_info_t>(&info),
                             &count) != KERN_SUCCESS) {
      break;
    }
    if (info.is_submap) {
      ++depth;
      continue;
    }
    int64_t dirty = static_cast<int64_t>(info.pages_dirtied) +
                    static_cast<int64_t>(info.pages_swapped_out);
    bool counted = dirty > 0 && info.share_mode != SM_EMPTY &&
                   info.object_id != 0 && seen.insert(info.object_id).second;
    if (counted) {
      // Fails for an object that isn't purgeable.
      int state = 0;
      if (vm_purgable_control(task, address, VM_PURGABLE_GET_STATE, &state) ==
              KERN_SUCCESS &&
          (state & VM_PURGABLE_STATE_MASK) != VM_PURGABLE_NONVOLATILE) {
        counted = false;
      }
    }
    if (counted) {
      bool shared = info.ref_count > 1 || info.share_mode == SM_SHARED ||
                    info.share_mode == SM_TRUESHARED ||
                    info.share_mode == SM_SHARED_ALIASED;
      (shared ? total.shared : total.private_pages) += dirty;
      CensusPages& tag = (*by_tag)[info.user_tag];
      (shared ? tag.shared : tag.private_pages) += dirty;
    }
    address += size;
  }
  return total;
}

}  // namespace

extern "C" int32_t map_texture_memory_census_for_testing(int64_t* out_shared,
                                                         int64_t* out_private) {
  if (out_shared == nullptr || out_private == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  std::map<uint32_t, CensusPages> by_tag;
  CensusPages total = TakeCensus(&by_tag);
  *out_shared = total.shared * static_cast<int64_t>(vm_kernel_page_size);
  *out_private = total.private_pages * static_cast<int64_t>(vm_kernel_page_size);
  return MAP_TEXTURE_OK;
}

extern "C" char* map_texture_memory_census_breakdown_for_testing(void) {
  std::map<uint32_t, CensusPages> by_tag;
  TakeCensus(&by_tag);
  std::vector<std::pair<uint32_t, CensusPages>> tags(by_tag.begin(),
                                                     by_tag.end());
  std::sort(tags.begin(), tags.end(), [](const auto& a, const auto& b) {
    return a.second.shared > b.second.shared;
  });
  auto page = static_cast<int64_t>(vm_kernel_page_size);
  std::string lines;
  for (const auto& [tag, pages] : tags) {
    lines += std::to_string(tag) + " " + std::to_string(pages.shared * page) +
             " " + std::to_string(pages.private_pages * page) + "\n";
  }
  return strdup(lines.c_str());
}

extern "C" int32_t map_texture_released_buffers_alive_for_testing(
    int64_t* out_bytes) {
  std::lock_guard lock(gReleasedMutex);
  int32_t alive = 0;
  int64_t bytes = 0;
  for (auto [id, size] : gReleased) {
    // A lookup by id finds the surface only while something keeps it alive.
    // The ids of freed surfaces can be reused, so tests reset the list first.
    IOSurfaceRef surface = IOSurfaceLookup(id);
    if (surface == nullptr) continue;
    CFRelease(surface);
    ++alive;
    bytes += static_cast<int64_t>(size);
  }
  if (out_bytes != nullptr) *out_bytes = bytes;
  return alive;
}

extern "C" int32_t map_texture_released_buffers_for_testing(int32_t reset) {
  std::lock_guard lock(gReleasedMutex);
  auto count = static_cast<int32_t>(gReleased.size());
  if (reset != 0) gReleased.clear();
  return count;
}

