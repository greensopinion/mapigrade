// Overlays: the sources, style layers and style images that Dart adds to the
// map's style (design D198 of the add-mapigrade-polyline-layer change, D333 of
// the add-style-overlay change), and the pure parts of installing them among
// the style's layers (D199): the anchor of a placement, the plan of the layer
// commands that put the overlays' layers at their anchors, and the parsing of
// JSON at the C ABI boundary.
//
// Nothing here calls MapLibre, so core_tests covers it.
#pragma once

#include <algorithm>
#include <compare>
#include <cstdint>
#include <map>
#include <optional>
#include <set>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace map_texture {

// The values of `kind` of map_texture_overlay_set_source().
enum class SourceKind : int32_t {
  // A source of any type, replaced when its JSON changes.
  kJson = 0,
  // A GeoJSON source whose JSON has empty data, and whose data is set apart
  // from it (design D335).
  kGeoJson = 1,
};
inline constexpr int32_t kLastSourceKind =
    static_cast<int32_t>(SourceKind::kGeoJson);

// The `status` of MAP_TEXTURE_EVENT_OVERLAY_FAILED (design D341).
enum class OverlayFailure : int32_t {
  kIdConflict = 0,
  kSourceMissing = 1,
  kAnchorMissing = 2,
  kRejected = 3,
};

// The values of `placement_kind` of map_texture_overlay_set_layers().
enum class PlacementKind : int32_t {
  kBelowLabels = 0,
  kBelowLayer = 1,
  kTop = 2,
};
inline constexpr int32_t kLastPlacementKind =
    static_cast<int32_t>(PlacementKind::kTop);

struct Placement {
  PlacementKind kind = PlacementKind::kBelowLabels;
  // Set for kBelowLayer.
  std::string below_layer_id;

  bool operator==(const Placement&) const = default;
};

// Overlays at the same anchor are drawn in increasing order key: the child's
// index among the map layer's children, then the registration sequence
// (design D200).
struct OrderKey {
  int64_t child = 0;
  int64_t seq = 0;

  auto operator<=>(const OrderKey&) const = default;
};

// One entry of mln_map_list_style_layers().
struct StyleLayer {
  std::string id;
  std::string type;

  bool operator==(const StyleLayer&) const = default;
};

// Where an overlay's layers go: before the layer `before`, or on top when
// `before` is empty. `missing` is set when a kBelowLayer ID isn't in the
// style.
struct Anchor {
  std::string before;
  bool missing = false;

  bool operator==(const Anchor&) const = default;
};

// The anchor of `placement` in `style`, the style's own layers in style
// order, without the layers that overlays added (design D199).
inline Anchor ComputeAnchor(const std::vector<StyleLayer>& style,
                            const Placement& placement) {
  switch (placement.kind) {
    case PlacementKind::kTop:
      return {};
    case PlacementKind::kBelowLayer:
      for (const StyleLayer& layer : style) {
        if (layer.id == placement.below_layer_id) return {layer.id, false};
      }
      return {"", true};
    case PlacementKind::kBelowLabels:
      break;
  }
  // The layer after the last layer that isn't a symbol layer, or the first
  // layer when every layer is one; a fill-extrusion layer before it is the
  // anchor instead, so that 3D buildings are drawn above the overlay.
  if (style.empty()) return {};
  size_t next = 0;
  for (size_t i = 0; i < style.size(); ++i) {
    if (style[i].type != "symbol") next = i + 1;
  }
  for (size_t i = 0; i < next; ++i) {
    if (style[i].type == "fill-extrusion") return {style[i].id, false};
  }
  if (next == style.size()) return {};
  return {style[next].id, false};
}

// An overlay whose layers the map should have: its layer IDs in draw order.
struct OverlayLayout {
  int64_t id = 0;
  OrderKey order;
  Placement placement;
  std::vector<std::string> layer_ids;
};

// One layer command of a LayerPlan: add the layer `index` of the overlay
// `overlay`, or move it, before the layer `before`, or to the top when
// `before` is empty.
struct LayerStep {
  enum class Action { kAdd, kMove };
  Action action = Action::kAdd;
  int64_t overlay = 0;
  size_t index = 0;
  std::string id;
  std::string before;

