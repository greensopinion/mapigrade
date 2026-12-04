#pragma once

#include <atomic>
#include <cstdint>

namespace map_texture {

// A query returns the feature state of the last rendered frame, so it waits
// until a frame includes every feature-state command queued before it. The
// fence counts the commands queued, the commands queued before the newest
// query, and the commands applied, submitted and completed, and keeps the
// newest render update generation that a completed command is part of.
class FeatureStateFence {
 public:
  // Any thread.
  void Queued() { queued_.fetch_add(1); }

  // The caller holds the mutex of the query queue, and has queued a query.
  void QueriesQueued() { queued_before_queries_ = queued_.load(); }

  // Map thread: a command was applied, including one that the FFI rejected.
  void Applied() { ++applied_; }

  // Map thread: the FFI accepted a command.
  void Submitted() { ++submitted_; }

  // Any thread: a submitted command completed, as part of the render update
  // `generation`, or 0 if it failed.
  void Completed(uint64_t generation) {
    uint64_t newest = generation_.load();
    while (generation > newest &&
           !generation_.compare_exchange_weak(newest, generation)) {
    }
    completed_.fetch_add(1);
  }

  // Map thread, holding the mutex of the query queue: whether a frame with the
  // map update generation `rendered_generation` includes every command queued
  // before the newest query.
  bool QueriesMayRun(uint64_t rendered_generation) const {
    return applied_ >= queued_before_queries_ &&
           completed_.load() >= submitted_ &&
           rendered_generation >= generation_.load();
  }

  // Map thread: whether every queued command is applied and every submitted
  // one completed.
  bool Settled() const {
    return applied_ >= queued_.load() && completed_.load() >= submitted_;
  }

 private:
  std::atomic<int64_t> queued_{0};
  int64_t queued_before_queries_ = 0;
  int64_t applied_ = 0;
  int64_t submitted_ = 0;
  std::atomic<int64_t> completed_{0};
  std::atomic<uint64_t> generation_{0};
};

}  // namespace map_texture
