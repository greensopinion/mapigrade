// Tests of overlay_state.h.
#include <algorithm>
#include <memory>
#include <string>
#include <vector>

#include "check.h"
#include "overlay_state.h"

using map_texture::Command;
using map_texture::OrderKey;
using map_texture::OverlayOp;
using map_texture::OverlayPlan;
using map_texture::OverlayState;
using map_texture::Placement;
using map_texture::PlacementKind;
using map_texture::StyleLayer;

namespace {

const std::vector<StyleLayer> kStyle = {
    {"background", "background"}, {"roads", "line"}, {"labels", "symbol"}};

void Apply(OverlayState& state, Command command) {
  state.Apply(command.kind, command.overlay);
}

void SetSource(OverlayState& state, int64_t id, int32_t index,
               const char* data, int32_t options = 0) {
  Apply(state, Command::OverlaySetSource(
                   id, index, options, std::make_shared<const std::string>(data)));
}

void SetLayers(OverlayState& state, int64_t id,
               std::vector<std::string> layers,
               std::vector<int32_t> layer_sources = {0},
               Placement placement = {PlacementKind::kTop, ""},
               OrderKey order = {}) {
  Apply(state, Command::OverlaySetLayers(id, std::move(layers),
                                         std::move(layer_sources),
                                         std::move(placement), order));
}

std::string Op(const OverlayOp& op) {
  switch (op.kind) {
    case OverlayOp::Kind::kRemoveLayer:
      return "remove layer " + op.id;
    case OverlayOp::Kind::kRemoveSource:
      return "remove source " + op.id;
    case OverlayOp::Kind::kReportMissingAnchor:
      return "missing " + op.id;
    case OverlayOp::Kind::kAddSource:
      return "add source " + op.id + " options " +
             std::to_string(op.source_options);
    case OverlayOp::Kind::kSetSourceData:
      return "data " + op.id + " " + *op.data;
    case OverlayOp::Kind::kAddLayer:
      return "add layer " + op.id + " " + op.layer_json + " before " +
             op.before + " version " + std::to_string(op.layers_version);
    case OverlayOp::Kind::kMoveLayer:
      return "move layer " + op.id + " before " + op.before;
  }
  return "";
}

std::vector<std::string> Ops(const OverlayPlan& plan) {
  std::vector<std::string> ops;
  for (const OverlayOp& op : plan.ops) ops.push_back(Op(op));
  return ops;
}

// The style's layers after the plan's layer operations.
std::vector<StyleLayer> Perform(std::vector<StyleLayer> layers,
                                const OverlayPlan& plan) {
  auto insert = [&](StyleLayer layer, const std::string& before) {
    auto at = std::find_if(layers.begin(), layers.end(),
                           [&](const StyleLayer& l) { return l.id == before; });
    layers.insert(before.empty() ? layers.end() : at, std::move(layer));
  };
  auto erase = [&](const std::string& id) {
    std::erase_if(layers, [&](const StyleLayer& l) { return l.id == id; });
  };
  for (const OverlayOp& op : plan.ops) {
    if (op.kind == OverlayOp::Kind::kRemoveLayer) {
      erase(op.id);
    } else if (op.kind == OverlayOp::Kind::kAddLayer) {
      erase(op.id);
      insert({op.id, "line"}, op.before);
    } else if (op.kind == OverlayOp::Kind::kMoveLayer) {
      erase(op.id);
      insert({op.id, "line"}, op.before);
    }
  }
  return layers;
}

std::vector<std::string> Ids(const std::vector<StyleLayer>& layers) {
  std::vector<std::string> ids;
  for (const StyleLayer& layer : layers) ids.push_back(layer.id);
  return ids;
}

using Strings = std::vector<std::string>;

// Installs overlay 1 with a source and two top layers in kStyle, and returns
// the style's layers after.
std::vector<StyleLayer> Install(OverlayState& state) {
  SetSource(state, 1, 0, "a");
  SetLayers(state, 1, {"L0", "L1"});
  state.StyleLoaded();
  return Perform(kStyle, state.Plan(kStyle));
}

TEST(OverlaysNeedNoLayerListBeforeStyleLoads) {
  OverlayState state;
  SetSource(state, 1, 0, "a");
  SetLayers(state, 1, {"L0"});
  CHECK(!state.NeedsLayerList());
  state.StyleLoaded();
  CHECK(state.NeedsLayerList());
  state.LayerListRequested();
  CHECK(!state.NeedsLayerList());
}

TEST(OverlaysWithoutWorkNeedNoLayerList) {
  OverlayState state;
  state.StyleLoaded();
  CHECK(!state.NeedsLayerList());
  Apply(state, Command::OverlayRemove(7));
  CHECK(!state.NeedsLayerList());
  Apply(state, Command::OverlayRemoveSource(7, 0));
  CHECK(!state.NeedsLayerList());
  state.MarkDirty();
  CHECK(!state.NeedsLayerList());
}

TEST(InstallAddsSourceThenDataThenLayers) {
  OverlayState state;
  SetSource(state, 1, 0, "a", 1);
  SetLayers(state, 1, {"L0", "L1"});
  state.StyleLoaded();
  CHECK(!state.LayersSubmitted());
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{
             "add source mapigrade-overlay-1-source-0 options 1",
             "data mapigrade-overlay-1-source-0 a",
             "add layer mapigrade-overlay-1-0 L0 before  version 1",
             "add layer mapigrade-overlay-1-1 L1 before  version 1"}));
  CHECK(state.LayersSubmitted());
  std::vector<StyleLayer> layers = Perform(kStyle, plan);
  CHECK((Ids(layers) == Strings{"background", "roads", "labels",
                                "mapigrade-overlay-1-0",
                                "mapigrade-overlay-1-1"}));
  CHECK(state.Plan(layers).ops.empty());
}

