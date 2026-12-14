// Tests of overlay.h.
#include <algorithm>
#include <cstdint>
#include <set>
#include <string>
#include <string_view>
#include <vector>

#include "check.h"
#include "overlay.h"
#include "style_layer_fixtures.h"

using map_texture::Anchor;
using map_texture::ComputeAnchor;
using map_texture::LayerPlan;
using map_texture::LayerStep;
using map_texture::OverlayLayout;
using map_texture::Placement;
using map_texture::PlacementKind;
using map_texture::PlanLayers;
using map_texture::StyleLayer;

namespace {

// Overlay placement (design D199 of the add-mapigrade-polyline-layer change).

const Placement kBelowLabels{PlacementKind::kBelowLabels, {}};
const Placement kTop{PlacementKind::kTop, {}};

Placement BelowLayer(const char* id) {
  return {PlacementKind::kBelowLayer, id};
}

// The index of the layer `id` in `layers`, or -1.
int IndexOf(const std::vector<StyleLayer>& layers, const std::string& id) {
  for (size_t i = 0; i < layers.size(); ++i) {
    if (layers[i].id == id) return static_cast<int>(i);
  }
  return -1;
}

// Checks that `anchor` is a layer after every non-symbol layer and before
// every label of `layers`.
void CheckBelowLabelsAnchor(const std::vector<StyleLayer>& layers,
                            const std::string& anchor) {
  int index = IndexOf(layers, anchor);
  CHECK(index >= 0);
  for (int i = 0; i < static_cast<int>(layers.size()); ++i) {
    if (layers[i].type != "symbol") CHECK(i < index);
  }
  CHECK(layers[index].type == "symbol");
}

TEST(BelowLabelsAnchorInLiberty) {
  const auto& liberty = style_fixtures::kLibertyLayers;
  Anchor anchor = ComputeAnchor(liberty, kBelowLabels);
  CHECK(!anchor.missing);
  // The 3D buildings, which are above the bridge layers that follow the
  // one-way arrows and below the last non-symbol layer boundary_disputed.
  CHECK(anchor.before == "building-3d");
  CHECK(liberty[IndexOf(liberty, anchor.before)].type == "fill-extrusion");
  CHECK(IndexOf(liberty, "road_one_way_arrow") <
        IndexOf(liberty, "bridge_motorway"));
  CHECK(IndexOf(liberty, "bridge_motorway") < IndexOf(liberty, anchor.before));
  CHECK(IndexOf(liberty, anchor.before) <
        IndexOf(liberty, "boundary_disputed"));
}

TEST(BelowLabelsAnchorsOnTheFirstExtrusionBeforeTheLabels) {
  std::vector<StyleLayer> layers = {
      {"road", "line"},         {"arrow", "symbol"},
      {"building", "fill"},     {"building-3d", "fill-extrusion"},
      {"bridge", "line"},       {"towers-3d", "fill-extrusion"},
      {"boundary", "line"},     {"label", "symbol"}};
  CHECK((ComputeAnchor(layers, kBelowLabels) == Anchor{"building-3d", false}));
  // An extrusion among the labels is above the anchor and doesn't change it.
  std::vector<StyleLayer> extrusion_after = {
      {"road", "line"}, {"label", "symbol"}, {"building-3d", "fill-extrusion"},
      {"poi", "symbol"}};
  CHECK((ComputeAnchor(extrusion_after, kBelowLabels) ==
         Anchor{"building-3d", false}));
  // The last non-symbol layer is an extrusion: the overlay goes below it.
  std::vector<StyleLayer> extrusion_last = {
      {"road", "line"}, {"building-3d", "fill-extrusion"}};
  CHECK((ComputeAnchor(extrusion_last, kBelowLabels) ==
         Anchor{"building-3d", false}));
}

TEST(BelowLabelsAnchorInBright) {
  const auto& bright = style_fixtures::kBrightLayers;
  Anchor anchor = ComputeAnchor(bright, kBelowLabels);
  CHECK(!anchor.missing);
  CHECK(IndexOf(bright, anchor.before) ==
        IndexOf(bright, "boundary_disputed") + 1);
  CHECK(anchor.before == "road_oneway");
  CheckBelowLabelsAnchor(bright, anchor.before);
}

TEST(BelowLabelsAnchorInPositron) {
  const auto& positron = style_fixtures::kPositronLayers;
  Anchor anchor = ComputeAnchor(positron, kBelowLabels);
  CHECK(!anchor.missing);
  CHECK(IndexOf(positron, anchor.before) ==
        IndexOf(positron, "boundary_disputed") + 1);
  CHECK(anchor.before == "waterway_line_label");
  CheckBelowLabelsAnchor(positron, anchor.before);
}

TEST(BelowLabelsWithOnlySymbolLayersIsBelowAll) {
  std::vector<StyleLayer> layers = {{"a", "symbol"}, {"b", "symbol"}};
  CHECK((ComputeAnchor(layers, kBelowLabels) == Anchor{"a", false}));
}

TEST(BelowLabelsWithoutSymbolLayersIsTop) {
  std::vector<StyleLayer> layers = {{"a", "background"}, {"b", "line"}};
  CHECK((ComputeAnchor(layers, kBelowLabels) == Anchor{"", false}));
  CHECK((ComputeAnchor({}, kBelowLabels) == Anchor{"", false}));
}

TEST(BelowLayerAnchorsOnThatLayer) {
  const auto& liberty = style_fixtures::kLibertyLayers;
  CHECK((ComputeAnchor(liberty, BelowLayer("water")) == Anchor{"water", false}));
  CHECK((ComputeAnchor(liberty, BelowLayer("background")) ==
         Anchor{"background", false}));
}

TEST(MissingBelowLayerIsTopAndMissing) {
  const auto& liberty = style_fixtures::kLibertyLayers;
  CHECK((ComputeAnchor(liberty, BelowLayer("road-label")) == Anchor{"", true}));
  CHECK((ComputeAnchor({}, BelowLayer("water")) == Anchor{"", true}));
}

TEST(TopIsEmptyAnchor) {
  CHECK((ComputeAnchor(style_fixtures::kLibertyLayers, kTop) ==
         Anchor{"", false}));
  CHECK((ComputeAnchor({}, kTop) == Anchor{"", false}));
}

// Layer plans (design D199, D338): the resulting order after the plan's steps.

std::vector<std::string> LayerIds(int64_t id, size_t count) {
  std::vector<std::string> ids;
  for (size_t i = 0; i < count; ++i) {
    ids.push_back("o" + std::to_string(id) + "-" + std::to_string(i));
  }
  return ids;
}

OverlayLayout Layout(int64_t id, int64_t order, size_t layers = 2,
                     Placement placement = kBelowLabels) {
  return {id, {order, id}, placement, LayerIds(id, layers)};
}

std::set<std::string> AllLayerIds(const std::vector<OverlayLayout>& overlays) {
  std::set<std::string> ids;
  for (const auto& overlay : overlays) {
    ids.insert(overlay.layer_ids.begin(), overlay.layer_ids.end());
  }
  return ids;
}

LayerPlan Plan(const std::vector<StyleLayer>& current,
               const std::vector<OverlayLayout>& overlays) {
  return PlanLayers(current, AllLayerIds(overlays), overlays);
}

// Applies `plan` to `current` as the map thread's commands would, and returns
// the layer list that results.
std::vector<StyleLayer> Apply(const std::vector<StyleLayer>& current,
                              const LayerPlan& plan,
                              const std::vector<OverlayLayout>& overlays) {
  std::vector<StyleLayer> layers = current;
  for (const LayerStep& step : plan.steps) {
    auto overlay = std::find_if(overlays.begin(), overlays.end(),
                                [&](const OverlayLayout& o) { return o.id == step.overlay; });
    CHECK(overlay != overlays.end());
    CHECK(overlay != overlays.end() && step.index < overlay->layer_ids.size() &&
          overlay->layer_ids[step.index] == step.id);
    bool present = IndexOf(layers, step.id) >= 0;
    CHECK(present == (step.action == LayerStep::Action::kMove));
    std::erase_if(layers, [&](const StyleLayer& l) { return l.id == step.id; });
    auto at = step.before.empty()
                  ? layers.end()
                  : std::find_if(layers.begin(), layers.end(),
                                 [&](const StyleLayer& l) { return l.id == step.before; });
    CHECK(step.before.empty() || at != layers.end());
    layers.insert(at, {step.id, "line"});
  }
  return layers;
}

std::vector<std::string> Ids(const std::vector<StyleLayer>& layers) {
  std::vector<std::string> ids;
  for (const auto& layer : layers) ids.push_back(layer.id);
  return ids;
}

using Strings = std::vector<std::string>;

const std::vector<StyleLayer> kStyle = {
    {"background", "background"}, {"water", "fill"}, {"road", "line"},
    {"road_label", "symbol"}, {"poi", "symbol"}};

TEST(SingleOverlayIsAddedBeforeAnchor) {
  std::vector<OverlayLayout> overlays = {Layout(1, 0)};
  LayerPlan plan = Plan(kStyle, overlays);
  CHECK(plan.missing_layer_ids.empty());
  // From the top layer down, each before the one above it.
  CHECK((plan.steps ==
         std::vector<LayerStep>{
             {LayerStep::Action::kAdd, 1, 1, "o1-1", "road_label"},
             {LayerStep::Action::kAdd, 1, 0, "o1-0", "o1-1"}}));
  auto after = Apply(kStyle, plan, overlays);
  CHECK((Ids(after) == Strings{"background", "water", "road", "o1-0", "o1-1",
                               "road_label", "poi"}));
  CHECK(Plan(after, overlays).steps.empty());
}

TEST(OverlaysAtSameAnchorFollowOrderKey) {
  // Registered in the order 3, 1, 2; drawn in the order of their keys.
  std::vector<OverlayLayout> overlays = {Layout(3, 30, 1), Layout(1, 10, 1),
                                         Layout(2, 20, 1)};
  auto after = Apply(kStyle, Plan(kStyle, overlays), overlays);
  CHECK((Ids(after) == Strings{"background", "water", "road", "o1-0", "o2-0",
                               "o3-0", "road_label", "poi"}));
  CHECK(Plan(after, overlays).steps.empty());
  // The same child index: the registration sequence number sets the order.
  std::vector<OverlayLayout> same_child = {Layout(2, 5, 1), Layout(1, 5, 1)};
  after = Apply(kStyle, Plan(kStyle, same_child), same_child);
  CHECK((Ids(after) == Strings{"background", "water", "road", "o1-0", "o2-0",
                               "road_label", "poi"}));
}

TEST(OverlayAddedLaterGoesBetweenExistingOnes) {
  std::vector<OverlayLayout> installed = {Layout(1, 10), Layout(3, 30)};
  auto current = Apply(kStyle, Plan(kStyle, installed), installed);
  std::vector<OverlayLayout> overlays = installed;
  overlays.push_back(Layout(2, 20));
  LayerPlan plan = Plan(current, overlays);
  // The layers in the style are neither added again nor moved.
  CHECK(plan.steps.size() == 2);
  for (const auto& step : plan.steps) {
    CHECK(step.action == LayerStep::Action::kAdd && step.overlay == 2);
  }
  auto after = Apply(current, plan, overlays);
  CHECK((Ids(after) == Strings{"background", "water", "road", "o1-0", "o1-1",
                               "o2-0", "o2-1", "o3-0", "o3-1", "road_label",
                               "poi"}));
  CHECK(Plan(after, overlays).steps.empty());
}

TEST(OrderKeyChangeMovesLayers) {
  std::vector<OverlayLayout> overlays = {Layout(1, 10), Layout(2, 20)};
  auto current = Apply(kStyle, Plan(kStyle, overlays), overlays);
  overlays[0].order = {30, 1};
  LayerPlan plan = Plan(current, overlays);
  CHECK(plan.steps.size() == 2);
  for (const auto& step : plan.steps) {
    CHECK(step.action == LayerStep::Action::kMove && step.overlay == 1);
  }
  auto after = Apply(current, plan, overlays);
  CHECK((Ids(after) == Strings{"background", "water", "road", "o2-0", "o2-1",
                               "o1-0", "o1-1", "road_label", "poi"}));
  CHECK(Plan(after, overlays).steps.empty());
}

TEST(OverlaysAtDifferentAnchorsAreIndependent) {
  std::vector<OverlayLayout> overlays = {
      Layout(1, 10, 1), Layout(2, 20, 1, BelowLayer("water")),
      Layout(3, 5, 1, kTop)};
  auto after = Apply(kStyle, Plan(kStyle, overlays), overlays);
  CHECK((Ids(after) == Strings{"background", "o2-0", "water", "road", "o1-0",
                               "road_label", "poi", "o3-0"}));
  // A change at one anchor doesn't change the others.
  overlays.push_back(Layout(4, 1, 1, kTop));
  LayerPlan plan = Plan(after, overlays);
  CHECK((plan.steps == std::vector<LayerStep>{
                           {LayerStep::Action::kAdd, 4, 0, "o4-0", "o3-0"}}));
  after = Apply(after, plan, overlays);
  CHECK((Ids(after) == Strings{"background", "o2-0", "water", "road", "o1-0",
                               "road_label", "poi", "o4-0", "o3-0"}));
}

TEST(LayerAddedToAnOverlayLeavesTheOthersInPlace) {
  std::vector<OverlayLayout> overlays = {Layout(1, 10)};
  auto current = Apply(kStyle, Plan(kStyle, overlays), overlays);
  overlays[0].layer_ids = {"o1-0", "o1-new", "o1-1"};
  LayerPlan plan = Plan(current, overlays);
  CHECK((plan.steps == std::vector<LayerStep>{
                           {LayerStep::Action::kAdd, 1, 1, "o1-new", "o1-1"}}));
  // The order of an overlay's layers changes: one layer is moved.
  current = Apply(current, plan, overlays);
  overlays[0].layer_ids = {"o1-new", "o1-0", "o1-1"};
  plan = Plan(current, overlays);
  CHECK(plan.steps.size() == 1);
  CHECK((Ids(Apply(current, plan, overlays)) ==
         Strings{"background", "water", "road", "o1-new", "o1-0", "o1-1",
                 "road_label", "poi"}));
}

TEST(OverlayLayersAreIgnoredByPlacement) {
  // An overlay's line layer on top of the style: the anchor is still the
  // first label, and the layer is moved there.
  std::vector<OverlayLayout> overlays = {Layout(1, 10, 1)};
  std::vector<StyleLayer> current = kStyle;
  current.push_back({"o1-0", "line"});
  LayerPlan plan = Plan(current, overlays);
  CHECK((plan.steps == std::vector<LayerStep>{
                           {LayerStep::Action::kMove, 1, 0, "o1-0", "road_label"}}));
  // An overlay's layer can't be a belowLayer anchor.
  std::vector<OverlayLayout> below = {Layout(1, 10, 1),
                                      Layout(2, 20, 1, BelowLayer("o1-0"))};
  plan = Plan(Apply(current, plan, overlays), below);
  CHECK((plan.missing_layer_ids == Strings{"o1-0"}));
  // A layer with an overlay's ID that the style has is a style layer.
  CHECK(PlanLayers(current, {}, below).missing_layer_ids.empty());
}

TEST(MissingBelowLayerIsPlacedOnTopAndReported) {
  std::vector<OverlayLayout> overlays = {
      Layout(1, 10, 1, BelowLayer("road-label")),
      Layout(2, 20, 1, BelowLayer("road-label")), Layout(3, 5, 1, kTop)};
  LayerPlan plan = Plan(kStyle, overlays);
  CHECK((plan.missing_layer_ids == Strings{"road-label"}));
  auto after = Apply(kStyle, plan, overlays);
  CHECK((Ids(after) == Strings{"background", "water", "road", "road_label",
                               "poi", "o3-0", "o1-0", "o2-0"}));
}

TEST(OverlayWithoutLayersGetsNoStep) {
  std::vector<OverlayLayout> overlays = {Layout(1, 10, 0), Layout(2, 20, 1)};
  LayerPlan plan = Plan(kStyle, overlays);
  CHECK(plan.steps.size() == 1);
  CHECK(!plan.steps.empty() && plan.steps[0].overlay == 2);
}

// The layer JSON array of map_texture_overlay_set_layers().

TEST(JsonObjectArrayIsSplitIntoObjects) {
  using map_texture::SplitJsonObjectArray;
  auto empty = SplitJsonObjectArray(" [ ] ");
  CHECK(empty && empty->empty());
  auto two = SplitJsonObjectArray(
      R"( [{"id": "a", "filter": ["==", ["get", "r"], 0], "paint": {"line-color": "}]\""}} ,
      {"id":"b","layout":{}}] )");
  CHECK(two && two->size() == 2);
  if (two && two->size() == 2) {
    CHECK((*two)[0].front() == '{' && (*two)[0].back() == '}');
    CHECK((*two)[0].find("line-color") != std::string::npos);
    CHECK((*two)[1] == R"({"id":"b","layout":{}})");
  }
  CHECK(!SplitJsonObjectArray("{}"));
  CHECK(!SplitJsonObjectArray("[1]"));
  CHECK(!SplitJsonObjectArray(R"([{"id": "a"})"));
  CHECK(!SplitJsonObjectArray(R"([{"id": "a"},])"));
  CHECK(!SplitJsonObjectArray(R"([{"id": "a"}] x)"));
  CHECK(!SplitJsonObjectArray(""));
}