  bool operator==(const LayerStep&) const = default;
};

struct LayerPlan {
  // In execution order. Each step's `before` names a style layer or a layer
  // that is in the style when the step runs.
  std::vector<LayerStep> steps;
  // Distinct kBelowLayer IDs that the style lacks, in the order of `overlays`.
  std::vector<std::string> missing_layer_ids;
};

// Plans the layer commands that put the layers of `overlays` at their anchors
// in `current`, the style's layer list, in order of the overlays' order keys,
// with a later key above an earlier one (design D199). `overlay_layers` are
// the IDs in `current` that overlays added, each a layer of `overlays`; every
// other entry is a layer of the style. A layer that `current` lacks is added,
// and a layer that isn't directly below the layer it belongs below is moved
// (design D338). The plan is idempotent: planned against the list it produces,
// it is empty.
inline LayerPlan PlanLayers(const std::vector<StyleLayer>& current,
                            const std::set<std::string>& overlay_layers,
                            const std::vector<OverlayLayout>& overlays) {
  LayerPlan plan;
  std::vector<StyleLayer> style;
  std::vector<std::string> ids;
  for (const StyleLayer& layer : current) {
    ids.push_back(layer.id);
    if (overlay_layers.count(layer.id) == 0) style.push_back(layer);
  }

  // The overlays of each anchor, in increasing order key.
  std::map<std::string, std::vector<const OverlayLayout*>> groups;
  std::set<std::string> missing;
  for (const OverlayLayout& overlay : overlays) {
    Anchor anchor = ComputeAnchor(style, overlay.placement);
    if (anchor.missing && missing.insert(overlay.placement.below_layer_id).second) {
      plan.missing_layer_ids.push_back(overlay.placement.below_layer_id);
    }
    groups[anchor.before].push_back(&overlay);
  }

  for (auto& [anchor, group] : groups) {
    std::stable_sort(group.begin(), group.end(),
                     [](const OverlayLayout* a, const OverlayLayout* b) {
                       return a->order < b->order;
                     });
    // From the top of the group down, each layer goes directly below the one
    // above it.
    std::string before = anchor;
    for (auto overlay = group.rbegin(); overlay != group.rend(); ++overlay) {
      const std::vector<std::string>& layers = (*overlay)->layer_ids;
      for (size_t i = layers.size(); i-- > 0;) {
        const std::string& id = layers[i];
        auto at = std::find(ids.begin(), ids.end(), id);
        bool present = at != ids.end();
        bool in_place =
            present && (before.empty() ? at + 1 == ids.end()
                                       : at + 1 != ids.end() && *(at + 1) == before);
        if (!in_place) {
          if (present) ids.erase(at);
          ids.insert(before.empty() ? ids.end()
                                    : std::find(ids.begin(), ids.end(), before),
                     id);
          plan.steps.push_back({present ? LayerStep::Action::kMove
                                        : LayerStep::Action::kAdd,
                                (*overlay)->id, i, id, before});
        }
        before = id;
      }
    }
  }
  return plan;
}

// JSON scanning for the arguments of the map_texture_overlay_* functions. The
// structure and the `id` and `source` members are read; nothing else is
// validated, MapLibre parses each source and layer when it is added.
namespace json {

inline size_t SkipSpace(std::string_view text, size_t pos) {
  while (pos < text.size() &&
         (text[pos] == ' ' || text[pos] == '\t' || text[pos] == '\n' ||
          text[pos] == '\r')) {
    ++pos;
  }
  return pos;
}

// The position after the string that starts at `pos` (a quote), or npos.
inline size_t SkipString(std::string_view text, size_t pos) {
  if (pos >= text.size() || text[pos] != '"') return std::string_view::npos;
  for (++pos; pos < text.size(); ++pos) {
    if (text[pos] == '\\') {
      ++pos;
    } else if (text[pos] == '"') {
      return pos + 1;
    }
  }
  return std::string_view::npos;
}

// The position after the value that starts at `pos`, or npos. A value is an
// object, an array, a string, or a sequence of other non-structural
// characters.
inline size_t SkipValue(std::string_view text, size_t pos) {
  if (pos >= text.size()) return std::string_view::npos;
  if (text[pos] == '"') return SkipString(text, pos);
  if (text[pos] != '{' && text[pos] != '[') {
    while (pos < text.size() && text[pos] != ',' && text[pos] != '}' &&
           text[pos] != ']' && text[pos] != ' ' && text[pos] != '\n' &&
           text[pos] != '\r' && text[pos] != '\t') {
      ++pos;
    }
    return pos;
  }
  int depth = 0;
  for (; pos < text.size(); ++pos) {
    char c = text[pos];
    if (c == '"') {
      pos = SkipString(text, pos);
      if (pos == std::string_view::npos) return pos;
      --pos;
    } else if (c == '{' || c == '[') {
      ++depth;
    } else if (c == '}' || c == ']') {
      if (--depth == 0) return pos + 1;
    }
  }
  return std::string_view::npos;
}

}  // namespace json

