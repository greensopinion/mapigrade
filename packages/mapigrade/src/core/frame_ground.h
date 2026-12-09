// Conversions on the ground that a rendered frame draws, terrain included, and
// the positions of the registered markers in each frame (designs D261 to D265
// of the terrain-markers change). On a globe, a coordinate that the globe hides
// has NaN as its x and y (design D434 of the globe-markers change).
#pragma once

#include <array>
#include <cmath>
#include <cstdint>
#include <limits>
#include <map>
#include <mutex>
#include <utility>
#include <vector>

#include "mln.h"

namespace map_texture {

struct GroundPoint {
  double x = 0;
  double y = 0;
  // Meters above sea level of the drawn ground, with the terrain's
  // exaggeration; 0 without terrain.
  double elevation = 0;
};

class FrameGround {
 public:
  // The last rendered frames, which are kept besides the displayed one. More
  // than the display slots, so that a frame is still kept when Dart chooses it.
  static constexpr int kFrames = 8;

  FrameGround() = default;
  FrameGround(const FrameGround&) = delete;
  FrameGround& operator=(const FrameGround&) = delete;
  ~FrameGround() { Clear(); }

  // Any thread. Replaces the coordinates of marker list `list`, as latitude
  // and longitude pairs; an empty list removes it. Returns the list's new
  // version, which the positions of the frames rendered after it carry.
  int64_t SetMarkers(int64_t list, const double* lat_lngs, int count) {
    std::lock_guard lock(mutex_);
    int64_t version = ++next_version_;
    if (count <= 0) {
      markers_.erase(list);
      return version;
    }
    auto& markers = markers_[list];
    markers.version = version;
    markers.coordinates.resize(count);
    for (int i = 0; i < count; ++i) {
      markers.coordinates[i] = {lat_lngs[2 * i], lat_lngs[2 * i + 1]};
    }
    return version;
  }

  // Any thread. Keeps frame `frame_id`, which Dart displays, until Dart
  // displays another, however many frames the map renders meanwhile.
  void SetDisplayed(uint64_t frame_id) {
    std::lock_guard lock(mutex_);
    displayed_id_ = frame_id;
  }

  // Map thread, after a frame rendered. Keeps the frame's view and, if marker
  // lists are registered, computes their positions on the frame's ground.
  void Record(mln_map map, uint64_t frame_id, const mln_map_view& view) {
    std::lock_guard lock(mutex_);
    Entry& entry = frames_[frame_id % kFrames];
    if (entry.frame_id != 0 && entry.frame_id == displayed_id_) {
      std::swap(entry, displayed_);
    }
    ReleaseLocked(entry);
    entry.frame_id = frame_id;
    entry.map = map;
    entry.view = view;
    entry.positions.clear();
    if (markers_.empty()) return;
    mln_map_projection projection = ProjectionLocked(entry);
    if (projection == MLN_HANDLE_NULL) return;
    for (const auto& [list, markers] : markers_) {
      Positions& out = entry.positions[list];
      out.version = markers.version;
      size_t count = markers.coordinates.size();
      std::vector<mln_screen_point> points(count);
      if (mln_map_projection_pixels_for_lat_lngs(
              projection, markers.coordinates.data(), count, points.data(),
              nullptr) != MLN_STATUS_OK) {
        entry.positions.erase(list);
        continue;
      }
      out.points.resize(count);
      bool failed = false;
      for (size_t i = 0; i < count && !failed; ++i) {
        out.points[i] = {points[i].x, points[i].y,
                         ElevationLocked(projection, markers.coordinates[i])};
        failed = !HideIfOccludedLocked(entry, projection,
                                       markers.coordinates[i], &out.points[i]);
      }
      if (failed) entry.positions.erase(list);
    }
  }

  // Any thread. Writes the positions of marker list `list` in frame
  // `frame_id`, three doubles per marker (x, y, elevation), and the list
  // version they were computed for. Returns false if the frame isn't kept or
  // has no positions for the list, or if `capacity` is too small.
  bool MarkerPositions(uint64_t frame_id, int64_t list, double* out,
                       int capacity, int* out_count, int64_t* out_version) {
    std::lock_guard lock(mutex_);
    Entry* entry = FindLocked(frame_id);
    if (entry == nullptr) return false;
    auto it = entry->positions.find(list);
    if (it == entry->positions.end()) return false;
    const auto& points = it->second.points;
    if (static_cast<int>(points.size()) > capacity) return false;
    for (size_t i = 0; i < points.size(); ++i) {
      out[3 * i] = points[i].x;
      out[3 * i + 1] = points[i].y;
      out[3 * i + 2] = points[i].elevation;
    }
    *out_count = static_cast<int>(points.size());
    *out_version = it->second.version;
    return true;
  }

  // Any thread. The position of a coordinate on frame `frame_id`'s ground and
  // the ground's elevation there. False if the frame isn't kept or the
  // projection fails.
  bool Project(uint64_t frame_id, double latitude, double longitude,
               GroundPoint* out) {
    std::lock_guard lock(mutex_);
    Entry* entry = FindLocked(frame_id);
    if (entry == nullptr) return false;
    mln_map_projection projection = ProjectionLocked(*entry);
    if (projection == MLN_HANDLE_NULL) return false;
    mln_lat_lng coordinate{latitude, longitude};
    mln_screen_point point{};
    if (mln_map_projection_pixel_for_lat_lng(projection, coordinate, &point,
                                             nullptr) != MLN_STATUS_OK) {
      return false;
    }
    *out = {point.x, point.y, ElevationLocked(projection, coordinate)};
    return HideIfOccludedLocked(*entry, projection, coordinate, out);
  }

