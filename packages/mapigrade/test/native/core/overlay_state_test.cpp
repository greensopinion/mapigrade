// Tests of overlay_state.h.
#include <algorithm>
#include <map>
#include <memory>
#include <string>
#include <utility>
#include <vector>

#include "check.h"
#include "overlay_state.h"

using map_texture::Command;
using map_texture::OrderKey;
using map_texture::OverlayFailure;
using map_texture::OverlayImage;
using map_texture::OverlayLayerSpec;
using map_texture::OverlayOp;
using map_texture::OverlayPlan;
using map_texture::OverlayState;
using map_texture::Placement;
using map_texture::PlacementKind;
using map_texture::SourceKind;
using map_texture::StyleLayer;
using map_texture::StyleSnapshot;

namespace {

using Strings = std::vector<std::string>;

const StyleSnapshot kStyle = {
    {{"background", "background"}, {"roads", "line"}, {"labels", "symbol"}},
    {"openmaptiles"}};

const Placement kTop = {PlacementKind::kTop, ""};

std::vector<OverlayOp> Apply(OverlayState& state, Command command) {
  return state.Apply(command.kind, command.overlay);
}

std::vector<OverlayOp> SetJsonSource(OverlayState& state, int64_t id,
                                     const char* source_id,
                                     const char* json = "{raster}") {
  return Apply(state, Command::OverlaySetSource(id, source_id, SourceKind::kJson,
                                                json, nullptr));
}

// `data` null keeps the source's data.
std::vector<OverlayOp> SetGeoJson(OverlayState& state, int64_t id,
                                  const char* source_id, const char* data,
                                  const char* json = "{geojson}") {
  return Apply(state,
               Command::OverlaySetSource(
                   id, source_id, SourceKind::kGeoJson, json,
                   data ? std::make_shared<const std::string>(data) : nullptr));
}

// A layer whose JSON is its ID, or `json`.
OverlayLayerSpec Layer(const char* id, const char* source = "s",
                       const char* json = nullptr) {
  return {id, source, json ? json : id};
}

void SetLayers(OverlayState& state, int64_t id,
               std::vector<OverlayLayerSpec> layers, Placement placement = kTop,
               OrderKey order = {}) {
  auto now = Apply(state, Command::OverlaySetLayers(id, std::move(layers),
                                                    std::move(placement), order));
  CHECK(now.empty());
}

std::vector<OverlayOp> SetImage(OverlayState& state, int64_t id,
                                const char* image_id, const char* pixels = "p") {
  OverlayImage image;
  image.pixels = std::make_shared<const std::string>(pixels);
  return Apply(state, Command::OverlaySetImage(id, image_id, std::move(image)));
}

std::string Op(const OverlayOp& op) {
  switch (op.kind) {
    case OverlayOp::Kind::kRemoveLayer:
      return "remove layer " + op.id;
    case OverlayOp::Kind::kRemoveSource:
      return "remove source " + op.id;
    case OverlayOp::Kind::kRemoveImage:
      return "remove image " + op.id;
    case OverlayOp::Kind::kReport:
      return "report " + std::to_string(static_cast<int>(op.failure)) + " " +
             op.id;
    case OverlayOp::Kind::kSetImage:
      return "image " + op.id + " " + *op.image.pixels;
    case OverlayOp::Kind::kAddSource:
      return "add source " + op.id + " " + op.json;
    case OverlayOp::Kind::kSetSourceData:
      return "data " + op.id + " " + *op.data;
    case OverlayOp::Kind::kRestoreFeatureState:
      return "restore " + op.id;
    case OverlayOp::Kind::kAddLayer:
      return "add layer " + op.id + " " + op.json + " before " + op.before;
    case OverlayOp::Kind::kMoveLayer:
      return "move layer " + op.id + " before " + op.before;
    case OverlayOp::Kind::kSetLayerProperty:
      return "property " + op.id + " " + op.name + "=" + op.json;
  }
  return "";
}

Strings Ops(const std::vector<OverlayOp>& ops) {
  Strings out;
  for (const OverlayOp& op : ops) out.push_back(Op(op));
  return out;
}

Strings Ops(const OverlayPlan& plan) { return Ops(plan.ops); }

// The style after the plan's layer and source operations.
StyleSnapshot Perform(StyleSnapshot style, const OverlayPlan& plan) {
  auto& layers = style.layers;
  auto erase = [&](const std::string& id) {
    std::erase_if(layers, [&](const StyleLayer& l) { return l.id == id; });
  };
  for (const OverlayOp& op : plan.ops) {
    if (op.kind == OverlayOp::Kind::kRemoveLayer) {
      erase(op.id);
    } else if (op.kind == OverlayOp::Kind::kAddLayer ||
               op.kind == OverlayOp::Kind::kMoveLayer) {
      erase(op.id);
      auto at = std::find_if(layers.begin(), layers.end(),
                             [&](const StyleLayer& l) { return l.id == op.before; });
      layers.insert(op.before.empty() ? layers.end() : at, {op.id, "line"});
    } else if (op.kind == OverlayOp::Kind::kAddSource) {
      style.sources.insert(op.id);
    } else if (op.kind == OverlayOp::Kind::kRemoveSource) {
      style.sources.erase(op.id);
    }
  }
  return style;
}

Strings Ids(const StyleSnapshot& style) {
  Strings ids;
  for (const StyleLayer& layer : style.layers) ids.push_back(layer.id);
  return ids;
}

// The version that the plan's operation on `id` names.
uint64_t VersionOf(const OverlayPlan& plan, const std::string& id) {
  for (const OverlayOp& op : plan.ops) {
    if (op.id == id && op.version != 0) return op.version;
  }
  return 0;
}

// Installs overlay 1 with the source "s" and the top layers "a" and "b" in
// kStyle, and returns the style after.
StyleSnapshot Install(OverlayState& state) {
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a"), Layer("b")});
  state.StyleLoaded();
  return Perform(kStyle, state.Plan(kStyle));
}

TEST(OverlaysNeedNoStyleListsBeforeStyleLoads) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a")});
  CHECK(!state.NeedsStyleLists());
  state.StyleLoaded();
  CHECK(state.NeedsStyleLists());
  state.StyleListsRequested();
  CHECK(!state.NeedsStyleLists());
  state.MarkDirty();
  CHECK(state.NeedsStyleLists());
}