// Splits a JSON array of objects into the text of each object. Returns
// nothing when `text` isn't an array of objects.
inline std::optional<std::vector<std::string>> SplitJsonObjectArray(
    std::string_view text) {
  using json::SkipSpace;
  std::vector<std::string> objects;
  size_t pos = SkipSpace(text, 0);
  if (pos >= text.size() || text[pos] != '[') return std::nullopt;
  pos = SkipSpace(text, pos + 1);
  if (pos < text.size() && text[pos] == ']') {
    if (SkipSpace(text, pos + 1) != text.size()) return std::nullopt;
    return objects;
  }
  while (true) {
    if (pos >= text.size() || text[pos] != '{') return std::nullopt;
    size_t end = json::SkipValue(text, pos);
    if (end == std::string_view::npos) return std::nullopt;
    objects.emplace_back(text.substr(pos, end - pos));
    pos = SkipSpace(text, end);
    if (pos >= text.size()) return std::nullopt;
    if (text[pos] == ']') break;
    if (text[pos] != ',') return std::nullopt;
    pos = SkipSpace(text, pos + 1);
  }
  if (SkipSpace(text, pos + 1) != text.size()) return std::nullopt;
  return objects;
}

// Appends the UTF-8 encoding of the code point `c`.
inline void AppendUtf8(std::string& out, uint32_t c) {
  if (c < 0x80) {
    out += static_cast<char>(c);
  } else if (c < 0x800) {
    out += static_cast<char>(0xC0 | (c >> 6));
    out += static_cast<char>(0x80 | (c & 0x3F));
  } else if (c < 0x10000) {
    out += static_cast<char>(0xE0 | (c >> 12));
    out += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
    out += static_cast<char>(0x80 | (c & 0x3F));
  } else {
    out += static_cast<char>(0xF0 | (c >> 18));
    out += static_cast<char>(0x80 | ((c >> 12) & 0x3F));
    out += static_cast<char>(0x80 | ((c >> 6) & 0x3F));
    out += static_cast<char>(0x80 | (c & 0x3F));
  }
}

// The four hexadecimal digits at `pos` of `text`, or nothing.
inline std::optional<uint32_t> JsonHex4(std::string_view text, size_t pos) {
  if (pos + 4 > text.size()) return std::nullopt;
  uint32_t value = 0;
  for (size_t i = pos; i < pos + 4; ++i) {
    char c = text[i];
    uint32_t digit = 0;
    if (c >= '0' && c <= '9') {
      digit = static_cast<uint32_t>(c - '0');
    } else if (c >= 'a' && c <= 'f') {
      digit = static_cast<uint32_t>(c - 'a' + 10);
    } else if (c >= 'A' && c <= 'F') {
      digit = static_cast<uint32_t>(c - 'A' + 10);
    } else {
      return std::nullopt;
    }
    value = value * 16 + digit;
  }
  return value;
}

