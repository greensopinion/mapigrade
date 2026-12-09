#include "fake_projection.h"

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

mln_status mln_map_projection_create(mln_map map, const mln_map_view*,
                                     mln_map_projection* out_projection,
                                     mln_diagnostic*) noexcept {
  if (Fake().create != MLN_STATUS_OK) return Fake().create;
  Fake().maps.push_back(map);
  *out_projection = Fake().maps.size();
  return MLN_STATUS_OK;
}

void mln_map_projection_release(mln_map_projection projection) noexcept {
  Fake().released.push_back(projection);
}

mln_status mln_map_projection_pixel_for_lat_lng(mln_map_projection,
                                                mln_lat_lng coordinate,
                                                mln_screen_point* out_point,
                                                mln_diagnostic*) noexcept {
  if (Fake().pixel_for_lat_lng != MLN_STATUS_OK) return Fake().pixel_for_lat_lng;
  *out_point = PixelFor(coordinate);
  return MLN_STATUS_OK;
}

mln_status mln_map_projection_pixels_for_lat_lngs(
    mln_map_projection, const mln_lat_lng* coordinates, size_t coordinate_count,
    mln_screen_point* out_points, mln_diagnostic*) noexcept {
  if (Fake().pixels_for_lat_lngs != MLN_STATUS_OK) {
    return Fake().pixels_for_lat_lngs;
  }
  for (size_t i = 0; i < coordinate_count; ++i) {
    out_points[i] = PixelFor(coordinates[i]);
  }
  return MLN_STATUS_OK;
}

mln_status mln_map_projection_lat_lng_for_pixel(mln_map_projection,
                                                mln_screen_point point,
                                                mln_lat_lng* out_coordinate,
                                                mln_diagnostic*) noexcept {
  if (Fake().lat_lng_for_pixel != MLN_STATUS_OK) return Fake().lat_lng_for_pixel;
  double x = point.x < Fake().globe_edge_x ? point.x : Fake().globe_edge_x;
  *out_coordinate = {point.y / 3, x / 2};
  return MLN_STATUS_OK;
}

mln_status mln_map_projection_get_terrain_elevation(
    mln_map_projection, mln_lat_lng coordinate,
    mln_map_projection_terrain_elevation_result* out_result,
    mln_diagnostic*) noexcept {
  if (Fake().terrain_elevation != MLN_STATUS_OK) return Fake().terrain_elevation;
  out_result->has_elevation = Fake().has_elevation;
  out_result->elevation_meters = Fake().has_elevation ? 100 + coordinate.latitude : 0;
  return MLN_STATUS_OK;
}

mln_status mln_map_projection_is_location_occluded(mln_map_projection,
                                                   mln_lat_lng coordinate,
                                                   bool* out_occluded,
                                                   mln_diagnostic*) noexcept {
  ++Fake().occlusion_queries;
  if (Fake().location_occluded != MLN_STATUS_OK) return Fake().location_occluded;
  *out_occluded = coordinate.latitude < 0;
  return MLN_STATUS_OK;
}