TEST(OverlayWithoutLayersIsNotInstalled) {
  OverlayState state;
  SetSource(state, 1, 0, "a");
  state.StyleLoaded();
  CHECK(state.Plan(kStyle).ops.empty());
}

TEST(OverlayIsInstalledOnceItsSourcesExist) {
  OverlayState state;
  SetLayers(state, 1, {"L0"}, {0, 1});
  SetSource(state, 1, 0, "a");
  state.StyleLoaded();
  CHECK(state.Plan(kStyle).ops.empty());
  SetSource(state, 1, 1, "b");
  CHECK((Ops(state.Plan(kStyle)) == Strings{
             "add source mapigrade-overlay-1-source-0 options 0",
             "data mapigrade-overlay-1-source-0 a",
             "add source mapigrade-overlay-1-source-1 options 0",
             "data mapigrade-overlay-1-source-1 b",
             "add layer mapigrade-overlay-1-0 L0 before  version 1"}));
}

TEST(NewDataIsSentAfterTheLayers) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetSource(state, 1, 0, "b");
  CHECK(state.NeedsLayerList());
  CHECK((Ops(state.Plan(layers)) ==
         Strings{"data mapigrade-overlay-1-source-0 b"}));
  CHECK(state.Plan(layers).ops.empty());
}

TEST(ChangedLayersReplaceTheOldOnes) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetLayers(state, 1, {"M0"});
  CHECK(!state.LayersSubmitted());
  OverlayPlan plan = state.Plan(layers);
  CHECK((Ops(plan) == Strings{
             "remove layer mapigrade-overlay-1-1",
             "remove layer mapigrade-overlay-1-0",
             "add layer mapigrade-overlay-1-0 M0 before  version 2"}));
  CHECK(state.LayersSubmitted());
  CHECK(state.Plan(Perform(layers, plan)).ops.empty());
}

TEST(UnchangedLayersWithNewPlacementAreMoved) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetLayers(state, 1, {"L0", "L1"}, {0}, {PlacementKind::kBelowLayer, "roads"});
  OverlayPlan plan = state.Plan(layers);
  CHECK((Ops(plan) == Strings{
             "move layer mapigrade-overlay-1-0 before roads",
             "move layer mapigrade-overlay-1-1 before roads"}));
  CHECK((Ids(Perform(layers, plan)) ==
         Strings{"background", "mapigrade-overlay-1-0",
                 "mapigrade-overlay-1-1", "roads", "labels"}));
}

