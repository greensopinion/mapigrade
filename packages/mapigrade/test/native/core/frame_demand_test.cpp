// Tests of frame_demand.h.
#include "check.h"
#include "frame_demand.h"

using map_texture::Classify;
using map_texture::FrameAction;
using map_texture::FrameDemand;
using map_texture::WakeHold;

namespace {

mln_render_frame_result Result(uint64_t token, mln_render_result disposition,
                               mln_render_mode mode = MLN_RENDER_MODE_FULL) {
  mln_render_frame_result result{};
  result.size = sizeof(result);
  result.token = token;
  result.disposition = disposition;
  result.mode = mode;
  return result;
}

// A demand with token 1 into slot 2.
FrameDemand Armed() {
  FrameDemand demand;
  ++demand.token;
  demand.Armed(2, true);
  return demand;
}

WakeHold Holding() {
  WakeHold hold;
  hold.holding = true;
  return hold;
}

TEST(ArmedDemandIsOutstandingUntilItEnds) {
  FrameDemand demand = Armed();
  CHECK(demand.outstanding);
  CHECK(demand.slot == 2);
  CHECK(demand.render_ahead);
  CHECK(!demand.stale);
  demand.stale = true;
  FrameDemand::Ended ended = demand.End();
  CHECK(ended.slot == 2);
  CHECK(ended.stale);
  CHECK(!demand.outstanding);
  CHECK(demand.slot == -1);
  CHECK(!demand.stale);
}

TEST(ArmingAgainClearsStale) {
  FrameDemand demand = Armed();
  demand.stale = true;
  demand.Armed(-1, false);
  CHECK(!demand.stale);
  CHECK(demand.slot == -1);
  CHECK(!demand.render_ahead);
}

TEST(ResultWithoutOutstandingDemandIsIgnored) {
  FrameDemand demand;
  CHECK(Classify(Result(0, MLN_RENDER_RESULT_RENDERED), demand, {}) ==
        FrameAction::kIgnore);
}

TEST(ResultOfAnotherTokenIsIgnored) {
  FrameDemand demand = Armed();
  CHECK(Classify(Result(2, MLN_RENDER_RESULT_RENDERED), demand, {}) ==
        FrameAction::kIgnore);
}

TEST(ResultOfStaleDemandIsDropped) {
  FrameDemand demand = Armed();
  demand.stale = true;
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_RENDERED), demand, {}) ==
        FrameAction::kDropStale);
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_FAILED), demand, Holding()) ==
        FrameAction::kDropStale);
}

TEST(ResultWithoutFrameReleasesTheSlot) {
  FrameDemand demand = Armed();
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_NO_UPDATE), demand, {}) ==
        FrameAction::kRelease);
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_SUPERSEDED), demand, {}) ==
        FrameAction::kRelease);
}

TEST(FailedResultRecoversTheTarget) {
  FrameDemand demand = Armed();
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_TARGET_NOT_READY), demand, {}) ==
        FrameAction::kReleaseAndRecover);
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_FAILED), demand, Holding()) ==
        FrameAction::kReleaseAndRecover);
}

TEST(RenderedFrameIsPublishedWithoutHold) {
  FrameDemand demand = Armed();
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_RENDERED, MLN_RENDER_MODE_PARTIAL),
                 demand, {}) == FrameAction::kPublish);
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_RENDERED), demand, {}) ==
        FrameAction::kPublish);
}

TEST(HoldKeepsPartialFrames) {
  FrameDemand demand = Armed();
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_RENDERED, MLN_RENDER_MODE_PARTIAL),
                 demand, Holding()) == FrameAction::kKeepPartial);
}

TEST(FullFrameEndsTheHold) {
  FrameDemand demand = Armed();
  CHECK(Classify(Result(1, MLN_RENDER_RESULT_RENDERED), demand, Holding()) ==
        FrameAction::kEndHoldAndPublish);
}

TEST(HoldEndsAtItsDeadline) {
  WakeHold hold;
  hold.deadline_ns = 100;
  CHECK(!hold.DeadlinePassed(200));
  hold.holding = true;
  CHECK(!hold.DeadlinePassed(99));
  CHECK(hold.DeadlinePassed(100));
  CHECK(hold.DeadlinePassed(200));
}

}  // namespace