TEST(OverlaysWithoutWorkNeedNoStyleLists) {
  OverlayState state;
  state.StyleLoaded();
  CHECK(!state.NeedsStyleLists());
  CHECK(Apply(state, Command::OverlayRemove(7)).empty());
  CHECK(Apply(state, Command::OverlayRemoveSource(7, "s")).empty());
  CHECK(Apply(state, Command::OverlayRemoveImage(7, "i")).empty());
  CHECK(Apply(state, Command::OverlaySetLayerProperties(7, "a", "{}", {}))
            .empty());
  state.MarkDirty();
  CHECK(!state.NeedsStyleLists());
  CHECK(state.Plan(kStyle).ops.empty());
}

// Application IDs are used as given (design D333).

TEST(InstallAddsSourceThenLayersWithTheirIds) {
  OverlayState state;
  CHECK(SetJsonSource(state, 1, "radar", "{raster}").empty());
  SetLayers(state, 1, {Layer("radar-low", "radar"), Layer("radar-high", "radar")});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"add source radar {raster}", "restore radar",
                              "add layer radar-high radar-high before ",
                              "add layer radar-low radar-low before radar-high"}));
  for (const OverlayOp& op : plan.ops) {
    if (op.kind == OverlayOp::Kind::kAddSource ||
        op.kind == OverlayOp::Kind::kAddLayer) {
      CHECK(op.overlay_id == 1 && op.version != 0);
    }
  }
  StyleSnapshot style = Perform(kStyle, plan);
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "radar-low",
                               "radar-high"}));
  // Planned against the result, nothing is left to do.
  CHECK(state.Plan(style).ops.empty());
  CHECK((state.SourceKinds() ==
         std::map<std::string, SourceKind>{{"radar", SourceKind::kJson}}));
}

TEST(SourceSetAgainWithTheSameJsonChangesNothing) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  state.StyleListsRequested();
  CHECK(SetJsonSource(state, 1, "s").empty());
  CHECK(!state.NeedsStyleLists());
  // Data for a source that isn't a GeoJSON source is ignored.
  CHECK(Apply(state, Command::OverlaySetSource(
                         1, "s", SourceKind::kJson, "{raster}",
                         std::make_shared<const std::string>("d")))
            .empty());
  CHECK(!state.NeedsStyleLists());
  CHECK(state.Plan(style).ops.empty());
}