TEST(JsonStringMemberIsFound) {
  using map_texture::JsonStringMember;
  std::string_view layer =
      R"({"type": "line", "source": {"nested": {"id": "wrong"}}, "ids": ["id"],
          "id": "route-casing", "paint": {"line-width": 2}})";
  auto id = JsonStringMember(layer, "id");
  CHECK(id && *id == "route-casing");
  auto type = JsonStringMember(layer, "type");
  CHECK(type && *type == "line");
  CHECK(!JsonStringMember(layer, "missing"));
  CHECK(!JsonStringMember(R"({"id": 7})", "id"));
  CHECK(JsonStringMember(R"({"id": "a\"b"})", "id") == "a\"b");
  CHECK(JsonStringMember("{\"\\" "u0069d\": \"x\"}", "id") == "x");
  CHECK(!JsonStringMember(R"({"id" "a"})", "id"));
}

TEST(StyleSourcesHaveTheirIdAndAttribution) {
  using map_texture::StyleSourcesOf;
  auto sources = StyleSourcesOf(
      R"({"z": {"type": "vector", "attribution": "<a href=\"https://z\">Z</a>"},)"
      R"( "none": {"type": "geojson"}, "a\"1": {"attribution": "\u00a9 A"},)"
      R"( "empty": {"attribution": ""}})");
  CHECK(sources.size() == 4);
  CHECK(sources[0].id == "z" &&
        sources[0].attribution == R"(<a href="https://z">Z</a>)");
  CHECK(sources[1].id == "none" && sources[1].attribution.empty());
  CHECK(sources[2].id == "a\"1" && sources[2].attribution == "\xC2\xA9 A");
  CHECK(sources[3].id == "empty" && sources[3].attribution.empty());
  CHECK(StyleSourcesOf("{}").empty());
  CHECK(StyleSourcesOf("[]").empty());
}

