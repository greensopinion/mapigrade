#include "fake_projection.h"

#include <algorithm>
#include <cmath>

namespace fake_projection {

State& Fake() {
  static State state;
  return state;
}

void Reset() { Fake() = State{}; }

}  // namespace fake_projection

using fake_projection::Fake;

namespace {

mln_screen_point PixelFor(mln_lat_lng coordinate) {
  return {2 * coordinate.longitude, 3 * coordinate.latitude};
}

void Called(mln_map map, const mln_map_view* view) {
  Fake().maps.push_back(map);
  Fake().zooms.push_back(view != nullptr ? view->camera.zoom : -1);
}

}  // namespace

mln_status mln_map_pixels_for_lat_lngs(mln_map map, const mln_map_view* view,
                                       const mln_lat_lng* coordinates,
                                       size_t coordinate_count,
                                       mln_screen_point* out_points,
                                       mln_diagnostic*) noexcept {
  Called(map, view);
  if (Fake().pixels_for_lat_lngs != MLN_STATUS_OK) {
    return Fake().pixels_for_lat_lngs;
  }
  for (size_t i = 0; i < coordinate_count; ++i) {
    out_points[i] = PixelFor(coordinates[i]);
  }
  return MLN_STATUS_OK;
}

mln_status mln_map_lat_lngs_for_pixels(mln_map map, const mln_map_view* view,
                                       const mln_screen_point* points,
                                       size_t point_count, bool wrapped,
                                       mln_lat_lng* out_coordinates,
                                       mln_diagnostic*) noexcept {
  Called(map, view);
  if (Fake().lat_lngs_for_pixels != MLN_STATUS_OK) {
    return Fake().lat_lngs_for_pixels;
  }
  for (size_t i = 0; i < point_count; ++i) {
    double x = std::min(points[i].x, Fake().globe_edge_x);
    double longitude = wrapped ? std::remainder(x / 2, 360) : x / 2;
    out_coordinates[i] = {points[i].y / 3, longitude};
  }
  return MLN_STATUS_OK;
}

mln_status mln_map_get_location_info(mln_map map, const mln_map_view* view,
                                     const mln_lat_lng* coordinate,
                                     mln_view_location_info_fields fields,
                                     mln_view_location_info* out_result,
                                     mln_diagnostic*) noexcept {
  Called(map, view);
  if ((fields & MLN_VIEW_LOCATION_INFO_OCCLUDED) != 0) {
    ++Fake().occlusion_queries;
    out_result->fields |= MLN_VIEW_LOCATION_INFO_OCCLUDED;
    out_result->occluded = coordinate->latitude < 0;
  }
  if (Fake().location_info != MLN_STATUS_OK) return Fake().location_info;
  if ((fields & MLN_VIEW_LOCATION_INFO_TERRAIN_ELEVATION) != 0 &&
      Fake().has_elevation) {
    out_result->fields |= MLN_VIEW_LOCATION_INFO_TERRAIN_ELEVATION;
    out_result->elevation_meters = 100 + coordinate->latitude;
  }
  return MLN_STATUS_OK;
}