TEST(ChangedSourceJsonReplacesTheSourceAndItsLayers) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  CHECK(SetJsonSource(state, 1, "s", "{raster 2}").empty());
  CHECK(state.NeedsStyleLists());
  OverlayPlan plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"remove layer a", "remove layer b",
                              "remove source s", "add source s {raster 2}",
                              "restore s", "add layer b b before ",
                              "add layer a a before b"}));
  style = Perform(style, plan);
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "a", "b"}));
  // The kind changes with the same JSON.
  SetGeoJson(state, 1, "s", "d", "{raster 2}");
  plan = state.Plan(style);
  CHECK(plan.ops.size() == 8);
  // A source that is no longer a GeoJSON source gets no data.
  SetJsonSource(state, 1, "s", "{raster 2}");
  CHECK((Ops(state.Plan(Perform(style, plan))) ==
         Strings{"remove layer a", "remove layer b", "remove source s",
                 "add source s {raster 2}", "restore s", "add layer b b before ",
                 "add layer a a before b"}));
}

// GeoJSON sources (design D335).

TEST(GeoJsonSourceIsAddedThenGetsItsData) {
  OverlayState state;
  CHECK(SetGeoJson(state, 1, "s", "d1").empty());
  SetLayers(state, 1, {Layer("a")});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"add source s {geojson}", "restore s", "data s d1",
                              "add layer a a before "}));
  StyleSnapshot style = Perform(kStyle, plan);
  state.StyleListsRequested();
  // New data of the installed source is set at once, with the source's
  // version.
  auto now = SetGeoJson(state, 1, "s", "d2");
  CHECK((Ops(now) == Strings{"data s d2"}));
  CHECK(!now.empty() && now[0].overlay_id == 1 &&
        now[0].version == VersionOf(plan, "s"));
  CHECK(!state.NeedsStyleLists());
  CHECK(state.Plan(style).ops.empty());
  // No data keeps the data.
  CHECK(SetGeoJson(state, 1, "s", nullptr).empty());
  CHECK(!state.NeedsStyleLists());
  CHECK((state.SourceKinds() ==
         std::map<std::string, SourceKind>{{"s", SourceKind::kGeoJson}}));
}

TEST(GeoJsonSourceWithoutDataGetsNone) {
  OverlayState state;
  SetGeoJson(state, 1, "s", nullptr);
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) ==
         Strings{"add source s {geojson}", "restore s"}));
}

TEST(DataBeforeTheSourceIsInstalledWaitsForThePlan) {
  OverlayState state;
  state.StyleLoaded();
  CHECK(SetGeoJson(state, 1, "s", "d1").empty());
  CHECK(SetGeoJson(state, 1, "s", "d2").empty());
  CHECK(state.NeedsStyleLists());
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"add source s {geojson}", "restore s", "data s d2"}));
  StyleSnapshot style = Perform(kStyle, plan);
  // Changed options and data: the data waits for the source's replacement.
  state.StyleListsRequested();
  CHECK(SetGeoJson(state, 1, "s", "d3", "{geojson 2}").empty());
  CHECK(state.NeedsStyleLists());
  CHECK((Ops(state.Plan(style)) ==
         Strings{"remove source s", "add source s {geojson 2}", "restore s",
                 "data s d3"}));
}

TEST(ChangedGeoJsonOptionsKeepTheData) {
  OverlayState state;
  state.StyleLoaded();
  SetGeoJson(state, 1, "s", "d1");
  StyleSnapshot style = Perform(kStyle, state.Plan(kStyle));
  SetGeoJson(state, 1, "s", nullptr, "{geojson 2}");
  CHECK((Ops(state.Plan(style)) ==
         Strings{"remove source s", "add source s {geojson 2}", "restore s",
                 "data s d1"}));
}

// Source dependencies (design D336).

TEST(LayersOfAStyleSourceAreAddedWithoutASource) {
  OverlayState state;
  SetLayers(state, 1, {Layer("a", "openmaptiles"), Layer("bg", "")});
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) ==
         Strings{"add layer bg bg before ", "add layer a a before bg"}));
}