TEST(JsonObjectArrayRejectsTruncatedAndTrailingText) {
  using map_texture::SplitJsonObjectArray;
  for (const char* text : {"[", "[ ] x", "[{},", "[{", R"([{"a": "b}])",
                           "[{} x]", "[{}"}) {
    CHECK(!SplitJsonObjectArray(text));
  }
  auto spaced = SplitJsonObjectArray("\t[\r\n{}\t,\r{}\n]\r\n");
  CHECK(spaced && spaced->size() == 2);
}

TEST(JsonStringMemberRejectsMalformedObjects) {
  using map_texture::JsonStringMember;
  for (const char* text : {"", "[]", "{a: 1}", R"({"id")", R"({"id" 1})",
                           R"({"id":)",
                           R"({"x": {"y": 1)", R"({"id": 12})",
                           R"({"x": "a")", R"({"x": 1)", R"({"x": 1]})"}) {
    CHECK(!JsonStringMember(text, "id"));
  }
  // Values that end at a space, a newline, a return, a tab or the end of the
  // object.
  CHECK(JsonStringMember("{\"a\": 1 , \"b\": 2\n, \"c\": 3\r, \"d\": 4\t, "
                         "\"e\": [5], \"id\": \"x\"}",
                         "id") == "x");
  CHECK(!JsonStringMember(R"({"a": 1 "id": "x"})", "id"));
}


