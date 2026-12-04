// The overlays that the map keeps (design D198 of the
// add-mapigrade-polyline-layer change) and the plan of the FFI operations that
// install them in the style (design D315 of the extract-core-units change).
// Map-thread state.
#pragma once

#include <cstdint>
#include <map>
#include <set>
#include <string>
#include <utility>
#include <vector>

#include "command_queue.h"
#include "overlay.h"

namespace map_texture {

// One FFI operation of an OverlayPlan.
struct OverlayOp {
  enum class Kind {
    kRemoveLayer,
    kRemoveSource,
    kReportMissingAnchor,
    kAddSource,
    kSetSourceData,
    kAddLayer,
    kMoveLayer,
  };
  Kind kind = Kind::kRemoveLayer;
  // The layer or source ID, or the missing kBelowLayer ID.
  std::string id;
  // kAddSource: the source's options.
  int32_t source_options = 0;
  // kSetSourceData.
  GeoJsonText data;
  // kAddLayer: the layer's JSON object, and the overlay and layers version
  // that a rejection of the layer names.
  std::string layer_json;
  int64_t overlay_id = 0;
  uint64_t layers_version = 0;
  // kAddLayer and kMoveLayer: the layer to place it before, or empty for the
  // top.
  std::string before;
};

// The operations that make the style match the kept overlays, in the order
// to perform them (designs D199, D201, D203 and D224 of the
// add-mapigrade-polyline-layer change).
struct OverlayPlan {
  std::vector<OverlayOp> ops;
};

class OverlayState {
 public:
  // Each overlay is what Dart asked for, and what the map thread last
  // submitted for it: the versions count the changes, and a version equal to
  // its submitted value is installed, or being installed. `submitted` is
  // cleared by a style load, which removes every runtime source.
  struct Source {
    GeoJsonText data;
    int32_t options = 0;
    uint64_t data_version = 0;
    uint64_t data_submitted = 0;
    bool submitted = false;
    int32_t submitted_options = 0;
  };
  struct Overlay {
    std::map<int32_t, Source> sources;
    // IDs of sources removed from `sources` that may still be in the style.
    std::vector<std::string> sources_to_remove;
    std::vector<std::string> layers;
    std::vector<int32_t> layer_sources;
    uint64_t layers_version = 0;
    uint64_t layers_submitted = 0;
    // The layers version that MapLibre rejected a layer of since the last
    // style load, or 0. The overlay isn't installed again until its layers
    // change or a style loads, so the rejection is reported once.
    uint64_t layers_rejected = 0;
    Placement placement;
    OrderKey order;
  };

  // Updates the overlays from a kOverlay* command.
  void Apply(Command::Kind kind, OverlayCommand& update) {
    dirty_ = true;
    if (kind == Command::Kind::kOverlayRemove) {
      auto it = overlays_.find(update.id);
      if (it == overlays_.end()) return;
      Overlay& overlay = it->second;
      for (auto& [index, source] : overlay.sources) {
        if (source.submitted) {
          sources_to_remove_.push_back(OverlaySourceId(update.id, index));
        }
      }
      sources_to_remove_.insert(sources_to_remove_.end(),
                                overlay.sources_to_remove.begin(),
                                overlay.sources_to_remove.end());
      overlays_.erase(it);
      return;
    }
    if (kind == Command::Kind::kOverlayRemoveSource) {
      auto it = overlays_.find(update.id);
      if (it == overlays_.end()) return;
      auto source = it->second.sources.find(update.source_index);
      if (source == it->second.sources.end()) return;
      if (source->second.submitted) {
        it->second.sources_to_remove.push_back(
            OverlaySourceId(update.id, update.source_index));
      }
      it->second.sources.erase(source);
      return;
    }
    Overlay& overlay = overlays_[update.id];
    if (kind == Command::Kind::kOverlaySetSource) {
      Source& source = overlay.sources[update.source_index];
      source.data = std::move(update.data);
      source.options = update.source_options;
      ++source.data_version;
      return;
    }
    // Unchanged layers with a new placement or order are moved, not added
    // again.
    if (overlay.layers != update.layers) {
      overlay.layers = std::move(update.layers);
      overlay.layer_sources = std::move(update.layer_sources);
      ++overlay.layers_version;
    }
    overlay.placement = std::move(update.placement);
    overlay.order = update.order;
  }

