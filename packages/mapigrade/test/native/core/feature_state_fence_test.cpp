// Tests of feature_state_fence.h.
#include "check.h"
#include "feature_state_fence.h"

using map_texture::FeatureStateFence;

namespace {

// Queues, applies, submits and completes one command, as part of the render
// update `generation`.
void Complete(FeatureStateFence& fence, uint64_t generation) {
  fence.Queued();
  fence.Applied();
  fence.Submitted();
  fence.Completed(generation);
}

TEST(FenceWithoutCommandsLetsQueriesRun) {
  FeatureStateFence fence;
  fence.QueriesQueued();
  CHECK(fence.QueriesMayRun(0));
  CHECK(fence.Settled());
}

TEST(QueryWaitsForCommandQueuedBeforeIt) {
  FeatureStateFence fence;
  fence.Queued();
  fence.QueriesQueued();
  CHECK(!fence.QueriesMayRun(0));
  CHECK(!fence.Settled());
  fence.Applied();
  fence.Submitted();
  CHECK(!fence.QueriesMayRun(0));
  fence.Completed(4);
  CHECK(!fence.QueriesMayRun(3));
  CHECK(fence.QueriesMayRun(4));
  CHECK(fence.QueriesMayRun(5));
  CHECK(fence.Settled());
}

TEST(QueryDoesNotWaitForCommandQueuedAfterIt) {
  FeatureStateFence fence;
  fence.QueriesQueued();
  fence.Queued();
  CHECK(fence.QueriesMayRun(0));
  CHECK(!fence.Settled());
}

TEST(QueryWaitsForSubmittedCommandQueuedAfterIt) {
  FeatureStateFence fence;
  fence.QueriesQueued();
  fence.Queued();
  fence.Applied();
  fence.Submitted();
  CHECK(!fence.QueriesMayRun(0));
  fence.Completed(2);
  CHECK(!fence.QueriesMayRun(1));
  CHECK(fence.QueriesMayRun(2));
}

TEST(FenceIsNotSettledUntilSubmittedCommandCompletes) {
  FeatureStateFence fence;
  fence.Queued();
  fence.Applied();
  fence.Submitted();
  CHECK(!fence.Settled());
  fence.Completed(1);
  CHECK(fence.Settled());
}

TEST(RejectedCommandIsAppliedWithoutSubmission) {
  FeatureStateFence fence;
  fence.Queued();
  fence.QueriesQueued();
  fence.Applied();
  CHECK(fence.QueriesMayRun(0));
  CHECK(fence.Settled());
}

TEST(FailedCommandLeavesGenerationUnchanged) {
  FeatureStateFence fence;
  Complete(fence, 3);
  Complete(fence, 0);
  fence.QueriesQueued();
  CHECK(!fence.QueriesMayRun(2));
  CHECK(fence.QueriesMayRun(3));
  CHECK(fence.Settled());
}

TEST(GenerationIsNewestOfCompletedCommands) {
  FeatureStateFence fence;
  Complete(fence, 5);
  Complete(fence, 2);
  fence.QueriesQueued();
  CHECK(!fence.QueriesMayRun(4));
  CHECK(fence.QueriesMayRun(5));
}

TEST(NewerQueryWaitsForCommandsQueuedBetween) {
  FeatureStateFence fence;
  fence.QueriesQueued();
  fence.Queued();
  CHECK(fence.QueriesMayRun(0));
  fence.QueriesQueued();
  CHECK(!fence.QueriesMayRun(0));
  fence.Applied();
  CHECK(fence.QueriesMayRun(0));
}

}  // namespace
