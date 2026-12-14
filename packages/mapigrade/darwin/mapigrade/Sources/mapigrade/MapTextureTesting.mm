#import "MapTextureTesting.h"

#import <IOSurface/IOSurfaceRef.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif
#include <dlfcn.h>
#include <mach/mach.h>
#include <pthread.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <map>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "core/map_texture.h"

// For tests: the IOSurfaces of released pixel buffers, to check that they are
// freed (map_texture_released_buffers_alive_for_testing).
static std::mutex gReleasedMutex;
struct ReleasedSurface {
  IOSurfaceID id;
  size_t size;
  // The surface's kReleasedKey value. A freed surface's id is reused, so the
  // id alone can find another surface.
  int64_t tag;
};
static std::vector<ReleasedSurface> gReleased;
static int64_t gNextReleasedTag = 1;
static const CFStringRef kReleasedKey = CFSTR("mapigradeReleased");

void RecordReleased(CVPixelBufferRef buffer) {
  IOSurfaceRef surface = CVPixelBufferGetIOSurface(buffer);
  if (surface == nullptr) return;
  std::lock_guard lock(gReleasedMutex);
  int64_t tag = gNextReleasedTag++;
  IOSurfaceSetValue(surface, kReleasedKey, (__bridge CFTypeRef) @(tag));
  gReleased.push_back(
      {IOSurfaceGetID(surface), IOSurfaceGetAllocSize(surface), tag});
}

static std::atomic<int64_t> gTextureReadDelayMs{0};
static std::atomic<int32_t> gTextureRegistrations{0};

void DelayTextureRead() {
  if (int64_t delay_ms = gTextureReadDelayMs; delay_ms > 0) {
    std::this_thread::sleep_for(std::chrono::milliseconds(delay_ms));
  }
}

#if TARGET_OS_OSX
void RecordRegistrations(int change) { gTextureRegistrations += change; }
#endif

extern "C" void map_texture_set_texture_read_delay_for_testing(
    int64_t delay_ms) {
  gTextureReadDelayMs = delay_ms;
}

extern "C" int32_t map_texture_texture_registrations_for_testing(void) {
  return gTextureRegistrations;
}

namespace {

// Whether `thread` is a worker thread of Grand Central Dispatch: the function
// at the base of its stack is start_wqthread. Such a thread has no name, and
// the system starts and stops it on demand. Suspends `thread` to read its
// stack, so `thread` must not be the calling thread.
bool IsDispatchWorker(thread_act_t thread) {
#if defined(__arm64__)
  if (thread_suspend(thread) != KERN_SUCCESS) return false;
  uintptr_t base_return = 0;
  arm_thread_state64_t state;
  mach_msg_type_number_t state_count = ARM_THREAD_STATE64_COUNT;
  if (thread_get_state(thread, ARM_THREAD_STATE64,
                       reinterpret_cast<thread_state_t>(&state),
                       &state_count) == KERN_SUCCESS) {
    // A worker that hasn't run yet has no frames and no return address: its
    // program counter is at start_wqthread.
    base_return = arm_thread_state64_get_lr(state);
    if (base_return == 0) base_return = arm_thread_state64_get_pc(state);
    // The system can create a worker long before it first runs; until then its
    // program counter is 0.
    if (base_return == 0) {
      thread_resume(thread);
      return true;
    }
    uintptr_t fp = arm_thread_state64_get_fp(state);
    for (int i = 0; i < 1024 && fp != 0; ++i) {
      // A frame record: the caller's frame pointer and the return address.
      uintptr_t record[2] = {};
      vm_size_t read = 0;
      if (vm_read_overwrite(mach_task_self(), fp, sizeof(record),
                            reinterpret_cast<vm_address_t>(record),
                            &read) != KERN_SUCCESS) {
        break;
      }
      if (record[1] != 0) base_return = record[1];
      if (record[0] <= fp) break;
      fp = record[0];
    }
  }
  thread_resume(thread);
  // Without the pointer authentication bits of an arm64e return address.
  void* address = reinterpret_cast<void*>(base_return & 0x0000007fffffffffULL);
  Dl_info info;
  return dladdr(address, &info) != 0 && info.dli_sname != nullptr &&
         strcmp(info.dli_sname, "start_wqthread") == 0;
#else
  return false;
#endif
}

bool HasExited(thread_act_t thread) {
  thread_basic_info_data_t info;
  mach_msg_type_number_t count = THREAD_BASIC_INFO_COUNT;
  return thread_info(thread, THREAD_BASIC_INFO,
                     reinterpret_cast<thread_info_t>(&info),
                     &count) != KERN_SUCCESS;
}

}  // namespace

// Maps have no image readers on macOS and iOS.
extern "C" int32_t map_texture_closed_windows_for_testing(int32_t) { return 0; }

extern "C" void map_texture_set_window_delay_for_testing(int64_t) {}

extern "C" int32_t map_texture_open_readers_for_testing(void) { return 0; }

extern "C" int32_t map_texture_installed_windows_for_testing(int32_t) {
  return 0;
}

extern "C" int32_t map_texture_target_replacements_for_testing(int32_t) {
  return 0;
}