  // A style loaded, which removed every runtime source and layer.
  void StyleLoaded() {
    style_loaded_ = true;
    missing_anchors_reported_.clear();
    for (auto& [id, overlay] : overlays_) {
      for (auto& [index, source] : overlay.sources) source.submitted = false;
      overlay.sources_to_remove.clear();
      overlay.layers_rejected = 0;
    }
    sources_to_remove_.clear();
    dirty_ = true;
  }

  // MapLibre rejected a layer of the layers version `version` of the overlay
  // `id`, since the last style load.
  void LayersRejected(int64_t id, uint64_t version) {
    auto it = overlays_.find(id);
    if (it == overlays_.end() || it->second.layers_version != version) return;
    it->second.layers_rejected = version;
    dirty_ = true;
  }

  // A layer list arrived from before a style change, so the overlays need
  // another.
  void MarkDirty() { dirty_ = true; }

  // Whether the overlays changed since the layer list was last queried, a
  // style has loaded to place them in, and there is something to install or
  // remove. dirty_ stays set while there is nothing.
  bool NeedsLayerList() const {
    bool work = !overlays_.empty() || !sources_to_remove_.empty();
    return dirty_ && style_loaded_ && work;
  }

  // The layer list was queried.
  void LayerListRequested() { dirty_ = false; }

  // Whether the layers of every overlay are submitted.
  bool LayersSubmitted() const {
    for (const auto& [id, overlay] : overlays_) {
      if (overlay.layers_submitted != overlay.layers_version) return false;
    }
    return true;
  }

  // The operations that install the overlays in the style, whose layers are
  // `layers`. Updates the submitted state as if each operation succeeds;
  // LayersRejected() reports a rejected layer.
  OverlayPlan Plan(const std::vector<StyleLayer>& layers) {
    OverlayPlan plan;
    std::vector<OverlayLayout> layouts;
    for (auto& [id, overlay] : overlays_) {
      // Its layers in the style are removed as stale.
      if (overlay.layers_rejected != 0 &&
          overlay.layers_rejected == overlay.layers_version) {
        continue;
      }
      bool shown = !overlay.layers.empty();
      for (int32_t index : overlay.layer_sources) {
        shown = shown && overlay.sources.count(index) > 0;
      }
      if (shown) {
        // Layers are added again when they changed, and when a submitted
        // source needs adding again, which needs the layers that name it
        // removed.
        bool readd = overlay.layers_version != overlay.layers_submitted;
        for (auto& [index, source] : overlay.sources) {
          readd = readd || (source.submitted &&
                            source.submitted_options != source.options);
        }
        OverlayLayout layout{id, overlay.order, overlay.placement, {}, readd};
        for (size_t i = 0; i < overlay.layers.size(); ++i) {
          layout.layer_ids.push_back(OverlayLayerId(id, i));
        }
        layouts.push_back(std::move(layout));
      } else {
        for (auto& [index, source] : overlay.sources) {
          if (!source.submitted) continue;
          sources_to_remove_.push_back(OverlaySourceId(id, index));
          source.submitted = false;
        }
        sources_to_remove_.insert(sources_to_remove_.end(),
                                  overlay.sources_to_remove.begin(),
                                  overlay.sources_to_remove.end());
        overlay.sources_to_remove.clear();
      }
    }
    LayerPlan layer_plan = PlanLayers(layers, layouts);

    // Layers first: a source with a layer can't be removed.
    for (const std::string& id : layer_plan.remove_stale) {
      Add(plan, OverlayOp::Kind::kRemoveLayer, id);
    }
    for (const std::string& id : sources_to_remove_) {
      Add(plan, OverlayOp::Kind::kRemoveSource, id);
    }
    sources_to_remove_.clear();

    for (const std::string& id : layer_plan.missing_layer_ids) {
      if (missing_anchors_reported_.insert(id).second) {
        Add(plan, OverlayOp::Kind::kReportMissingAnchor, id);
      }
    }

    // New sources before the layers that name them.
    for (const OverlayLayout& layout : layouts) {
      AddSources(plan, layout.id, overlays_.at(layout.id), false);
    }

    for (const OverlayStep& step : layer_plan.steps) {
      Overlay& overlay = overlays_.at(step.id);
      for (const std::string& id : step.remove_first) {
        Add(plan, OverlayOp::Kind::kRemoveLayer, id);
      }
      bool move = step.action == OverlayAction::kMove;
      // The overlay's layers aren't in the style after an install or a
      // replacement, so a source whose options changed can be added again.
      if (!move) AddSources(plan, step.id, overlay, true);
      for (size_t i = 0; i < overlay.layers.size(); ++i) {
        OverlayOp& op =
            Add(plan, move ? OverlayOp::Kind::kMoveLayer : OverlayOp::Kind::kAddLayer,
                OverlayLayerId(step.id, i));
        op.before = step.before;
        if (!move) {
          op.layer_json = overlay.layers[i];
          op.overlay_id = step.id;
          op.layers_version = overlay.layers_version;
        }
      }
      overlay.layers_submitted = overlay.layers_version;
    }

    // Sources that no layer names any more, after the layers that named them
    // were removed above, and data of the sources that stay.
    for (const OverlayLayout& layout : layouts) {
      Overlay& overlay = overlays_.at(layout.id);
      for (const std::string& id : overlay.sources_to_remove) {
        Add(plan, OverlayOp::Kind::kRemoveSource, id);
      }
      overlay.sources_to_remove.clear();
      for (auto& [index, source] : overlay.sources) {
        if (source.data_version == source.data_submitted) continue;
        SetSourceData(plan, OverlaySourceId(layout.id, index), source);
      }
    }
    return plan;
  }

