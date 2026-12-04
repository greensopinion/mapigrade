// The stats of a map (map_texture_get_stats()), under their own lock. Any
// thread.
#pragma once

#include <algorithm>
#include <atomic>
#include <cstdint>
#include <mutex>

#include "buffer_state.h"
#include "map_texture_api.h"

namespace map_texture {

class FrameStats {
 public:
  // Adds 1 to the counter `field`.
  void Count(int64_t map_texture_stats::*field) {
    std::lock_guard lock(mutex_);
    ++(stats_.*field);
  }

  // A frame was given to Flutter for display at `now`, which was published at
  // `published`, or 0 if none was.
  void RecordPresented(int64_t published, int64_t now) {
    std::lock_guard lock(mutex_);
    ++stats_.presented_frames;
    if (published != 0) {
      ++stats_.pickup_wait_count;
      stats_.pickup_wait_total_ns += now - published;
    }
  }

  // Before a frame-ready event at `now`: counts the camera-to-frame latency of
  // the frame's camera if this is the first frame rendered with it.
  void RecordCameraLatency(const FrameInfo& info, int64_t now) {
    if (info.camera_set_at_ns == 0) return;
    int64_t latency = now - info.camera_set_at_ns;
    std::lock_guard lock(mutex_);
    if (info.seq <= latency_counted_seq_) return;
    latency_counted_seq_ = info.seq;
    ++stats_.camera_latency_count;
    stats_.camera_latency_total_ns += latency;
    stats_.camera_latency_max_ns =
        std::max(stats_.camera_latency_max_ns, latency);
  }

  // A render is about to start at `start`. `waited_for_display` is whether it
  // waited for Dart to choose the latest frame, which Dart chose at
  // `selected_at`, or 0.
  void RecordRenderStart(int64_t start, bool render_ahead,
                         bool waited_for_display,
                         const std::atomic<int64_t>& selected_at) {
    std::lock_guard lock(mutex_);
    if (render_ahead) ++stats_.render_ahead_frames;
    int64_t selected = selected_at.load();
    if (waited_for_display && selected != 0 && selected <= start) {
      ++stats_.present_to_render_count;
      stats_.present_to_render_total_ns += start - selected;
    }
  }

  // A service call that rendered a frame started at `start` and took
  // `elapsed`; the previous one started at `previous_start`, or 0.
  void RecordRender(int64_t previous_start, int64_t start, int64_t elapsed) {
    std::lock_guard lock(mutex_);
    if (previous_start != 0 && start - previous_start < 100'000'000) {
      ++stats_.frame_cycle_count;
      stats_.frame_cycle_total_ns += start - previous_start;
    }
    // render_update_count counts the service calls that rendered a frame.
    ++stats_.render_update_count;
    stats_.render_update_total_ns += elapsed;
    stats_.render_update_max_ns = std::max(stats_.render_update_max_ns, elapsed);
  }

  void RecordRendered(bool needs_repaint) {
    std::lock_guard lock(mutex_);
    ++stats_.rendered_frames;
    if (needs_repaint) ++stats_.needs_repaint_frames;
  }

  void RecordCopy(int64_t elapsed) {
    std::lock_guard lock(mutex_);
    ++stats_.copy_count;
    stats_.copy_total_ns += elapsed;
    stats_.copy_max_ns = std::max(stats_.copy_max_ns, elapsed);
  }

  map_texture_stats Snapshot() {
    std::lock_guard lock(mutex_);
    return stats_;
  }

 private:
  std::mutex mutex_;
  map_texture_stats stats_{};
  // The newest camera whose latency was counted.
  int64_t latency_counted_seq_ = 0;
};

}  // namespace map_texture