TEST(LayersOfAStyleSourceStayWhenAnotherLayerChanges) {
  OverlayState state;
  SetLayers(state, 1, {Layer("a", "openmaptiles"), Layer("bg", "")});
  state.StyleLoaded();
  StyleSnapshot style = Perform(kStyle, state.Plan(kStyle));
  SetLayers(state, 1, {Layer("a", "openmaptiles"), Layer("bg", "", "bg2")});
  CHECK((Ops(state.Plan(style)) ==
         Strings{"remove layer bg", "add layer bg bg2 before "}));
  // The removed overlay's layers are all that is left to remove.
  state.StyleListsRequested();
  Apply(state, Command::OverlayRemove(1));
  CHECK(state.NeedsStyleLists());
  // An overlay that the state doesn't have leaves the change pending.
  Apply(state, Command::OverlayRemove(9));
  CHECK(state.NeedsStyleLists());
}

TEST(LayersWaitForTheSourceOfAnotherOverlay) {
  OverlayState state;
  SetLayers(state, 1, {Layer("a", "shared")});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"report 1 shared"}));
  CHECK(!plan.ops.empty() && plan.ops[0].failure == OverlayFailure::kSourceMissing);
  // Reported once.
  state.MarkDirty();
  CHECK(state.Plan(kStyle).ops.empty());

  SetJsonSource(state, 2, "shared");
  plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"add source shared {raster}", "restore shared",
                              "add layer a a before "}));
  StyleSnapshot style = Perform(kStyle, plan);
  CHECK(state.Plan(style).ops.empty());

  // The source leaves: the layer first, then the source.
  Apply(state, Command::OverlayRemoveSource(2, "shared"));
  plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"remove layer a", "remove source shared"}));
  style = Perform(style, plan);
  CHECK((Ids(style) == Ids(kStyle)));
  // The source returns: so does the layer.
  SetJsonSource(state, 2, "shared");
  CHECK((Ops(state.Plan(style)) ==
         Strings{"add source shared {raster}", "restore shared",
                 "add layer a a before "}));
}

TEST(OverlayMissingOneSourceGetsNoLayers) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a", "s"), Layer("b", "other"), Layer("c", "more")});
  state.StyleLoaded();
  // The overlay's own source is added; the first missing source is reported.
  CHECK((Ops(state.Plan(kStyle)) ==
         Strings{"report 1 other", "add source s {raster}", "restore s"}));
}

TEST(SourceOfAnOverlayThatIsNotInstalledIsNotReported) {
  OverlayState state;
  // Overlay 2 has the source, and a layer ID that the style has.
  SetJsonSource(state, 2, "shared");
  SetLayers(state, 2, {Layer("roads", "shared")});
  SetLayers(state, 1, {Layer("a", "shared")});
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) == Strings{"report 0 roads"}));
}

TEST(SourceThatAnotherOverlayInstalledIsNotAStyleSource) {
  OverlayState state;
  SetJsonSource(state, 2, "shared");
  SetLayers(state, 1, {Layer("a", "shared")});
  state.StyleLoaded();
  StyleSnapshot style = Perform(kStyle, state.Plan(kStyle));
  CHECK(style.sources.count("shared") == 1);
  // Overlay 2 leaves: the style's list still has its source, which doesn't
  // make the layer's source exist.
  // The removal of a source's overlay is reported at the next style load.
  Apply(state, Command::OverlayRemove(2));
  OverlayPlan plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"remove layer a", "remove source shared"}));
  state.MarkDirty();
  CHECK(state.Plan(Perform(style, plan)).ops.empty());
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) == Strings{"report 1 shared"}));
}

// ID collisions with the style (design D334).