  // Any thread. The coordinate on frame `frame_id`'s ground at a logical
  // position. False if the frame isn't kept or the projection finds none, as
  // outside a globe (design D436 of the globe-markers change).
  bool Unproject(uint64_t frame_id, double x, double y, double* out_latitude,
                 double* out_longitude) {
    std::lock_guard lock(mutex_);
    Entry* entry = FindLocked(frame_id);
    if (entry == nullptr) return false;
    mln_map_projection projection = ProjectionLocked(*entry);
    if (projection == MLN_HANDLE_NULL) return false;
    mln_lat_lng coordinate{};
    if (mln_map_projection_lat_lng_for_pixel(
            projection, mln_screen_point{x, y}, &coordinate, nullptr) !=
        MLN_STATUS_OK) {
      return false;
    }
    // Outside a globe, the FFI gives a coordinate on the globe's edge.
    if (IsGlobe(entry->view)) {
      mln_screen_point back{};
      if (mln_map_projection_pixel_for_lat_lng(projection, coordinate, &back,
                                               nullptr) != MLN_STATUS_OK ||
          std::hypot(back.x - x, back.y - y) > 1) {
        return false;
      }
    }
    *out_latitude = coordinate.latitude;
    *out_longitude = coordinate.longitude;
    return true;
  }

  int ProjectionsCreatedForTesting() {
    std::lock_guard lock(mutex_);
    return projections_created_;
  }

  // Releases the kept projections, before the map is released.
  void Clear() {
    std::lock_guard lock(mutex_);
    for (Entry& entry : frames_) {
      ReleaseLocked(entry);
      entry = Entry{};
    }
    ReleaseLocked(displayed_);
    displayed_ = Entry{};
  }

 private:
  struct Markers {
    int64_t version = 0;
    std::vector<mln_lat_lng> coordinates;
  };
  struct Positions {
    int64_t version = 0;
    std::vector<GroundPoint> points;
  };
  struct Entry {
    uint64_t frame_id = 0;
    mln_map map = MLN_HANDLE_NULL;
    mln_map_view view{};
    mln_map_projection projection = MLN_HANDLE_NULL;
    std::map<int64_t, Positions> positions;
  };

  Entry* FindLocked(uint64_t frame_id) {
    if (frame_id == 0) return nullptr;
    Entry& entry = frames_[frame_id % kFrames];
    if (entry.frame_id == frame_id) return &entry;
    return displayed_.frame_id == frame_id ? &displayed_ : nullptr;
  }

  mln_map_projection ProjectionLocked(Entry& entry) {
    if (entry.projection == MLN_HANDLE_NULL) {
      // The FFI writes only into a variable that holds the null handle.
      mln_map_projection projection = MLN_HANDLE_NULL;
      if (mln_map_projection_create(entry.map, &entry.view, &projection,
                                    nullptr) == MLN_STATUS_OK) {
        entry.projection = projection;
        ++projections_created_;
      }
    }
    return entry.projection;
  }

  static bool IsGlobe(const mln_map_view& view) {
    return view.projection.from != MLN_PROJECTION_TYPE_MERCATOR ||
           view.projection.to != MLN_PROJECTION_TYPE_MERCATOR;
  }

  // Sets `point`'s x and y to NaN when the globe hides `coordinate`. False if
  // the query fails.
  static bool HideIfOccludedLocked(const Entry& entry,
                                   mln_map_projection projection,
                                   mln_lat_lng coordinate, GroundPoint* point) {
    if (!IsGlobe(entry.view)) return true;
    bool occluded = false;
    if (mln_map_projection_is_location_occluded(projection, coordinate,
                                                &occluded, nullptr) !=
        MLN_STATUS_OK) {
      return false;
    }
    if (occluded) {
      point->x = std::numeric_limits<double>::quiet_NaN();
      point->y = std::numeric_limits<double>::quiet_NaN();
    }
    return true;
  }

  static double ElevationLocked(mln_map_projection projection,
                                mln_lat_lng coordinate) {
    mln_map_projection_terrain_elevation_result result{};
    result.size = sizeof(result);
    if (mln_map_projection_get_terrain_elevation(projection, coordinate,
                                                 &result, nullptr) !=
            MLN_STATUS_OK ||
        !result.has_elevation) {
      return 0;
    }
    return result.elevation_meters;
  }

  static void ReleaseLocked(Entry& entry) {
    if (entry.projection != MLN_HANDLE_NULL) {
      mln_map_projection_release(entry.projection);
      entry.projection = MLN_HANDLE_NULL;
    }
  }

  std::mutex mutex_;
  std::map<int64_t, Markers> markers_;
  int64_t next_version_ = 0;
  int projections_created_ = 0;
  std::array<Entry, kFrames> frames_{};
  uint64_t displayed_id_ = 0;
  // The displayed frame, after a newer frame took its entry in `frames_`.
  Entry displayed_{};
};

}  // namespace map_texture