extern "C" char* map_texture_process_thread_names_for_testing(void) {
  thread_act_array_t threads = nullptr;
  mach_msg_type_number_t count = 0;
  if (task_threads(mach_task_self(), &threads, &count) != KERN_SUCCESS) {
    return nullptr;
  }
  thread_act_t self = mach_thread_self();
  mach_port_deallocate(mach_task_self(), self);
  std::string names;
  bool first = true;
  for (mach_msg_type_number_t i = 0; i < count; ++i) {
    char name[64] = {};
    pthread_t thread = pthread_from_mach_thread_np(threads[i]);
    if (thread != nullptr) pthread_getname_np(thread, name, sizeof(name));
    std::string entry = name;
    if (entry.empty() && threads[i] != self && IsDispatchWorker(threads[i])) {
      entry = "(dispatch worker)";
    }
    // A thread can exit after task_threads() has listed it.
    if (!entry.empty() || !HasExited(threads[i])) {
      if (!first) names += '\n';
      first = false;
      names += entry;
    }
    mach_port_deallocate(mach_task_self(), threads[i]);
  }
  vm_deallocate(mach_task_self(), reinterpret_cast<vm_address_t>(threads),
                count * sizeof(thread_act_t));
  return strdup(names.c_str());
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
  for (const ReleasedSurface& released : gReleased) {
    // A lookup by id finds the surface only while something keeps it alive.
    IOSurfaceRef surface = IOSurfaceLookup(released.id);
    if (surface == nullptr) continue;
    NSNumber* tag = CFBridgingRelease(IOSurfaceCopyValue(surface, kReleasedKey));
    CFRelease(surface);
    if (tag.longLongValue != released.tag) continue;
    ++alive;
    bytes += static_cast<int64_t>(released.size);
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

#if TARGET_OS_OSX
extern "C" void map_texture_hide_for_testing(int32_t how) {
  NSSet<NSWindow*>* windows = MLTEngineWindows();
  if (how == 1) {
    for (NSWindow* window in windows) [window miniaturize:nil];
  } else if (how == 2) {
    [NSApp hide:nil];
  } else {
    [NSApp unhide:nil];
    for (NSWindow* window in windows) [window deminiaturize:nil];
  }
}
#else
extern "C" void map_texture_hide_for_testing(int32_t) {}
#endif

#if TARGET_OS_IOS
// The census that map_texture_background_census_for_testing arms: its delay,
// or -1 when none is armed, and its result.
static std::mutex census_mutex;
static int64_t census_delay_ms = -1;
static bool census_taken = false;
static int64_t census_shared = 0;
static int64_t census_private = 0;
static std::string census_breakdown;

// Main thread, when the application enters the background: takes the armed
// census after its delay, in a background task that keeps the application
// from being suspended before.
void MLTTakeArmedCensus() {
  int64_t delay_ms;
  {
    std::lock_guard lock(census_mutex);
    delay_ms = census_delay_ms;
    census_delay_ms = -1;
  }
  if (delay_ms < 0) return;
  UIApplication* app = [UIApplication sharedApplication];
  __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
  void (^end)(void) = ^{
    if (task == UIBackgroundTaskInvalid) return;
    [app endBackgroundTask:task];
    task = UIBackgroundTaskInvalid;
  };
  task = [app beginBackgroundTaskWithName:@"mapigrade memory census"
                        expirationHandler:end];
  dispatch_after(
      dispatch_time(DISPATCH_TIME_NOW, delay_ms * NSEC_PER_MSEC),
      dispatch_get_main_queue(), ^{
        int64_t shared = 0;
        int64_t private_bytes = 0;
        if (map_texture_memory_census_for_testing(&shared, &private_bytes) ==
            MAP_TEXTURE_OK) {
          std::lock_guard lock(census_mutex);
          census_taken = true;
          census_shared = shared;
          census_private = private_bytes;
          char* breakdown = map_texture_memory_census_breakdown_for_testing();
          census_breakdown = breakdown == nullptr ? "" : breakdown;
          free(breakdown);
        }
        end();
      });
}

extern "C" void map_texture_background_census_for_testing(int64_t delay_ms) {
  std::lock_guard lock(census_mutex);
  census_delay_ms = delay_ms < 0 ? 0 : delay_ms;
  census_taken = false;
}

extern "C" int32_t map_texture_background_census_result_for_testing(
    int64_t* out_shared, int64_t* out_private) {
  if (out_shared == nullptr || out_private == nullptr) {
    return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  }
  std::lock_guard lock(census_mutex);
  if (!census_taken) return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
  *out_shared = census_shared;
  *out_private = census_private;
  return MAP_TEXTURE_OK;
}

extern "C" char* map_texture_background_census_breakdown_for_testing(void) {
  std::lock_guard lock(census_mutex);
  if (!census_taken) return nullptr;
  return strdup(census_breakdown.c_str());
}
#else
extern "C" void map_texture_background_census_for_testing(int64_t) {}

extern "C" int32_t map_texture_background_census_result_for_testing(
    int64_t*, int64_t*) {
  return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
}

extern "C" char* map_texture_background_census_breakdown_for_testing(void) {
  return nullptr;
}
#endif