TEST(LayerIdOfTheStyleIsAConflict) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a"), Layer("roads")});
  SetJsonSource(state, 2, "t");
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  // Nothing of overlay 1 is added; overlay 2 is.
  CHECK((Ops(plan) ==
         Strings{"report 0 roads", "add source t {raster}", "restore t"}));
  CHECK(!plan.ops.empty() && plan.ops[0].failure == OverlayFailure::kIdConflict);
  state.MarkDirty();
  CHECK(state.Plan(Perform(kStyle, plan)).ops.empty());
  // The next style has no such layer.
  state.StyleLoaded();
  StyleSnapshot other = {{{"background", "background"}}, {}};
  plan = state.Plan(other);
  CHECK((Ops(plan) == Strings{"add source s {raster}", "restore s",
                              "add source t {raster}", "restore t",
                              "add layer roads roads before ",
                              "add layer a a before roads"}));
  // Its own layers in the style's list are no conflict.
  state.MarkDirty();
  CHECK(state.Plan(Perform(other, plan)).ops.empty());
}

TEST(SourceIdOfTheStyleIsAConflict) {
  OverlayState state;
  SetJsonSource(state, 1, "openmaptiles");
  SetLayers(state, 1, {Layer("a", "openmaptiles")});
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) == Strings{"report 0 openmaptiles"}));
}

TEST(ConflictAfterInstallRemovesTheOverlay) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  // The overlay gains a layer with an ID of the style.
  SetLayers(state, 1, {Layer("a"), Layer("b"), Layer("labels")});
  CHECK((Ops(state.Plan(style)) ==
         Strings{"report 0 labels", "remove layer a", "remove layer b",
                 "remove source s"}));
}

// Style images (design D337).

TEST(ImagesAreCheckedOncePerStyleLoadAfterTheSpritesSettle) {
  OverlayState state;
  SetImage(state, 1, "pin");
  CHECK(state.TakeImagesToCheck().empty());
  state.SetSpritesSettled(false);
  state.StyleLoaded();
  CHECK(state.TakeImagesToCheck().empty());
  state.StyleListsRequested();
  state.SetSpritesSettled(false);
  CHECK(!state.NeedsStyleLists());
  state.SetSpritesSettled(true);
  CHECK(state.NeedsStyleLists());
  CHECK((state.TakeImagesToCheck() == Strings{"pin"}));
  CHECK(state.TakeImagesToCheck().empty());
  state.StyleLoaded();
  CHECK((state.TakeImagesToCheck() == Strings{"pin"}));
}

TEST(OverlayWaitsForItsImagesToBeChecked) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a")});
  CHECK(SetImage(state, 1, "pin", "p1").empty());
  state.StyleLoaded();
  // Not asked for yet, then pending.
  CHECK(state.Plan(kStyle).ops.empty());
  CHECK((state.TakeImagesToCheck() == Strings{"pin"}));
  CHECK(state.Plan(kStyle).ops.empty());
  state.StyleListsRequested();
  state.ImageChecked("other", false);
  CHECK(!state.NeedsStyleLists());
  state.ImageChecked("pin", false);
  CHECK(state.NeedsStyleLists());
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"image pin p1", "add source s {raster}",
                              "restore s", "add layer a a before "}));
  CHECK(!plan.ops.empty() && plan.ops[0].overlay_id == 1 &&
        plan.ops[0].version != 0);
  StyleSnapshot style = Perform(kStyle, plan);
  CHECK(state.Plan(style).ops.empty());
  // The installed image isn't checked again.
  CHECK(state.TakeImagesToCheck().empty());

  // New pixels of the installed image are set at once.
  state.StyleListsRequested();
  auto now = SetImage(state, 1, "pin", "p2");
  CHECK((Ops(now) == Strings{"image pin p2"}));
  CHECK(!state.NeedsStyleLists());
  CHECK(state.Plan(style).ops.empty());

  // A second image: the overlay stays while the image is checked.
  CHECK(SetImage(state, 1, "flag", "f").empty());
  CHECK(state.Plan(style).ops.empty());
  CHECK((state.TakeImagesToCheck() == Strings{"flag"}));
  CHECK(state.Plan(style).ops.empty());
  state.ImageChecked("flag", false);
  CHECK((Ops(state.Plan(style)) == Strings{"image flag f"}));

  Apply(state, Command::OverlayRemoveImage(1, "pin"));
  CHECK((Ops(state.Plan(style)) == Strings{"remove image pin"}));
  // An image that the overlay doesn't have.
  state.StyleListsRequested();
  Apply(state, Command::OverlayRemoveImage(1, "pin"));
  CHECK(!state.NeedsStyleLists());
}

