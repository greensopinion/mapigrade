// The fakes of the map's conversion and location functions, which FrameGround
// calls, in fake_projection.cpp (design D311 of the extract-core-units
// change). A view draws coordinate (latitude, longitude) at (2 * longitude,
// 3 * latitude), and its terrain at 100 + latitude meters. Its globe hides the
// coordinates south of the equator, and its position of a coordinate takes the
// x of a position at most `globe_edge_x`, as the FFI does outside a globe.
#pragma once

#include <limits>
#include <vector>

#include "mln.h"

namespace fake_projection {

struct State {
  mln_status pixels_for_lat_lngs = MLN_STATUS_OK;
  mln_status lat_lngs_for_pixels = MLN_STATUS_OK;
  mln_status location_info = MLN_STATUS_OK;
  bool has_elevation = true;
  double globe_edge_x = std::numeric_limits<double>::infinity();
  int occlusion_queries = 0;

  // The map and the view's zoom of each call, in order.
  std::vector<mln_map> maps;
  std::vector<double> zooms;
};

// The state of the fakes; Reset() restores the initial state.
State& Fake();
void Reset();

}  // namespace fake_projection
