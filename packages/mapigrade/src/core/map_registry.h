// The live maps by handle, and the pause and sleep that apply to them (design
// D318 of the extract-core-units change).
#pragma once

#include <cstdint>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <unordered_map>
#include <utility>
#include <vector>

#include "render_gate.h"

namespace map_texture {

// How a map sleeps: every map sleeps while all maps or its engine's maps
// sleep (design D290 of the sleep-maps-when-hidden change), and otherwise a
// map that Dart reports hidden keeps the frame that Dart displays (design
// D297 of the light-sleep-when-covered change).
inline SleepKind SleepKindOf(bool all_asleep, bool engine_asleep, bool hidden) {
  if (all_asleep || engine_asleep) return SleepKind::kKeepNothing;
  if (hidden) return SleepKind::kKeepDisplayed;
  return SleepKind::kAwake;
}

// The live maps by handle. A disposed handle is removed, so later calls with
// it find nothing. `Map` has engine(), SetPaused(bool), SetSleep(SleepKind)
// and ReduceMemoryUse().
//
// One mutex guards the state. SetPaused() and ReduceMemoryUse() are called
// under it, and SetSleep() under it only when a map is added; elsewhere
// SetSleep() is called outside it, because a target's WillSleep() can wait for
// the map thread.
template <typename Map>
class MapRegistry {
 public:
  struct Reservation {
    int64_t handle = 0;
    // The maximum size in bytes of the tile cache of the new map, if Dart set
    // one.
    std::optional<uint64_t> cache_size;
  };

  // The handle and cache size of a map about to be created.
  Reservation Reserve() {
    std::lock_guard lock(mutex_);
    Reservation reservation;
    reservation.handle = next_handle_++;
    if (maximum_cache_size_ >= 0) reservation.cache_size = maximum_cache_size_;
    return reservation;
  }

  // Adds the map created with the handle of Reserve().
  void Add(int64_t handle, std::shared_ptr<Map> map) {
    std::lock_guard lock(mutex_);
    // The map can't have rendered yet: its render session is attached by the
    // first resize, which needs the handle returned to Dart.
    if (all_paused_) map->SetPaused(true);
    map->SetSleep(SleepKindLocked(handle, map->engine()));
    maps_[handle] = std::move(map);
  }

  std::shared_ptr<Map> Find(int64_t handle) {
    std::lock_guard lock(mutex_);
    auto it = maps_.find(handle);
    return it == maps_.end() ? nullptr : it->second;
  }

  // Removes the map, which the caller disposes outside the lock; nullptr if
  // there is none.
  std::shared_ptr<Map> Remove(int64_t handle) {
    std::lock_guard lock(mutex_);
    auto it = maps_.find(handle);
    if (it == maps_.end()) return nullptr;
    std::shared_ptr<Map> map = std::move(it->second);
    maps_.erase(it);
    hidden_.erase(handle);
    return map;
  }

  // Removes the maps of `engine` and its sleep, and returns the maps, which
  // the caller disposes outside the lock.
  std::vector<std::shared_ptr<Map>> RemoveEngine(int64_t engine) {
    std::vector<std::shared_ptr<Map>> maps;
    std::lock_guard lock(mutex_);
    asleep_engines_.erase(engine);
    for (auto it = maps_.begin(); it != maps_.end();) {
      if (it->second->engine() == engine) {
        hidden_.erase(it->first);
        maps.push_back(std::move(it->second));
        it = maps_.erase(it);
      } else {
        ++it;
      }
    }
    return maps;
  }

  // For maps created next.
  void SetMaximumCacheSize(int64_t bytes) {
    std::lock_guard lock(mutex_);
    maximum_cache_size_ = bytes;
  }

  void SetAllPaused(bool paused) {
    std::lock_guard lock(mutex_);
    all_paused_ = paused;
    for (auto& [handle, map] : maps_) map->SetPaused(paused);
  }

  void SetAllAsleep(bool asleep) {
    {
      std::lock_guard lock(mutex_);
      all_asleep_ = asleep;
    }
    ApplySleepStates();
  }

  void SetEngineAsleep(int64_t engine, bool asleep) {
    {
      std::lock_guard lock(mutex_);
      if (asleep) {
        asleep_engines_.insert(engine);
      } else {
        asleep_engines_.erase(engine);
      }
    }
    ApplySleepStates();
  }

  // Returns false if there is no map `handle`.
  bool SetHidden(int64_t handle, bool hidden) {
    auto [map, kind] = RecordHidden(handle, hidden);
    if (!map) return false;
    map->SetSleep(kind);
    return true;
  }

  void ReduceAllMemoryUse() {
    std::lock_guard lock(mutex_);
    for (auto& [handle, map] : maps_) map->ReduceMemoryUse();
  }

 private:
  SleepKind SleepKindLocked(int64_t handle, int64_t engine) const {
    return SleepKindOf(all_asleep_, asleep_engines_.count(engine) > 0,
                       hidden_.count(handle) > 0);
  }

  // The map `handle`, or nullptr, and its sleep after recording whether it is
  // hidden.
  std::pair<std::shared_ptr<Map>, SleepKind> RecordHidden(int64_t handle,
                                                          bool hidden) {
    std::lock_guard lock(mutex_);
    auto it = maps_.find(handle);
    if (it == maps_.end()) return {nullptr, SleepKind::kAwake};
    if (hidden) {
      hidden_.insert(handle);
    } else {
      hidden_.erase(handle);
    }
    return {it->second, SleepKindLocked(handle, it->second->engine())};
  }

  void ApplySleepStates() {
    std::vector<std::pair<std::shared_ptr<Map>, SleepKind>> maps;
    {
      std::lock_guard lock(mutex_);
      for (auto& [handle, map] : maps_) {
        maps.emplace_back(map, SleepKindLocked(handle, map->engine()));
      }
    }
    for (auto& [map, kind] : maps) map->SetSleep(kind);
  }

  std::mutex mutex_;
  std::unordered_map<int64_t, std::shared_ptr<Map>> maps_;
  int64_t next_handle_ = 1;
  bool all_paused_ = false;
  bool all_asleep_ = false;
  std::set<int64_t> asleep_engines_;
  std::set<int64_t> hidden_;
  // -1 if Dart hasn't set one.
  int64_t maximum_cache_size_ = -1;
};

}  // namespace map_texture