TEST(OverlayWithSomethingInstalledStaysWhileAnImageIsChecked) {
  OverlayState state;
  state.StyleLoaded();
  // Overlay 1 has a source; overlay 2 only layers of the style's source;
  // overlay 3 only an image.
  SetJsonSource(state, 1, "s");
  SetLayers(state, 2, {Layer("a", "openmaptiles")});
  SetImage(state, 3, "pin");
  state.TakeImagesToCheck();
  state.ImageChecked("pin", false);
  StyleSnapshot style = Perform(kStyle, state.Plan(kStyle));
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "a"}));
  // Each gets an image that isn't checked yet: nothing is removed.
  SetImage(state, 2, "flag-2");
  SetImage(state, 3, "flag-3");
  CHECK(state.Plan(style).ops.empty());
  // An overlay with nothing installed waits.
  SetJsonSource(state, 4, "t");
  SetImage(state, 4, "flag-4");
  CHECK(state.Plan(style).ops.empty());
  CHECK((state.TakeImagesToCheck() == Strings{"flag-2", "flag-3", "flag-4"}));
  for (const char* id : {"flag-2", "flag-3", "flag-4"}) {
    state.ImageChecked(id, false);
  }
  CHECK((Ops(state.Plan(style)) ==
         Strings{"image flag-2 p", "image flag-3 p", "image flag-4 p",
                 "add source t {raster}", "restore t"}));
  // The image is all that is left to remove.
  for (int64_t id : {1, 2, 4}) Apply(state, Command::OverlayRemove(id));
  Apply(state, Command::OverlayRemoveImage(3, "flag-3"));
  style = Perform(style, state.Plan(style));
  Apply(state, Command::OverlayRemove(3));
  CHECK(state.NeedsStyleLists());
  CHECK((Ops(state.Plan(style)) == Strings{"remove image pin"}));
}

TEST(ImageIdOfTheStyleIsAConflict) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetImage(state, 1, "pin");
  state.StyleLoaded();
  CHECK((state.TakeImagesToCheck() == Strings{"pin"}));
  state.ImageChecked("pin", true);
  CHECK((Ops(state.Plan(kStyle)) == Strings{"report 0 pin"}));
  // The next style has no such image.
  state.StyleLoaded();
  CHECK((state.TakeImagesToCheck() == Strings{"pin"}));
  state.ImageChecked("pin", false);
  CHECK((Ops(state.Plan(kStyle)) ==
         Strings{"image pin p", "add source s {raster}", "restore s"}));
}

TEST(ImageOfAnotherOverlayIsNotSetAtOnce) {
  OverlayState state;
  state.StyleLoaded();
  SetImage(state, 1, "pin", "p1");
  state.TakeImagesToCheck();
  state.ImageChecked("pin", false);
  CHECK((Ops(state.Plan(kStyle)) == Strings{"image pin p1"}));
  // Overlay 2 sets an image with the ID that overlay 1 installed.
  state.StyleListsRequested();
  CHECK(SetImage(state, 2, "pin", "p2").empty());
  CHECK(state.NeedsStyleLists());
  CHECK((Ops(state.Plan(kStyle)) == Strings{"image pin p2"}));
}

// Layer changes (design D338).

TEST(PropertiesOfAnInstalledLayerAreSetAtOnce) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  state.StyleListsRequested();
  auto now = Apply(state, Command::OverlaySetLayerProperties(
                              1, "b", "b2",
                              {{"line-color", "\"red\""}, {"minzoom", "3"}}));
  CHECK((Ops(now) ==
         Strings{"property b line-color=\"red\"", "property b minzoom=3"}));
  CHECK(now.size() == 2 && now[0].overlay_id == 1 && now[0].version != 0 &&
        now[0].version == now[1].version);
  // The layer isn't removed or added.
  CHECK(!state.NeedsStyleLists());
  state.MarkDirty();
  CHECK(state.Plan(style).ops.empty());
  // A style load adds the layer with its new JSON.
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) ==
         Strings{"add source s {raster}", "restore s", "add layer b b2 before ",
                 "add layer a a before b"}));
  // A layer that the overlay doesn't have.
  state.StyleListsRequested();
  CHECK(Apply(state, Command::OverlaySetLayerProperties(1, "z", "z2", {{"a", "1"}}))
            .empty());
  CHECK(!state.NeedsStyleLists());
}