TEST(ChangedSourceOptionsAddTheSourceAgainWithoutItsLayers) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetSource(state, 1, 0, "b", 1);
  OverlayPlan plan = state.Plan(layers);
  CHECK((Ops(plan) == Strings{
             "remove layer mapigrade-overlay-1-0",
             "remove layer mapigrade-overlay-1-1",
             "remove source mapigrade-overlay-1-source-0",
             "add source mapigrade-overlay-1-source-0 options 1",
             "data mapigrade-overlay-1-source-0 b",
             "add layer mapigrade-overlay-1-0 L0 before  version 1",
             "add layer mapigrade-overlay-1-1 L1 before  version 1"}));
  CHECK(state.Plan(Perform(layers, plan)).ops.empty());
}

TEST(RemovedOverlayLosesLayersThenSources) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetSource(state, 1, 1, "b");
  layers = Perform(layers, state.Plan(layers));
  Apply(state, Command::OverlayRemoveSource(1, 1));
  Apply(state, Command::OverlayRemove(1));
  CHECK(state.NeedsLayerList());
  OverlayPlan plan = state.Plan(layers);
  CHECK((Ops(plan) == Strings{
             "remove layer mapigrade-overlay-1-0",
             "remove layer mapigrade-overlay-1-1",
             "remove source mapigrade-overlay-1-source-0",
             "remove source mapigrade-overlay-1-source-1"}));
  CHECK(Ids(Perform(layers, plan)) == Ids(kStyle));
  CHECK(state.LayersSubmitted());
  CHECK(state.Plan(kStyle).ops.empty());
}

TEST(RemovedSourceIsRemovedAfterTheLayers) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetSource(state, 1, 1, "b");
  layers = Perform(layers, state.Plan(layers));
  Apply(state, Command::OverlayRemoveSource(1, 1));
  Apply(state, Command::OverlayRemoveSource(1, 5));
  SetLayers(state, 1, {"M0"});
  CHECK((Ops(state.Plan(layers)) == Strings{
             "remove layer mapigrade-overlay-1-1",
             "remove layer mapigrade-overlay-1-0",
             "add layer mapigrade-overlay-1-0 M0 before  version 2",
             "remove source mapigrade-overlay-1-source-1"}));
}

TEST(OverlayMissingASourceIsUninstalled) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  Apply(state, Command::OverlayRemoveSource(1, 0));
  OverlayPlan plan = state.Plan(layers);
  CHECK((Ops(plan) == Strings{
             "remove layer mapigrade-overlay-1-0",
             "remove layer mapigrade-overlay-1-1",
             "remove source mapigrade-overlay-1-source-0"}));
  SetSource(state, 1, 0, "b");
  CHECK((Ops(state.Plan(Perform(layers, plan))) == Strings{
             "add source mapigrade-overlay-1-source-0 options 0",
             "data mapigrade-overlay-1-source-0 b",
             "add layer mapigrade-overlay-1-0 L0 before  version 1",
             "add layer mapigrade-overlay-1-1 L1 before  version 1"}));
}

TEST(UnshownOverlayRemovesItsSubmittedSources) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetSource(state, 1, 1, "b");
  layers = Perform(layers, state.Plan(layers));
  SetLayers(state, 1, {"M0", "M1"}, {0, 2});
  CHECK((Ops(state.Plan(layers)) == Strings{
             "remove layer mapigrade-overlay-1-0",
             "remove layer mapigrade-overlay-1-1",
             "remove source mapigrade-overlay-1-source-0",
             "remove source mapigrade-overlay-1-source-1"}));
  CHECK(state.Plan(kStyle).ops.empty());
}

TEST(OverlayRemovedBeforeInstallRemovesNothing) {
  OverlayState state;
  SetSource(state, 1, 0, "a");
  SetLayers(state, 1, {"L0"});
  Apply(state, Command::OverlayRemove(1));
  state.StyleLoaded();
  CHECK(!state.NeedsLayerList());
  CHECK(state.Plan(kStyle).ops.empty());
}

TEST(SourceRemovedBeforeInstallRemovesNothing) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetSource(state, 1, 1, "b");
  Apply(state, Command::OverlayRemoveSource(1, 1));
  CHECK(state.Plan(layers).ops.empty());
}

TEST(OverlayWithoutLayersAnyMoreIsUninstalled) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetLayers(state, 1, {}, {0});
  CHECK((Ops(state.Plan(layers)) == Strings{
             "remove layer mapigrade-overlay-1-0",
             "remove layer mapigrade-overlay-1-1",
             "remove source mapigrade-overlay-1-source-0"}));
}

