// Tests of frame_ground.h, with the projection functions of
// fake_projection.cpp.
#include <cmath>
#include <cstdint>
#include <vector>

#include "check.h"
#include "fake_projection.h"
#include "frame_ground.h"

using fake_projection::Fake;
using map_texture::FrameGround;
using map_texture::GroundPoint;

namespace {

constexpr mln_map kMap = 7;

bool Projects(FrameGround& ground, uint64_t frame_id, double latitude,
              double longitude, GroundPoint expected) {
  GroundPoint point;
  return ground.Project(frame_id, latitude, longitude, &point) &&
         point.x == expected.x && point.y == expected.y &&
         point.elevation == expected.elevation;
}

// The positions of marker list `list` in frame `frame_id`, three values per
// marker, or nothing.
std::vector<double> Positions(FrameGround& ground, uint64_t frame_id,
                              int64_t list, int64_t* version = nullptr) {
  std::vector<double> out(30);
  int count = 0;
  int64_t list_version = 0;
  if (!ground.MarkerPositions(frame_id, list, out.data(), 10, &count,
                              &list_version)) {
    return {};
  }
  if (version != nullptr) *version = list_version;
  out.resize(3 * count);
  return out;
}

TEST(FrameGroundProjectsWithTheFramesProjection) {
  fake_projection::Reset();
  FrameGround ground;
  ground.Record(kMap, 1, {});
  // Without markers, Record creates no projection; the first query does.
  CHECK(ground.ProjectionsCreatedForTesting() == 0);
  CHECK(Projects(ground, 1, 10, 20, {40, 30, 110}));
  double latitude = 0;
  double longitude = 0;
  CHECK(ground.Unproject(1, 40, 30, &latitude, &longitude));
  CHECK(latitude == 10 && longitude == 20);
  CHECK(ground.ProjectionsCreatedForTesting() == 1);
  CHECK((Fake().maps == std::vector<mln_map>{kMap}));
}

TEST(FrameGroundKnowsOnlyTheKeptFrames) {
  fake_projection::Reset();
  FrameGround ground;
  double latitude = 0;
  double longitude = 0;
  GroundPoint point;
  CHECK(!ground.Project(0, 0, 0, &point));
  CHECK(!ground.Project(1, 0, 0, &point));
  CHECK(!ground.Unproject(1, 0, 0, &latitude, &longitude));
  CHECK(Positions(ground, 1, 1).empty());
  for (uint64_t frame = 1; frame <= FrameGround::kFrames; ++frame) {
    ground.Record(kMap, frame, {});
    CHECK(ground.Project(frame, 0, 0, &point));
  }
  CHECK(Fake().released.empty());
  // The next frame takes the place of the first and releases its projection.
  ground.Record(kMap, FrameGround::kFrames + 1, {});
  CHECK((Fake().released == std::vector<mln_map_projection>{1}));
  CHECK(!ground.Project(1, 0, 0, &point));
  CHECK(ground.Project(FrameGround::kFrames + 1, 0, 0, &point));
}

TEST(FrameGroundKeepsTheDisplayedFrame) {
  fake_projection::Reset();
  FrameGround ground;
  const double markers[] = {10, 20};
  ground.SetMarkers(1, markers, 1);
  ground.Record(kMap, 1, {});
  ground.SetDisplayed(1);
  uint64_t frame = 1;
  while (frame < 3 * FrameGround::kFrames) ground.Record(kMap, ++frame, {});
  CHECK(Projects(ground, 1, 10, 20, {40, 30, 110}));
  CHECK((Positions(ground, 1, 1) == std::vector<double>{40, 30, 110}));
  GroundPoint point;
  CHECK(!ground.Project(2, 0, 0, &point));

  // Once another frame is displayed and leaves the last frames, it replaces
  // the first one.
  uint64_t second = frame;
  ground.SetDisplayed(second);
  for (int i = 0; i < FrameGround::kFrames; ++i) {
    ground.Record(kMap, ++frame, {});
  }
  CHECK(ground.Project(second, 0, 0, &point));
  CHECK(!ground.Project(1, 0, 0, &point));

  ground.Clear();
  CHECK(!ground.Project(second, 0, 0, &point));
  CHECK(Fake().released.size() == Fake().maps.size());
}

TEST(FrameGroundFailsWhenTheProjectionFails) {
  fake_projection::Reset();
  FrameGround ground;
  ground.Record(kMap, 1, {});
  GroundPoint point;
  double latitude = 0;
  double longitude = 0;
  Fake().create = MLN_STATUS_INVALID_STATE;
  CHECK(!ground.Project(1, 0, 0, &point));
  CHECK(!ground.Unproject(1, 0, 0, &latitude, &longitude));
  Fake().create = MLN_STATUS_OK;
  Fake().pixel_for_lat_lng = MLN_STATUS_INVALID_ARGUMENT;
  CHECK(!ground.Project(1, 0, 0, &point));
  Fake().lat_lng_for_pixel = MLN_STATUS_INVALID_ARGUMENT;
  CHECK(!ground.Unproject(1, 0, 0, &latitude, &longitude));
  CHECK(ground.ProjectionsCreatedForTesting() == 1);
}

TEST(FrameGroundElevationIsZeroWithoutTerrain) {
  fake_projection::Reset();
  FrameGround ground;
  ground.Record(kMap, 1, {});
  Fake().has_elevation = false;
  CHECK(Projects(ground, 1, 10, 20, {40, 30, 0}));
  Fake().has_elevation = true;
  Fake().terrain_elevation = MLN_STATUS_NATIVE_ERROR;
  CHECK(Projects(ground, 1, 10, 20, {40, 30, 0}));
}

TEST(FrameGroundComputesMarkerPositionsOfEachFrame) {
  fake_projection::Reset();
  FrameGround ground;
  const double first[] = {10, 20, 11, 21};
  const double second[] = {5, 6};
  int64_t first_version = ground.SetMarkers(1, first, 2);
  int64_t second_version = ground.SetMarkers(2, second, 1);
  CHECK(second_version > first_version);
  ground.Record(kMap, 1, {});
  int64_t version = 0;
  CHECK((Positions(ground, 1, 1, &version) ==
         std::vector<double>{40, 30, 110, 42, 33, 111}));
  CHECK(version == first_version);
  CHECK((Positions(ground, 1, 2, &version) == std::vector<double>{12, 15, 105}));
  CHECK(version == second_version);
  CHECK(Positions(ground, 1, 3).empty());
  // Too little room.
  double out[3];
  int count = 0;
  CHECK(!ground.MarkerPositions(1, 1, out, 1, &count, &version));

  // An empty list removes the list; frames rendered before keep its positions.
  int64_t removed_version = ground.SetMarkers(1, nullptr, 0);
  CHECK(removed_version > second_version);
  ground.Record(kMap, 2, {});
  CHECK(Positions(ground, 2, 1).empty());
  CHECK(!Positions(ground, 2, 2).empty());
  CHECK(!Positions(ground, 1, 1).empty());
}

TEST(FrameGroundHasNoMarkerPositionsWhenTheProjectionFails) {
  fake_projection::Reset();
  FrameGround ground;
  const double markers[] = {10, 20};
  ground.SetMarkers(1, markers, 1);
  Fake().create = MLN_STATUS_INVALID_STATE;
  ground.Record(kMap, 1, {});
  CHECK(Positions(ground, 1, 1).empty());
  Fake().create = MLN_STATUS_OK;
  Fake().pixels_for_lat_lngs = MLN_STATUS_INVALID_ARGUMENT;
  ground.Record(kMap, 2, {});
  CHECK(Positions(ground, 2, 1).empty());
}

TEST(FrameGroundReleasesItsProjections) {
  fake_projection::Reset();
  {
    FrameGround ground;
    GroundPoint point;
    ground.Record(kMap, 1, {});
    ground.Record(kMap, 2, {});
    CHECK(ground.Project(1, 0, 0, &point));
    CHECK(ground.Project(2, 0, 0, &point));
    ground.Clear();
    CHECK((Fake().released == std::vector<mln_map_projection>{1, 2}));
    CHECK(!ground.Project(1, 0, 0, &point));
    ground.Record(kMap, 3, {});
    CHECK(ground.Project(3, 0, 0, &point));
  }
  CHECK((Fake().released == std::vector<mln_map_projection>{1, 2, 3}));
}

mln_map_view ViewOf(mln_projection_type from, mln_projection_type to) {
  mln_map_view view{};
  view.projection.from = from;
  view.projection.to = to;
  return view;
}

const mln_map_view kGlobe = ViewOf(MLN_PROJECTION_TYPE_VERTICAL_PERSPECTIVE,
                                   MLN_PROJECTION_TYPE_VERTICAL_PERSPECTIVE);

TEST(FrameGroundHidesCoordinatesThatTheGlobeHides) {
  fake_projection::Reset();
  FrameGround ground;
  const double markers[] = {10, 20, -10, 20};
  ground.SetMarkers(1, markers, 2);
  ground.Record(kMap, 1, kGlobe);
  std::vector<double> positions = Positions(ground, 1, 1);
  CHECK(positions.size() == 6);
  CHECK(positions[0] == 40 && positions[1] == 30 && positions[2] == 110);
  CHECK(std::isnan(positions[3]) && std::isnan(positions[4]));
  CHECK(positions[5] == 90);
  CHECK(Projects(ground, 1, 10, 20, {40, 30, 110}));
  GroundPoint point;
  CHECK(ground.Project(1, -10, 20, &point));
  CHECK(std::isnan(point.x) && std::isnan(point.y) && point.elevation == 90);
}

TEST(FrameGroundAsksForOcclusionOnlyOnAGlobe) {
  fake_projection::Reset();
  FrameGround ground;
  const double markers[] = {-10, 20};
  ground.SetMarkers(1, markers, 1);
  ground.Record(kMap, 1, {});
  CHECK((Positions(ground, 1, 1) == std::vector<double>{40, -30, 90}));
  CHECK(Projects(ground, 1, -10, 20, {40, -30, 90}));
  CHECK(Fake().occlusion_queries == 0);
  // A frame that blends a globe into Mercator draws a globe.
  ground.Record(kMap, 2, ViewOf(MLN_PROJECTION_TYPE_GLOBE,
                                MLN_PROJECTION_TYPE_MERCATOR));
  CHECK(std::isnan(Positions(ground, 2, 1)[0]));
  ground.Record(kMap, 3, ViewOf(MLN_PROJECTION_TYPE_MERCATOR,
                                MLN_PROJECTION_TYPE_GLOBE));
  CHECK(std::isnan(Positions(ground, 3, 1)[0]));
}

TEST(FrameGroundFailsWhenTheOcclusionQueryFails) {
  fake_projection::Reset();
  FrameGround ground;
  const double markers[] = {10, 20, 11, 21};
  ground.SetMarkers(1, markers, 2);
  Fake().location_occluded = MLN_STATUS_NATIVE_ERROR;
  ground.Record(kMap, 1, kGlobe);
  CHECK(Positions(ground, 1, 1).empty());
  GroundPoint point;
  CHECK(!ground.Project(1, 10, 20, &point));
}

TEST(FrameGroundGivesNoCoordinateOutsideTheGlobe) {
  fake_projection::Reset();
  Fake().globe_edge_x = 50;
  FrameGround ground;
  ground.Record(kMap, 1, kGlobe);
  double latitude = 0;
  double longitude = 0;
  CHECK(ground.Unproject(1, 40, 30, &latitude, &longitude));
  CHECK(latitude == 10 && longitude == 20);
  // Within 1 logical pixel of the edge, the position is on the globe.
  CHECK(ground.Unproject(1, 50.9, 30, &latitude, &longitude));
  CHECK(!ground.Unproject(1, 51.1, 30, &latitude, &longitude));
  Fake().pixel_for_lat_lng = MLN_STATUS_INVALID_ARGUMENT;
  CHECK(!ground.Unproject(1, 40, 30, &latitude, &longitude));
  Fake().pixel_for_lat_lng = MLN_STATUS_OK;
  // Mercator has no edge to check.
  ground.Record(kMap, 2, {});
  CHECK(ground.Unproject(2, 60, 30, &latitude, &longitude));
  CHECK(longitude == 25);
}

}  // namespace
