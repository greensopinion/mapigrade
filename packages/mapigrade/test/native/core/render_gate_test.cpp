// Tests of render_gate.h.
#include <atomic>
#include <chrono>
#include <thread>

#include "check.h"
#include "render_gate.h"

using map_texture::RenderGate;
using map_texture::RenderGateScope;

namespace {

TEST(GateAllowsRendersUntilPaused) {
  RenderGate gate;
  CHECK(!gate.paused());
  CHECK(gate.TryBeginRender());
  gate.EndRender();
  gate.SetPaused(true);
  CHECK(gate.paused());
  CHECK(!gate.TryBeginRender());
  gate.SetPaused(false);
  CHECK(gate.TryBeginRender());
  gate.EndRender();
}

TEST(PauseWaitsForRenderInProgress) {
  RenderGate gate;
  CHECK(gate.TryBeginRender());
  std::atomic<bool> paused{false};
  std::thread pauser([&] {
    gate.SetPaused(true);
    paused.store(true);
  });
  std::this_thread::sleep_for(std::chrono::milliseconds(50));
  CHECK(!paused.load());
  gate.EndRender();
  pauser.join();
  CHECK(paused.load());
  CHECK(!gate.TryBeginRender());
}

TEST(PauseWithoutRenderReturnsAtOnce) {
  RenderGate gate;
  auto start = std::chrono::steady_clock::now();
  gate.SetPaused(true);
  CHECK(std::chrono::steady_clock::now() - start <
        std::chrono::milliseconds(50));
  CHECK(!gate.TryBeginRender());
}

TEST(SleepStopsRendersLikeAPause) {
  RenderGate gate;
  gate.SetAsleep(true);
  CHECK(gate.paused());
  CHECK(!gate.TryBeginRender());
  // Both reasons must be gone.
  gate.SetPaused(true);
  gate.SetAsleep(false);
  CHECK(gate.paused());
  CHECK(!gate.TryBeginRender());
  gate.SetPaused(false);
  CHECK(!gate.paused());
  CHECK(gate.TryBeginRender());
  gate.EndRender();
}

TEST(SleepWaitsForRenderInProgress) {
  RenderGate gate;
  CHECK(gate.TryBeginRender());
  std::atomic<bool> asleep{false};
  std::thread sleeper([&] {
    gate.SetAsleep(true);
    asleep.store(true);
  });
  std::this_thread::sleep_for(std::chrono::milliseconds(50));
  CHECK(!asleep.load());
  gate.EndRender();
  sleeper.join();
  CHECK(asleep.load());
}

TEST(ScopeEndsTheRender) {
  RenderGate gate;
  CHECK(gate.TryBeginRender());
  std::atomic<bool> paused{false};
  std::thread pauser;
  {
    RenderGateScope scope(gate);
    pauser = std::thread([&] {
      gate.SetPaused(true);
      paused.store(true);
    });
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
    CHECK(!paused.load());
  }
  pauser.join();
  CHECK(paused.load());
}

}  // namespace
