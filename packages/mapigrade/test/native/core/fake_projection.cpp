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

}  // namespace

mln_status mln_view_converter_create(mln_map map, const mln_map_view*,
                                     mln_view_converter* out_converter,
                                     mln_diagnostic*) noexcept {
  if (Fake().create != MLN_STATUS_OK) return Fake().create;
  Fake().maps.push_back(map);
  *out_converter = Fake().maps.size();
  return MLN_STATUS_OK;
}

mln_status mln_handle_dispose(uint64_t converter, mln_diagnostic*) noexcept {
  Fake().released.push_back(converter);
  return MLN_STATUS_OK;
}

mln_status mln_view_converter_pixels_for_lat_lngs(
    mln_view_converter, const mln_lat_lng* coordinates, size_t coordinate_count,
    mln_screen_point* out_points, mln_diagnostic*) noexcept {
  if (Fake().pixels_for_lat_lngs != MLN_STATUS_OK) {
    return Fake().pixels_for_lat_lngs;
  }
  for (size_t i = 0; i < coordinate_count; ++i) {
    out_points[i] = PixelFor(coordinates[i]);
  }
  return MLN_STATUS_OK;
}

mln_status mln_view_converter_lat_lngs_for_pixels(
    mln_view_converter, const mln_screen_point* points, size_t point_count,
    bool wrapped, mln_lat_lng* out_coordinates, mln_diagnostic*) noexcept {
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

mln_status mln_view_converter_get_location_info(
    mln_view_converter, const mln_lat_lng* coordinate,
    mln_view_location_info_fields fields, mln_view_location_info* out_result,
    mln_diagnostic*) noexcept {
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