TEST(StyleLoadInstallsTheOverlaysAgain) {
  OverlayState state;
  Install(state);
  state.LayerListRequested();
  state.StyleLoaded();
  CHECK(state.NeedsLayerList());
  CHECK((Ops(state.Plan(kStyle)) == Strings{
             "add source mapigrade-overlay-1-source-0 options 0",
             "data mapigrade-overlay-1-source-0 a",
             "add layer mapigrade-overlay-1-0 L0 before  version 1",
             "add layer mapigrade-overlay-1-1 L1 before  version 1"}));
}

TEST(StyleLoadForgetsSourcesToRemove) {
  OverlayState state;
  Install(state);
  Apply(state, Command::OverlayRemove(1));
  state.StyleLoaded();
  CHECK(!state.NeedsLayerList());
  CHECK(state.Plan(kStyle).ops.empty());
}

TEST(RejectedLayersAreRemovedUntilTheyChange) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  state.LayerListRequested();
  state.LayersRejected(1, 1);
  CHECK(state.NeedsLayerList());
  OverlayPlan plan = state.Plan(layers);
  CHECK((Ops(plan) == Strings{"remove layer mapigrade-overlay-1-0",
                              "remove layer mapigrade-overlay-1-1"}));
  layers = Perform(layers, plan);
  CHECK(state.Plan(layers).ops.empty());
  SetLayers(state, 1, {"M0"});
  CHECK((Ops(state.Plan(layers)) == Strings{
             "add layer mapigrade-overlay-1-0 M0 before  version 2"}));
}

TEST(RejectionOfOtherLayersVersionIsIgnored) {
  OverlayState state;
  std::vector<StyleLayer> layers = Install(state);
  SetLayers(state, 1, {"M0"});
  layers = Perform(layers, state.Plan(layers));
  state.LayerListRequested();
  state.LayersRejected(1, 1);
  state.LayersRejected(2, 2);
  CHECK(!state.NeedsLayerList());
  CHECK(state.Plan(layers).ops.empty());
}

TEST(StyleLoadEndsARejection) {
  OverlayState state;
  Install(state);
  state.LayersRejected(1, 1);
  state.StyleLoaded();
  CHECK((Ops(state.Plan(kStyle)) == Strings{
             "add source mapigrade-overlay-1-source-0 options 0",
             "data mapigrade-overlay-1-source-0 a",
             "add layer mapigrade-overlay-1-0 L0 before  version 1",
             "add layer mapigrade-overlay-1-1 L1 before  version 1"}));
}

TEST(MissingAnchorIsReportedOncePerStyleLoad) {
  OverlayState state;
  SetSource(state, 1, 0, "a");
  SetLayers(state, 1, {"L0"}, {0}, {PlacementKind::kBelowLayer, "nope"});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{
             "missing nope",
             "add source mapigrade-overlay-1-source-0 options 0",
             "data mapigrade-overlay-1-source-0 a",
             "add layer mapigrade-overlay-1-0 L0 before  version 1"}));
  SetSource(state, 1, 0, "b");
  CHECK((Ops(state.Plan(Perform(kStyle, plan))) ==
         Strings{"data mapigrade-overlay-1-source-0 b"}));
  state.StyleLoaded();
  CHECK(Ops(state.Plan(kStyle)).front() == "missing nope");
}

TEST(OverlaysAtOneAnchorAreAddedInOrder) {
  OverlayState state;
  SetSource(state, 1, 0, "a");
  SetLayers(state, 1, {"A"}, {0}, {}, {0, 2});
  SetSource(state, 2, 0, "b");
  SetLayers(state, 2, {"B"}, {0}, {}, {0, 1});
  state.StyleLoaded();
  OverlayPlan plan = state.Plan(kStyle);
  CHECK((Ops(plan) == Strings{
             "add source mapigrade-overlay-1-source-0 options 0",
             "data mapigrade-overlay-1-source-0 a",
             "add source mapigrade-overlay-2-source-0 options 0",
             "data mapigrade-overlay-2-source-0 b",
             "add layer mapigrade-overlay-1-0 A before labels version 1",
             "add layer mapigrade-overlay-2-0 B before mapigrade-overlay-1-0 "
             "version 1"}));
  CHECK((Ids(Perform(kStyle, plan)) ==
         Strings{"background", "roads", "mapigrade-overlay-2-0",
                 "mapigrade-overlay-1-0", "labels"}));
}

}  // namespace
