// The fakes of the mln_map_projection_* functions that FrameGround calls, in
// fake_projection.cpp (design D311 of the extract-core-units change). A
// projection draws coordinate (latitude, longitude) at (2 * longitude,
// 3 * latitude), and its terrain at 100 + latitude meters.
#pragma once

#include <vector>

#include "mln.h"

namespace fake_projection {

struct State {
  mln_status create = MLN_STATUS_OK;
  mln_status pixel_for_lat_lng = MLN_STATUS_OK;
  mln_status pixels_for_lat_lngs = MLN_STATUS_OK;
  mln_status lat_lng_for_pixel = MLN_STATUS_OK;
  mln_status terrain_elevation = MLN_STATUS_OK;
  bool has_elevation = true;

  // The map of each created projection, and the projections in the order of
  // their creation and release. A projection is its index in `maps` plus 1.
  std::vector<mln_map> maps;
  std::vector<mln_map_projection> released;
};

// The state of the fakes; Reset() restores the initial state.
State& Fake();
void Reset();

}  // namespace fake_projection