 private:
  static OverlayOp& Add(OverlayPlan& plan, OverlayOp::Kind kind,
                        std::string id) {
    OverlayOp& op = plan.ops.emplace_back();
    op.kind = kind;
    op.id = std::move(id);
    return op;
  }

  // Adds every source of the overlay that isn't submitted, and with
  // `readd_changed_options`, which needs the overlay's layers removed from
  // the style, every source whose options changed since it was submitted.
  static void AddSources(OverlayPlan& plan, int64_t id, Overlay& overlay,
                         bool readd_changed_options) {
    for (auto& [index, source] : overlay.sources) {
      bool again =
          readd_changed_options && source.submitted_options != source.options;
      if (!source.submitted || again) AddSource(plan, id, index, source);
    }
  }

  // Adds the source `index` of the overlay `id` with its options and sends its
  // GeoJSON text, after removing it when it is submitted.
  static void AddSource(OverlayPlan& plan, int64_t id, int32_t index,
                        Source& source) {
    std::string source_id = OverlaySourceId(id, index);
    if (source.submitted) Add(plan, OverlayOp::Kind::kRemoveSource, source_id);
    Add(plan, OverlayOp::Kind::kAddSource, source_id).source_options =
        source.options;
    source.submitted = true;
    source.submitted_options = source.options;
    SetSourceData(plan, source_id, source);
  }

  static void SetSourceData(OverlayPlan& plan, std::string source_id,
                            Source& source) {
    Add(plan, OverlayOp::Kind::kSetSourceData, std::move(source_id)).data =
        source.data;
    source.data_submitted = source.data_version;
  }

  std::map<int64_t, Overlay> overlays_;
  // Sources of removed overlays that may still be in the style.
  std::vector<std::string> sources_to_remove_;
  // Whether the overlays changed since the layer list was last queried.
  bool dirty_ = false;
  // Whether a style has loaded; before that, there is nothing to place the
  // overlays in.
  bool style_loaded_ = false;
  // The kBelowLayer IDs reported missing since the last style load.
  std::set<std::string> missing_anchors_reported_;
};

}  // namespace map_texture