// The text of the JSON string `quoted`, quotes included, with its escapes
// replaced, or nothing when it isn't a JSON string.
inline std::optional<std::string> JsonStringValue(std::string_view quoted) {
  if (quoted.size() < 2 || quoted.front() != '"' || quoted.back() != '"') {
    return std::nullopt;
  }
  std::string out;
  for (size_t i = 1; i + 1 < quoted.size(); ++i) {
    char c = quoted[i];
    if (c == '"') return std::nullopt;
    if (c != '\\') {
      out += c;
      continue;
    }
    if (++i + 1 >= quoted.size()) return std::nullopt;
    switch (quoted[i]) {
      case '"': out += '"'; break;
      case '\\': out += '\\'; break;
      case '/': out += '/'; break;
      case 'b': out += '\b'; break;
      case 'f': out += '\f'; break;
      case 'n': out += '\n'; break;
      case 'r': out += '\r'; break;
      case 't': out += '\t'; break;
      case 'u': {
        auto unit = JsonHex4(quoted, i + 1);
        if (!unit) return std::nullopt;
        i += 4;
        uint32_t code = *unit;
        // A surrogate pair is one code point.
        if (code >= 0xD800 && code < 0xDC00 && i + 7 < quoted.size() &&
            quoted[i + 1] == '\\' && quoted[i + 2] == 'u') {
          auto low = JsonHex4(quoted, i + 3);
          if (low && *low >= 0xDC00 && *low < 0xE000) {
            code = 0x10000 + ((code - 0xD800) << 10) + (*low - 0xDC00);
            i += 6;
          }
        }
        AppendUtf8(out, code);
        break;
      }
      default:
        return std::nullopt;
    }
  }
  return out;
}

// The members of the JSON object `text`, in order, as the text of each key (a
// JSON string, quotes included) and of its value, or nothing when `text`
// isn't an object.
inline std::optional<std::vector<std::pair<std::string, std::string>>>
JsonObjectMembers(std::string_view text) {
  using json::SkipSpace;
  std::vector<std::pair<std::string, std::string>> members;
  size_t pos = SkipSpace(text, 0);
  if (pos >= text.size() || text[pos] != '{') return std::nullopt;
  pos = SkipSpace(text, pos + 1);
  if (pos < text.size() && text[pos] == '}') {
    if (SkipSpace(text, pos + 1) != text.size()) return std::nullopt;
    return members;
  }
  while (true) {
    size_t key_end = json::SkipString(text, pos);
    if (key_end == std::string_view::npos) return std::nullopt;
    std::string key(text.substr(pos, key_end - pos));
    pos = SkipSpace(text, key_end);
    if (pos >= text.size() || text[pos] != ':') return std::nullopt;
    pos = SkipSpace(text, pos + 1);
    size_t value_end = json::SkipValue(text, pos);
    if (value_end == std::string_view::npos || value_end == pos) {
      return std::nullopt;
    }
    members.emplace_back(std::move(key),
                         std::string(text.substr(pos, value_end - pos)));
    pos = SkipSpace(text, value_end);
    if (pos >= text.size()) return std::nullopt;
    if (text[pos] == '}') break;
    if (text[pos] != ',') return std::nullopt;
    pos = SkipSpace(text, pos + 1);
  }
  if (SkipSpace(text, pos + 1) != text.size()) return std::nullopt;
  return members;
}

// The string value of the member `key` of the JSON object `object`, or
// nothing when the object has no such member or its value isn't a string.
inline std::optional<std::string> JsonStringMember(std::string_view object,
                                                   std::string_view key) {
  auto members = JsonObjectMembers(object);
  if (!members) return std::nullopt;
  for (const auto& [name, value] : *members) {
    if (JsonStringValue(name) == key) return JsonStringValue(value);
  }
  return std::nullopt;
}

// One source of mln_map_list_style_sources().
struct StyleSource {
  std::string id;
  // Empty for none.
  std::string attribution;
};

// The sources of `sources`, a JSON object of source objects by ID, in order.
inline std::vector<StyleSource> StyleSourcesOf(std::string_view sources) {
  std::vector<StyleSource> out;
  auto members = JsonObjectMembers(sources);
  if (!members) return out;
  for (const auto& [id, source] : *members) {
    out.push_back({JsonStringValue(id).value_or(""),
                   JsonStringMember(source, "attribution").value_or("")});
  }
  return out;
}

}  // namespace map_texture