TEST(PropertiesOfALayerThatIsNotInstalledWaitForThePlan) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a")});
  state.StyleLoaded();
  state.StyleListsRequested();
  CHECK(Apply(state, Command::OverlaySetLayerProperties(1, "a", "a2", {{"p", "1"}}))
            .empty());
  CHECK(state.NeedsStyleLists());
  StyleSnapshot style = Perform(kStyle, state.Plan(kStyle));
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "a"}));

  // The layer is replaced, and before the plan runs its properties change:
  // the plan adds the layer with the last JSON.
  SetLayers(state, 1, {Layer("a", "s", "a3")});
  CHECK(Apply(state, Command::OverlaySetLayerProperties(1, "a", "a4", {{"p", "2"}}))
            .empty());
  CHECK((Ops(state.Plan(style)) ==
         Strings{"remove layer a", "add layer a a4 before "}));
}

TEST(ChangedLayerIsReplacedAndTheOthersStay) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  SetLayers(state, 1, {Layer("a", "s", "a2"), Layer("b")});
  OverlayPlan plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"remove layer a", "add layer a a2 before b"}));
  style = Perform(style, plan);
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "a", "b"}));

  // A layer leaves, one arrives.
  SetLayers(state, 1, {Layer("b"), Layer("c")});
  plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"remove layer a", "add layer c c before "}));
  style = Perform(style, plan);
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "b", "c"}));

  // The same layers: nothing to do.
  SetLayers(state, 1, {Layer("b"), Layer("c")});
  CHECK(state.Plan(style).ops.empty());
}

TEST(UnchangedLayersWithNewPlacementAreMoved) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  SetLayers(state, 1, {Layer("a"), Layer("b")},
            {PlacementKind::kBelowLayer, "labels"});
  OverlayPlan plan = state.Plan(style);
  CHECK((Ops(plan) ==
         Strings{"move layer b before labels", "move layer a before b"}));
  CHECK((Ids(Perform(style, plan)) ==
         Strings{"background", "roads", "a", "b", "labels"}));
}

TEST(OverlaysAtOneAnchorAreAddedInOrder) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 2, {Layer("late")}, kTop, {2, 0});
  SetLayers(state, 1, {Layer("early")}, kTop, {1, 0});
  state.StyleLoaded();
  CHECK((Ids(Perform(kStyle, state.Plan(kStyle))) ==
         Strings{"background", "roads", "labels", "early", "late"}));
}

TEST(MissingAnchorIsReportedOncePerStyleLoad) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a")}, {PlacementKind::kBelowLayer, "gone"});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"report 2 gone", "add source s {raster}",
                              "restore s", "add layer a a before "}));
  CHECK(!plan.ops.empty() && plan.ops[0].failure == OverlayFailure::kAnchorMissing);
  StyleSnapshot style = Perform(kStyle, plan);
  state.MarkDirty();
  CHECK(state.Plan(style).ops.empty());
  state.StyleLoaded();
  CHECK(Ops(state.Plan(kStyle)).front() == "report 2 gone");
}

// Removal.

TEST(RemovedOverlayLosesLayersThenSourcesThenImages) {
  OverlayState state;
  SetImage(state, 1, "pin");
  StyleSnapshot style = Install(state);
  state.TakeImagesToCheck();
  state.ImageChecked("pin", false);
  style = Perform(style, state.Plan(style));
  CHECK((Ids(style) == Strings{"background", "roads", "labels", "a", "b"}));
  state.StyleListsRequested();
  Apply(state, Command::OverlayRemove(1));
  CHECK(state.NeedsStyleLists());
  OverlayPlan plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"remove layer a", "remove layer b",
                              "remove source s", "remove image pin"}));
  style = Perform(style, plan);
  CHECK((Ids(style) == Ids(kStyle)));
  // Nothing is left to do or to remove.
  state.MarkDirty();
  CHECK(!state.NeedsStyleLists());
  CHECK(state.SourceKinds().empty());
}

