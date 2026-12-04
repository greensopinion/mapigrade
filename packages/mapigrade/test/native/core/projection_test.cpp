// Tests of projection.h.
#include <array>
#include <cmath>
#include <optional>

#include "check.h"
#include "projection.h"

using map_texture::Camera;
using map_texture::RenderedView;
using map_texture::ScreenPoint;
using map_texture::WorldPoint;

namespace {

// Expected values are those of `mercator` and `screenPosition` in
// lib/src/camera_projection.dart for the same inputs.
struct ProjectionCase {
  Camera camera;
  double width;
  double height;
  double latitude;
  double longitude;
  WorldPoint world;
  double x;
  double y;
};

constexpr double kTolerance = 1e-6;

void CheckProjection(const ProjectionCase& c, WorldPoint world) {
  auto p = map_texture::ScreenPosition(c.camera, c.width, c.height, world);
  CHECK(std::abs(p.x - c.x) < kTolerance);
  CHECK(std::abs(p.y - c.y) < kTolerance);
}

const ProjectionCase kProjectionCases[] = {
    {{48.2, 16.37, 12.5, 0}, 400, 800, 48.21, 16.35,
     {0.54541666666666666, 0.34674085655246356},
     35.232177735582752, 276.38718722981423},
    {{48.2, 16.37, 14, 30}, 390, 844, 48.205, 16.375,
     {0.54548611111111112, 0.34676169713161131},
     208.49608082320015, 212.35900880028581},
    {{80, -20, 9.25, -45}, 1024, 768, 80.02, -19.9,
     {0.44472222222222219, 0.11193914916789455},
     643.82655564601578, 374.63786095412877},
    {{-17, 179.9, 10, 0}, 800, 600, -17.01, 179.95,
     {0.99986111111111109, 0.54795978365423492},
     472.81777777778916, 315.22939639136894},
};

TEST(MercatorMatchesDart) {
  for (const ProjectionCase& c : kProjectionCases) {
    WorldPoint w = map_texture::Mercator(c.latitude, c.longitude);
    CHECK(std::abs(w.x - c.world.x) < 1e-15);
    CHECK(std::abs(w.y - c.world.y) < 1e-15);
  }
}

TEST(ScreenPositionMatchesDart) {
  for (const ProjectionCase& c : kProjectionCases) CheckProjection(c, c.world);
}

TEST(ScreenPositionWrapsAcrossTheAntimeridian) {
  // 180.05 degrees east of the camera at 179.9 is -179.95: Dart places the
  // unwrapped x 1.000138..., the native side must place either copy there.
  const ProjectionCase east = {{-17, 179.9, 10, 0}, 800, 600, -17.01, 180.05,
                               {1.0001388888888889, 0.54795978365423492},
                               618.45333333336748, 315.22939639136894};
  CheckProjection(east, east.world);
  CheckProjection(east, {east.world.x - 1, east.world.y});
  CheckProjection(east, {east.world.x + 1, east.world.y});
}

TEST(ScreenBoundsContainRotatedCorners) {
  // At a bearing of 45 degrees, a square of side 2 around the center spans
  // 2 * sqrt(2) on each axis.
  Camera camera{0, 0, 3, 45};
  double half = 1 / map_texture::WorldSize(3);
  WorldPoint center = map_texture::Mercator(0, 0);
  WorldPoint corners[4] = {{center.x - half, center.y - half},
                           {center.x + half, center.y - half},
                           {center.x + half, center.y + half},
                           {center.x - half, center.y + half}};
  auto box = map_texture::ScreenBounds(camera, 100, 100, corners);
  CHECK(std::abs(box.min.x - (50 - std::sqrt(2.0))) < kTolerance);
  CHECK(std::abs(box.max.x - (50 + std::sqrt(2.0))) < kTolerance);
  CHECK(std::abs(box.min.y - (50 - std::sqrt(2.0))) < kTolerance);
  CHECK(std::abs(box.max.y - (50 + std::sqrt(2.0))) < kTolerance);
}

// A column-major matrix with clip x = 2x - 1, clip y = 1 - 2y and clip w = 1,
// so that a frame draws world (x, y) at (x * width, y * height).
std::array<double, 16> WorldToScreenFractionMatrix() {
  std::array<double, 16> m{};
  m[0] = 2;
  m[12] = -1;
  m[5] = -2;
  m[13] = 1;
  m[15] = 1;
  return m;
}

bool Near(ScreenPoint p, double x, double y) {
  return std::abs(p.x - x) < kTolerance && std::abs(p.y - y) < kTolerance;
}

TEST(MatrixScreenPositionUsesTheMatrix) {
  auto m = WorldToScreenFractionMatrix();
  auto p = map_texture::MatrixScreenPosition(m, 200, 100, 0.5, {0.25, 0.75});
  CHECK(p && Near(*p, 50, 75));
  // The copy of the point nearest the center x 0.9 is at x 1.05.
  auto wrapped = map_texture::MatrixScreenPosition(m, 200, 100, 0.9, {0.05, 0.5});
  CHECK(wrapped && Near(*wrapped, 210, 50));
  // And the copy nearest 0.1 of x 0.95 is at -0.05.
  auto west = map_texture::MatrixScreenPosition(m, 200, 100, 0.1, {0.95, 0.5});
  CHECK(west && Near(*west, -10, 50));
}

TEST(MatrixScreenPositionIsNothingBehindTheCamera) {
  auto m = WorldToScreenFractionMatrix();
  m[15] = -1;
  CHECK(!map_texture::MatrixScreenPosition(m, 200, 100, 0.5, {0.5, 0.5}));
  m[15] = 0;
  CHECK(!map_texture::MatrixScreenPosition(m, 200, 100, 0.5, {0.5, 0.5}));
}

TEST(MatrixScreenBoundsContainTheCorners) {
  RenderedView view{{0, 0, 3, 0}, 200, 100, WorldToScreenFractionMatrix()};
  const WorldPoint corners[4] = {{0.5, 0.2}, {0.4, 0.6}, {0.7, 0.3}, {0.6, 0.1}};
  auto box = map_texture::MatrixScreenBounds(view, corners);
  CHECK(box && Near(box->min, 80, 10) && Near(box->max, 140, 60));
}

TEST(MatrixScreenBoundsAreNothingWithACornerBehindTheCamera) {
  // Clip w = x - 0.45: corners west of x 0.45 are behind the camera.
  RenderedView view{{0, 0, 3, 0}, 200, 100, WorldToScreenFractionMatrix()};
  view.matrix[3] = 1;
  view.matrix[15] = -0.45;
  const WorldPoint in_front[4] = {{0.5, 0.2}, {0.6, 0.2}, {0.6, 0.3}, {0.5, 0.3}};
  CHECK(map_texture::MatrixScreenBounds(view, in_front).has_value());
  const WorldPoint one_behind[4] = {{0.5, 0.2}, {0.6, 0.2}, {0.6, 0.3}, {0.4, 0.3}};
  CHECK(!map_texture::MatrixScreenBounds(view, one_behind));
}

}  // namespace
