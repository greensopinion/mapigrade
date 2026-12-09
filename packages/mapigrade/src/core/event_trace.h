// The last events of all maps, such as sleeps and displayed frames, which a
// test records to explain an intermittent failure.
#pragma once

#include <atomic>
#include <chrono>
#include <cstddef>
#include <cstdio>
#include <deque>
#include <mutex>
#include <string>

namespace map_texture {

// Any thread.
class EventTrace {
 public:
  static constexpr size_t kMaxEvents = 200;

  // Starts recording with no events, or stops it.
  void SetEnabled(bool enabled) {
    std::lock_guard lock(mutex_);
    enabled_.store(enabled);
    events_.clear();
  }

  // Check it before formatting an event, so that nothing is formatted outside
  // tests.
  bool enabled() const { return enabled_.load(std::memory_order_relaxed); }

  void Add(const std::string& event) {
    std::lock_guard lock(mutex_);
    if (!enabled_.load()) return;
    double ms = std::chrono::duration<double, std::milli>(
                    std::chrono::steady_clock::now().time_since_epoch())
                    .count();
    char time[32];
    std::snprintf(time, sizeof(time), "%.2f ", ms);
    events_.push_back(time + event);
    if (events_.size() > kMaxEvents) events_.pop_front();
  }

  // The events, one per line, oldest first, each after its time in ms.
  std::string Read() {
    std::lock_guard lock(mutex_);
    std::string out;
    for (const std::string& event : events_) {
      if (!out.empty()) out += '\n';
      out += event;
    }
    return out;
  }

 private:
  std::mutex mutex_;
  std::atomic<bool> enabled_{false};
  std::deque<std::string> events_;
};

inline EventTrace& Events() {
  static EventTrace trace;
  return trace;
}

}  // namespace map_texture
