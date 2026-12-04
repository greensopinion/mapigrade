// Tests of frame_stats.h.
#include <atomic>

#include "check.h"
#include "frame_stats.h"

using map_texture::FrameInfo;
using map_texture::FrameStats;

namespace {

FrameInfo Camera(int64_t seq, int64_t set_at_ns) {
  FrameInfo info;
  info.seq = seq;
  info.camera_set_at_ns = set_at_ns;
  return info;
}

TEST(StatsStartAtZero) {
  FrameStats stats;
  map_texture_stats s = stats.Snapshot();
  CHECK(s.rendered_frames == 0);
  CHECK(s.presented_frames == 0);
  CHECK(s.camera_latency_count == 0);
}

TEST(CountAddsOneToItsField) {
  FrameStats stats;
  stats.Count(&map_texture_stats::sleeps);
  stats.Count(&map_texture_stats::sleeps);
  stats.Count(&map_texture_stats::skipped_renders);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.sleeps == 2);
  CHECK(s.skipped_renders == 1);
  CHECK(s.paused_renders == 0);
}

TEST(PresentedFrameCountsPickupWaitOnlyAfterAPublish) {
  FrameStats stats;
  stats.RecordPresented(0, 100);
  stats.RecordPresented(40, 100);
  stats.RecordPresented(150, 200);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.presented_frames == 3);
  CHECK(s.pickup_wait_count == 2);
  CHECK(s.pickup_wait_total_ns == 110);
}

TEST(CameraLatencyIsCountedOncePerCamera) {
  FrameStats stats;
  stats.RecordCameraLatency(Camera(1, 100), 130);
  stats.RecordCameraLatency(Camera(1, 100), 160);
  stats.RecordCameraLatency(Camera(3, 200), 250);
  stats.RecordCameraLatency(Camera(2, 150), 400);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.camera_latency_count == 2);
  CHECK(s.camera_latency_total_ns == 80);
  CHECK(s.camera_latency_max_ns == 50);
}

TEST(CameraWithoutSetTimeIsNotCounted) {
  FrameStats stats;
  stats.RecordCameraLatency(Camera(1, 0), 130);
  CHECK(stats.Snapshot().camera_latency_count == 0);
  stats.RecordCameraLatency(Camera(1, 100), 130);
  CHECK(stats.Snapshot().camera_latency_count == 1);
}

TEST(RenderStartCountsRenderAheadAndWaitForDisplay) {
  FrameStats stats;
  std::atomic<int64_t> selected{0};
  stats.RecordRenderStart(100, true, true, selected);
  selected.store(80);
  stats.RecordRenderStart(100, false, false, selected);
  stats.RecordRenderStart(100, false, true, selected);
  selected.store(120);
  stats.RecordRenderStart(100, false, true, selected);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.render_ahead_frames == 1);
  CHECK(s.present_to_render_count == 1);
  CHECK(s.present_to_render_total_ns == 20);
}

TEST(RenderCountsCyclesUnder100Ms) {
  FrameStats stats;
  stats.RecordRender(0, 1'000'000'000, 5);
  stats.RecordRender(1'000'000'000, 1'016'000'000, 7);
  stats.RecordRender(1'016'000'000, 1'116'000'000, 3);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.frame_cycle_count == 1);
  CHECK(s.frame_cycle_total_ns == 16'000'000);
  CHECK(s.render_update_count == 3);
  CHECK(s.render_update_total_ns == 15);
  CHECK(s.render_update_max_ns == 7);
}

TEST(RenderedFramesCountRepaints) {
  FrameStats stats;
  stats.RecordRendered(false);
  stats.RecordRendered(true);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.rendered_frames == 2);
  CHECK(s.needs_repaint_frames == 1);
}

TEST(CopiesCountTotalAndMaximum) {
  FrameStats stats;
  stats.RecordCopy(4);
  stats.RecordCopy(9);
  stats.RecordCopy(2);
  map_texture_stats s = stats.Snapshot();
  CHECK(s.copy_count == 3);
  CHECK(s.copy_total_ns == 15);
  CHECK(s.copy_max_ns == 9);
}

}  // namespace
