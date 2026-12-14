// Conversions on the ground that a rendered frame draws, terrain included, and
// the positions of the registered markers in each frame (designs D261 to D265
// of the terrain-markers change). On a globe, a coordinate that the globe hides
// has NaN as its x and y (design D434 of the globe-markers change).
#pragma once

#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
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
    mln_view_converter converter = ConverterLocked(entry);
    if (converter == MLN_HANDLE_NULL) return;
    for (const auto& [list, markers] : markers_) {
      Positions& out = entry.positions[list];
      out.version = markers.version;
      size_t count = markers.coordinates.size();
      std::vector<mln_screen_point> points(count);
      if (mln_view_converter_pixels_for_lat_lngs(
              converter, markers.coordinates.data(), count, points.data(),
              nullptr) != MLN_STATUS_OK) {
        entry.positions.erase(list);
        continue;
      }
      out.points.resize(count);
      bool failed = false;
      for (size_t i = 0; i < count && !failed; ++i) {
        out.points[i] = {points[i].x, points[i].y, 0};
        failed = !ReadLocationLocked(entry, converter, markers.coordinates[i],
                                     &out.points[i]);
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
    mln_view_converter converter = ConverterLocked(*entry);
    if (converter == MLN_HANDLE_NULL) return false;
    mln_lat_lng coordinate{latitude, longitude};
    mln_screen_point point{};
    if (mln_view_converter_pixels_for_lat_lngs(converter, &coordinate, 1,
                                               &point, nullptr) !=
        MLN_STATUS_OK) {
      return false;
    }
    *out = {point.x, point.y, 0};
    return ReadLocationLocked(*entry, converter, coordinate, out);
  }

  // Any thread. The coordinate on frame `frame_id`'s ground at a logical
  // position. False if the frame isn't kept or the projection finds none, as
  // outside a globe (design D436 of the globe-markers change).
  bool Unproject(uint64_t frame_id, double x, double y, double* out_latitude,
                 double* out_longitude) {
    std::lock_guard lock(mutex_);
    Entry* entry = FindLocked(frame_id);
    if (entry == nullptr) return false;
    mln_view_converter converter = ConverterLocked(*entry);
    if (converter == MLN_HANDLE_NULL) return false;
    mln_screen_point point{x, y};
    mln_lat_lng coordinate{};
    if (mln_view_converter_lat_lngs_for_pixels(converter, &point, 1,
                                               /*wrapped=*/true, &coordinate,
                                               nullptr) != MLN_STATUS_OK) {
      return false;
    }
    // Outside a globe, the FFI gives a coordinate on the globe's edge.
    if (IsGlobe(entry->view)) {
      mln_screen_point back{};
      if (mln_view_converter_pixels_for_lat_lngs(converter, &coordinate, 1,
                                                 &back, nullptr) !=
              MLN_STATUS_OK ||
          std::hypot(back.x - x, back.y - y) > 1) {
        return false;
      }
    }
    *out_latitude = coordinate.latitude;
    *out_longitude = coordinate.longitude;
    return true;
  }

  int ConvertersCreatedForTesting() {
    std::lock_guard lock(mutex_);
    return converters_created_;
  }

  // Disposes the kept converters, before the map is released.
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
    mln_view_converter converter = MLN_HANDLE_NULL;
    std::map<int64_t, Positions> positions;
  };

  Entry* FindLocked(uint64_t frame_id) {
    if (frame_id == 0) return nullptr;
    Entry& entry = frames_[frame_id % kFrames];
    if (entry.frame_id == frame_id) return &entry;
    return displayed_.frame_id == frame_id ? &displayed_ : nullptr;
  }

  mln_view_converter ConverterLocked(Entry& entry) {
    if (entry.converter == MLN_HANDLE_NULL) {
      // The FFI writes only into a variable that holds the null handle.
      mln_view_converter converter = MLN_HANDLE_NULL;
      if (mln_view_converter_create(entry.map, &entry.view, &converter,
                                    nullptr) == MLN_STATUS_OK) {
        entry.converter = converter;
        ++converters_created_;
      }
    }
    return entry.converter;
  }

  // An empty projection name means Mercator.
  static bool IsMercator(const char* name) {
    return name[0] == '\0' || std::strcmp(name, "mercator") == 0;
  }

  static bool IsGlobe(const mln_map_view& view) {
    return !IsMercator(view.projection.from) || !IsMercator(view.projection.to);
  }

  // Sets `point`'s elevation to the drawn ground's at `coordinate`, and its x
  // and y to NaN when the globe hides the coordinate. False if the query fails.
  static bool ReadLocationLocked(const Entry& entry,
                                 mln_view_converter converter,
                                 mln_lat_lng coordinate, GroundPoint* point) {
    mln_view_location_info_fields fields =
        MLN_VIEW_LOCATION_INFO_TERRAIN_ELEVATION;
    if (IsGlobe(entry.view)) fields |= MLN_VIEW_LOCATION_INFO_OCCLUDED;
    mln_view_location_info info{};
    info.size = sizeof(info);
    if (mln_view_converter_get_location_info(converter, &coordinate, fields,
                                             &info, nullptr) != MLN_STATUS_OK) {
      return false;
    }
    if ((info.fields & MLN_VIEW_LOCATION_INFO_TERRAIN_ELEVATION) != 0) {
      point->elevation = info.elevation_meters;
    }
    if ((info.fields & MLN_VIEW_LOCATION_INFO_OCCLUDED) != 0 && info.occluded) {
      point->x = std::numeric_limits<double>::quiet_NaN();
      point->y = std::numeric_limits<double>::quiet_NaN();
    }
    return true;
  }

  static void ReleaseLocked(Entry& entry) {
    if (entry.converter != MLN_HANDLE_NULL) {
      mln_handle_dispose(entry.converter, nullptr);
      entry.converter = MLN_HANDLE_NULL;
    }
  }

  std::mutex mutex_;
  std::map<int64_t, Markers> markers_;
  int64_t next_version_ = 0;
  int converters_created_ = 0;
  std::array<Entry, kFrames> frames_{};
  uint64_t displayed_id_ = 0;
  // The displayed frame, after a newer frame took its entry in `frames_`.
  Entry displayed_{};
};

}  // namespace map_texture