TEST(JsonObjectMembersAreReadInOrder) {
  using map_texture::JsonObjectMembers;
  auto empty = JsonObjectMembers(" { } ");
  CHECK(empty && empty->empty());
  auto members = JsonObjectMembers(
      R"( {"a": 1, "b" : {"c": [1, "}"]}, "a": "x"} )");
  CHECK(members && members->size() == 3);
  if (members && members->size() == 3) {
    CHECK(((*members)[0] == std::pair<std::string, std::string>{R"("a")", "1"}));
    CHECK((*members)[1].second == R"({"c": [1, "}"]})");
    CHECK((*members)[2].second == R"("x")");
  }
  for (const char* text : {"", "[]", "{", "{} x", R"({"a": 1} x)", R"({"a":})",
                           R"({"a": })", R"({"a": 1,})", R"({"a": 1)",
                           R"({"a": [1})", R"({"a" 1})", R"({"a)"}) {
    CHECK(!JsonObjectMembers(text));
  }
}

TEST(JsonStringValueReplacesEscapes) {
  using map_texture::JsonStringValue;
  CHECK(JsonStringValue(R"("")") == "");
  CHECK(JsonStringValue(R"("a\"\\\/\b\f\n\r\tz")") == "a\"\\/\b\f\n\r\tz");
  // A unicode escape, written apart so that no tool reads it as one.
  const std::string u = "\\u";
  auto quoted = [](const std::string& text) { return "\"" + text + "\""; };
  // One, two, three and four bytes of UTF-8; a surrogate pair is one code
  // point; digits in either case.
  CHECK(JsonStringValue(quoted(u + "0041" + u + "00e9" + u + "20AC" + u + "d83d" +
                               u + "DE00")) ==
        "A\xC3\xA9\xE2\x82\xAC\xF0\x9F\x98\x80");
  // A high surrogate without a low one is encoded as it is.
  const std::string high = "\xED\xA0\xBD";
  CHECK(JsonStringValue(quoted(u + "d83dx")) == high + "x");
  CHECK(JsonStringValue(quoted(u + "d83dxabcdef")) == high + "xabcdef");
  CHECK(JsonStringValue(quoted(u + "d83d" + u + "0041")) == high + "A");
  CHECK(JsonStringValue(quoted(u + "d83d" + u + "e000")) ==
        high + "\xEE\x80\x80");
  CHECK(JsonStringValue(quoted(u + "d83d\\n")) == high + "\n");
  CHECK(JsonStringValue(quoted(u + "d83d\\nabcdef")) == high + "\nabcdef");
  CHECK(JsonStringValue(quoted(u + "d83d\\\\abcdef")) == high + "\\abcdef");
  CHECK(JsonStringValue(quoted(u + "d83d" + u + "zzzz")) == std::nullopt);
  // A low surrogate alone, too.
  CHECK(JsonStringValue(quoted(u + "de00")) == "\xED\xB8\x80");
  for (const char* text : {"", "\"", "a", "\"a", "a\"", R"("a"b")", R"("\")",
                           R"("\x")"}) {
    CHECK(!JsonStringValue(text));
  }
  for (const char* digits : {"12", "12g4", "123", "00:0", "00G0", "00`0", "00@0",
                             "00/0"}) {
    CHECK(!JsonStringValue(quoted(u + digits)));
  }
}

}  // namespace
