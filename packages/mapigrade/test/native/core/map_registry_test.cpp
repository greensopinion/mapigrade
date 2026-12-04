// Tests of map_registry.h.
#include <algorithm>
#include <memory>
#include <vector>

#include "check.h"
#include "map_registry.h"

using map_texture::MapRegistry;
using map_texture::SleepKind;
using map_texture::SleepKindOf;

namespace {

struct FakeMap {
  explicit FakeMap(int64_t engine) : engine_(engine) {}
  int64_t engine() const { return engine_; }
  void SetPaused(bool value) { paused.push_back(value); }
  void SetSleep(SleepKind kind) { sleeps.push_back(kind); }
  void ReduceMemoryUse() { ++reductions; }

  int64_t engine_;
  std::vector<bool> paused;
  std::vector<SleepKind> sleeps;
  int reductions = 0;
};

using Registry = MapRegistry<FakeMap>;
using Sleeps = std::vector<SleepKind>;

std::shared_ptr<FakeMap> Add(Registry& registry, int64_t engine,
                             int64_t* out_handle = nullptr) {
  auto map = std::make_shared<FakeMap>(engine);
  int64_t handle = registry.Reserve().handle;
  registry.Add(handle, map);
  if (out_handle != nullptr) *out_handle = handle;
  return map;
}

TEST(SleepKindOfPrefersSleepOverHidden) {
  CHECK(SleepKindOf(false, false, false) == SleepKind::kAwake);
  CHECK(SleepKindOf(false, false, true) == SleepKind::kKeepDisplayed);
  CHECK(SleepKindOf(true, false, true) == SleepKind::kKeepNothing);
  CHECK(SleepKindOf(false, true, false) == SleepKind::kKeepNothing);
}

TEST(HandlesIncreaseFromOne) {
  Registry registry;
  CHECK(registry.Reserve().handle == 1);
  CHECK(registry.Reserve().handle == 2);
}

TEST(AddedMapIsFoundUntilRemoved) {
  Registry registry;
  int64_t handle = 0;
  auto map = Add(registry, 7, &handle);
  CHECK(registry.Find(handle) == map);
  CHECK(registry.Find(handle + 1) == nullptr);
  CHECK(registry.Remove(handle) == map);
  CHECK(registry.Find(handle) == nullptr);
  CHECK(registry.Remove(handle) == nullptr);
}

TEST(AddedMapGetsItsSleepAndNoPause) {
  Registry registry;
  auto map = Add(registry, 7);
  CHECK(map->paused.empty());
  CHECK((map->sleeps == Sleeps{SleepKind::kAwake}));
}

TEST(CacheSizeIsForMapsCreatedNext) {
  Registry registry;
  CHECK(!registry.Reserve().cache_size);
  registry.SetMaximumCacheSize(0);
  CHECK(registry.Reserve().cache_size == 0u);
  registry.SetMaximumCacheSize(1000);
  CHECK(registry.Reserve().cache_size == 1000u);
}

TEST(PauseAppliesToLiveAndLaterMaps) {
  Registry registry;
  auto first = Add(registry, 7);
  registry.SetAllPaused(true);
  CHECK((first->paused == std::vector<bool>{true}));
  auto second = Add(registry, 7);
  CHECK((second->paused == std::vector<bool>{true}));
  registry.SetAllPaused(false);
  CHECK((first->paused == std::vector<bool>{true, false}));
  CHECK((second->paused == std::vector<bool>{true, false}));
  auto third = Add(registry, 7);
  CHECK(third->paused.empty());
}

TEST(SleepOfAllMapsAppliesToLiveAndLaterMaps) {
  Registry registry;
  auto first = Add(registry, 7);
  registry.SetAllAsleep(true);
  CHECK(first->sleeps.back() == SleepKind::kKeepNothing);
  auto second = Add(registry, 8);
  CHECK((second->sleeps == Sleeps{SleepKind::kKeepNothing}));
  registry.SetAllAsleep(false);
  CHECK(first->sleeps.back() == SleepKind::kAwake);
  CHECK(second->sleeps.back() == SleepKind::kAwake);
}

TEST(SleepOfAnEngineAppliesToItsMaps) {
  Registry registry;
  auto mine = Add(registry, 7);
  auto other = Add(registry, 8);
  registry.SetEngineAsleep(7, true);
  CHECK(mine->sleeps.back() == SleepKind::kKeepNothing);
  CHECK(other->sleeps.back() == SleepKind::kAwake);
  auto later = Add(registry, 7);
  CHECK((later->sleeps == Sleeps{SleepKind::kKeepNothing}));
  registry.SetEngineAsleep(7, false);
  CHECK(mine->sleeps.back() == SleepKind::kAwake);
  CHECK(later->sleeps.back() == SleepKind::kAwake);
}

TEST(HiddenMapKeepsTheDisplayedFrame) {
  Registry registry;
  int64_t handle = 0;
  auto map = Add(registry, 7, &handle);
  auto other = Add(registry, 7);
  CHECK(registry.SetHidden(handle, true));
  CHECK(map->sleeps.back() == SleepKind::kKeepDisplayed);
  CHECK(other->sleeps.size() == 1);
  registry.SetAllAsleep(true);
  CHECK(map->sleeps.back() == SleepKind::kKeepNothing);
  registry.SetAllAsleep(false);
  CHECK(map->sleeps.back() == SleepKind::kKeepDisplayed);
  CHECK(registry.SetHidden(handle, false));
  CHECK(map->sleeps.back() == SleepKind::kAwake);
  CHECK(!registry.SetHidden(handle + 100, true));
}

TEST(RemovedMapIsNoLongerHidden) {
  Registry registry;
  int64_t handle = 0;
  Add(registry, 7, &handle);
  CHECK(registry.SetHidden(handle, true));
  registry.Remove(handle);
  auto map = std::make_shared<FakeMap>(7);
  registry.Add(handle, map);
  CHECK((map->sleeps == Sleeps{SleepKind::kAwake}));
}

TEST(MemoryReductionAppliesToEveryMap) {
  Registry registry;
  auto first = Add(registry, 7);
  auto second = Add(registry, 8);
  registry.ReduceAllMemoryUse();
  CHECK(first->reductions == 1);
  CHECK(second->reductions == 1);
}

TEST(RemoveEngineReturnsItsMapsAndForgetsItsSleep) {
  Registry registry;
  int64_t first_handle = 0;
  int64_t other_handle = 0;
  auto first = Add(registry, 7, &first_handle);
  auto second = Add(registry, 7);
  auto other = Add(registry, 8, &other_handle);
  CHECK(registry.SetHidden(first_handle, true));
  registry.SetEngineAsleep(7, true);
  std::vector<std::shared_ptr<FakeMap>> removed = registry.RemoveEngine(7);
  CHECK(removed.size() == 2);
  CHECK(std::count(removed.begin(), removed.end(), first) == 1);
  CHECK(std::count(removed.begin(), removed.end(), second) == 1);
  CHECK(registry.Find(first_handle) == nullptr);
  CHECK(registry.Find(other_handle) == other);
  auto later = Add(registry, 7);
  CHECK((later->sleeps == Sleeps{SleepKind::kAwake}));
  auto readded = std::make_shared<FakeMap>(7);
  registry.Add(first_handle, readded);
  CHECK((readded->sleeps == Sleeps{SleepKind::kAwake}));
}

}  // namespace