TEST(RemovedSourceIsRemovedAfterItsLayers) {
  OverlayState state;
  StyleSnapshot style = Install(state);
  state.StyleListsRequested();
  Apply(state, Command::OverlayRemoveSource(1, "s"));
  CHECK(state.NeedsStyleLists());
  CHECK((Ops(state.Plan(style)) ==
         Strings{"remove layer a", "remove layer b", "remove source s"}));
  // A source that the overlay doesn't have.
  state.StyleListsRequested();
  Apply(state, Command::OverlayRemoveSource(1, "s"));
  CHECK(!state.NeedsStyleLists());
}

TEST(StyleLoadInstallsTheOverlaysAgain) {
  OverlayState state;
  Install(state);
  state.StyleListsRequested();
  state.StyleLoaded();
  CHECK(state.NeedsStyleLists());
  CHECK((Ops(state.Plan(kStyle)) ==
         Strings{"add source s {raster}", "restore s", "add layer b b before ",
                 "add layer a a before b"}));
}

TEST(StyleLoadForgetsWhatToRemove) {
  OverlayState state;
  Install(state);
  Apply(state, Command::OverlayRemove(1));
  state.StyleLoaded();
  CHECK(!state.NeedsStyleLists());
  CHECK(state.Plan(kStyle).ops.empty());
}

// Rejections (design D341).

TEST(RejectedOverlayIsRemovedUntilItChanges) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a"), Layer("b")});
  SetJsonSource(state, 2, "t");
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  StyleSnapshot style = Perform(kStyle, plan);
  state.StyleListsRequested();

  // MapLibre rejects the layer "b": reported once, with a new plan.
  uint64_t version = VersionOf(plan, "b");
  CHECK(state.Rejected(1, "b", version));
  CHECK(state.NeedsStyleLists());
  CHECK(!state.Rejected(1, "b", version));
  CHECK(!state.Rejected(1, "a", VersionOf(plan, "a")));
  // The overlay leaves the style, and the other overlay stays.
  plan = state.Plan(style);
  CHECK((Ops(plan) ==
         Strings{"remove layer a", "remove layer b", "remove source s"}));
  style = Perform(style, plan);
  state.MarkDirty();
  CHECK(state.Plan(style).ops.empty());

  // A change installs it again.
  SetLayers(state, 1, {Layer("a"), Layer("b", "s", "b2")});
  plan = state.Plan(style);
  CHECK((Ops(plan) == Strings{"add source s {raster}", "restore s",
                              "add layer b b2 before ", "add layer a a before b"}));
  CHECK(state.Rejected(1, "b", VersionOf(plan, "b")));
}

TEST(RejectionOfAnotherVersionIsIgnored) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a")});
  SetImage(state, 1, "pin");
  state.StyleLoaded();
  state.TakeImagesToCheck();
  state.ImageChecked("pin", false);
  OverlayPlan plan = state.Plan(kStyle);
  uint64_t layer = VersionOf(plan, "a");
  uint64_t source = VersionOf(plan, "s");
  uint64_t image = VersionOf(plan, "pin");
  CHECK(layer != 0 && source != 0 && image != 0);
  state.StyleListsRequested();
  // An overlay, an item or a version that the state doesn't have.
  CHECK(!state.Rejected(9, "a", layer));
  CHECK(!state.Rejected(1, "z", layer));
  CHECK(!state.Rejected(1, "a", layer + 100));
  CHECK(!state.Rejected(1, "s", source + 100));
  CHECK(!state.Rejected(1, "pin", image + 100));
  CHECK(!state.NeedsStyleLists());
  // A source and an image are rejected as a layer is.
  CHECK(state.Rejected(1, "s", source));
  SetJsonSource(state, 1, "s", "{raster 2}");
  CHECK(!state.Rejected(1, "s", source));
  CHECK(state.Rejected(1, "pin", image));
}

TEST(StyleLoadEndsARejection) {
  OverlayState state;
  SetJsonSource(state, 1, "s");
  SetLayers(state, 1, {Layer("a")});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK(state.Rejected(1, "a", VersionOf(plan, "a")));
  state.StyleLoaded();
  plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{"add source s {raster}", "restore s",
                              "add layer a a before "}));
  // Rejected again after the style load: reported again.
  CHECK(state.Rejected(1, "a", VersionOf(plan, "a")));
}

}  // namespace
