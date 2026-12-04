// Stops the map thread from submitting GPU work while the map sleeps (design
// D289 of the sleep-maps-when-hidden change) or a test pauses rendering.
//
// The map thread brackets each render (render_update plus the copy into a
// buffer) with TryBeginRender() and EndRender(). SetPaused(true) and
// SetAsleep(true) return only when no render is in progress, so that after
// they return no GPU work is submitted until both are false again.
#pragma once

#include <condition_variable>
#include <mutex>

namespace map_texture {

// How a map sleeps (design D297 of the light-sleep-when-covered change). A map
// that is hidden in its shown application keeps the frame that Dart displays;
// a map whose application is hidden keeps nothing.
enum class SleepKind { kAwake, kKeepDisplayed, kKeepNothing };

class RenderGate {
 public:
  // Map thread. Returns false while paused. Otherwise marks a render as in
  // progress until EndRender() and returns true.
  bool TryBeginRender() {
    std::lock_guard lock(mutex_);
    if (paused_ || asleep_) return false;
    rendering_ = true;
    return true;
  }

  // Map thread. Ends the render that TryBeginRender() began.
  void EndRender() {
    {
      std::lock_guard lock(mutex_);
      rendering_ = false;
    }
    cv_.notify_all();
  }

  // Any thread except the map thread. Pausing waits until a render in
  // progress has ended.
  void SetPaused(bool paused) { Set(&paused_, paused); }
  void SetAsleep(bool asleep) { Set(&asleep_, asleep); }

  // Whether the map thread may not render, for either reason.
  bool paused() {
    std::lock_guard lock(mutex_);
    return paused_ || asleep_;
  }

 private:
  void Set(bool* reason, bool value) {
    std::unique_lock lock(mutex_);
    *reason = value;
    if (value) cv_.wait(lock, [this] { return !rendering_; });
  }

  std::mutex mutex_;
  std::condition_variable cv_;
  bool paused_ = false;
  bool asleep_ = false;
  bool rendering_ = false;
};

// Ends a render begun with RenderGate::TryBeginRender() when it goes out of
// scope.
class RenderGateScope {
 public:
  explicit RenderGateScope(RenderGate& gate) : gate_(gate) {}
  ~RenderGateScope() { gate_.EndRender(); }
  RenderGateScope(const RenderGateScope&) = delete;
  RenderGateScope& operator=(const RenderGateScope&) = delete;

 private:
  RenderGate& gate_;
};

}  // namespace map_texture
