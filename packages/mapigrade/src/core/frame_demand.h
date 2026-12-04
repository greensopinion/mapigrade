// The frame demand that the map thread armed, the hold of partial frames after
// a wake, and what the map thread does with a frame result (design D316 of the
// extract-core-units change). Map-thread state.
#pragma once

#include <cstdint>

#include "buffer_state.h"
#include "mln.h"

namespace map_texture {

// The demand that the map thread armed and hasn't received a result for: its
// token, the display slot it renders into, whether it renders ahead, and
// whether a resize reset the slots since it was armed.
struct FrameDemand {
  bool outstanding = false;
  uint64_t token = 0;
  int slot = -1;
  bool render_ahead = false;
  bool stale = false;
  // Whether the last frame asked for another without a map update, as during
  // a paint transition, so the next demand renders unconditionally.
  bool repaint_wanted = false;

  // The demand of the newest token was armed.
  void Armed(int demand_slot, bool demand_render_ahead) {
    outstanding = true;
    slot = demand_slot;
    render_ahead = demand_render_ahead;
    stale = false;
  }

  struct Ended {
    int slot = -1;
    bool stale = false;
  };

  // Its result arrived.
  Ended End() {
    outstanding = false;
    Ended ended{slot, stale};
    slot = -1;
    stale = false;
    return ended;
  }
};

// Whether frames that MapLibre reports as partial are kept unpublished, from
// a wake until the first full frame or the deadline (steady clock, ns)
// (designs D303 and D304 of the full-frame-after-wake change), and the slot of
// the newest partial frame kept during the hold, or -1, and its frame's info.
struct WakeHold {
  bool holding = false;
  int64_t deadline_ns = 0;
  int kept_slot = -1;
  FrameInfo kept_info{};

  bool DeadlinePassed(int64_t now_ns) const {
    return holding && now_ns >= deadline_ns;
  }
};

// What the map thread does with a frame result.
enum class FrameAction {
  // The result isn't of the outstanding demand.
  kIgnore,
  // The demand is stale: its frame isn't published, and the next demand
  // renders unconditionally.
  kDropStale,
  // Nothing was rendered: the demand's slot is released.
  kRelease,
  // As kRelease, and the target is recovered.
  kReleaseAndRecover,
  kPublish,
  // During the hold, a partial frame is kept in place of the kept one.
  kKeepPartial,
  // During the hold, a full frame ends the hold and is published.
  kEndHoldAndPublish,
};

inline FrameAction Classify(const mln_render_frame_result& result,
                            const FrameDemand& demand, const WakeHold& hold) {
  if (!demand.outstanding || result.token != demand.token) {
    return FrameAction::kIgnore;
  }
  if (demand.stale) return FrameAction::kDropStale;
  if (result.disposition != MLN_RENDER_RESULT_RENDERED) {
    return result.disposition == MLN_RENDER_RESULT_TARGET_NOT_READY ||
                   result.disposition == MLN_RENDER_RESULT_FAILED
               ? FrameAction::kReleaseAndRecover
               : FrameAction::kRelease;
  }
  if (!hold.holding) return FrameAction::kPublish;
  return result.mode == MLN_RENDER_MODE_PARTIAL
             ? FrameAction::kKeepPartial
             : FrameAction::kEndHoldAndPublish;
}

}  // namespace map_texture
