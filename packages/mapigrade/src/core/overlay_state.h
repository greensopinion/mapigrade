// The overlays that the map keeps (design D198 of the
// add-mapigrade-polyline-layer change) and the plan of the FFI operations that
// install them in the style (design D315 of the extract-core-units change,
// D333 to D338 of the add-style-overlay change). Map-thread state.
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

// One FFI operation of an OverlayPlan, or a failure to report.
struct OverlayOp {
  enum class Kind {
    kRemoveLayer,
    kRemoveSource,
    kRemoveImage,
    kReport,
    kSetImage,
    kAddSource,
    kSetSourceData,
    kRestoreFeatureState,
    kAddLayer,
    kMoveLayer,
    kSetLayerProperty,
  };
  Kind kind = Kind::kRemoveLayer;
  // The layer, source or image ID. kReport: the ID that the failure names.
  // kRestoreFeatureState: the source ID.
  std::string id;
  // kReport.
  OverlayFailure failure = OverlayFailure::kIdConflict;
  // kAddSource: the source's JSON. kAddLayer: the layer's JSON object.
  // kSetLayerProperty: the value as JSON.
  std::string json;
  // kSetLayerProperty: the property's name.
  std::string name;
  // kSetSourceData.
  GeoJsonText data;
  // kSetImage.
  OverlayImage image;
  // kAddLayer and kMoveLayer: the layer to place it before, or empty for the
  // top.
  std::string before;
  // kAddSource, kSetSourceData, kAddLayer, kSetLayerProperty and kSetImage:
  // the overlay, and the version of the source, layer or image, which a
  // rejection names.
  int64_t overlay_id = 0;
  uint64_t version = 0;
};

// The operations that make the style match the kept overlays, in the order
// to perform them.
struct OverlayPlan {
  std::vector<OverlayOp> ops;
};

// What the plan reads of the loaded style: its layers in style order and the
// IDs of its sources, each including what overlays added.
struct StyleSnapshot {
  std::vector<StyleLayer> layers;
  std::set<std::string> sources;
};

class OverlayState {
 public:
  // Each version is unique among every source, layer and image of the map,
  // so an installed version equal to a kept one is the same content.
  struct Source {
    SourceKind kind = SourceKind::kJson;
    std::string json;
    uint64_t version = 0;
    GeoJsonText data;
    uint64_t data_version = 0;
  };
  struct Layer {
    OverlayLayerSpec spec;
    uint64_t version = 0;
  };
  struct Image {
    OverlayImage image;
    uint64_t version = 0;
  };
  struct Overlay {
    std::map<std::string, Source> sources;
    std::vector<Layer> layers;
    std::map<std::string, Image> images;
    Placement placement;
    OrderKey order;
    // The version of the last change to the overlay's sources, layers or
    // images, other than GeoJSON data.
    uint64_t change = 0;
    // The `change` at which MapLibre rejected a source, layer or image of the
    // overlay since the last style load, or 0. The overlay isn't installed
    // until it changes or a style loads, so the rejection is reported once.
    uint64_t rejected = 0;
  };

  // Updates the overlays from a kOverlay* command. Returns the operations to
  // perform at once: new data of an installed GeoJSON source, changed
  // properties of an installed layer (design D338), and new pixels of an
  // installed image. Every other change waits for Plan().
  std::vector<OverlayOp> Apply(Command::Kind kind, OverlayCommand& update) {
    std::vector<OverlayOp> now;
    if (kind == Command::Kind::kOverlayRemove) {
      if (overlays_.erase(update.id) > 0) dirty_ = true;
      return now;
    }
    if (kind == Command::Kind::kOverlayRemoveSource ||
        kind == Command::Kind::kOverlayRemoveImage) {
      auto it = overlays_.find(update.id);
      if (it == overlays_.end()) return now;
      size_t erased = kind == Command::Kind::kOverlayRemoveSource
                          ? it->second.sources.erase(update.item_id)
                          : it->second.images.erase(update.item_id);
      if (erased > 0) Changed(it->second);
      return now;
    }
    if (kind == Command::Kind::kOverlaySetLayerProperties) {
      auto it = overlays_.find(update.id);
      if (it == overlays_.end()) return now;
      for (Layer& layer : it->second.layers) {
        if (layer.spec.id != update.item_id) continue;
        uint64_t before = layer.version;
        layer.spec.json = std::move(update.json);
        layer.version = ++next_version_;
        it->second.change = layer.version;
        auto installed = installed_layers_.find(layer.spec.id);
        if (installed == installed_layers_.end() ||
            installed->second.version != before) {
          dirty_ = true;
          return now;
        }
        installed->second.version = layer.version;
        for (auto& [name, value] : update.properties) {
          OverlayOp& op = Add(now, OverlayOp::Kind::kSetLayerProperty,
                              layer.spec.id);
          op.name = std::move(name);
          op.json = std::move(value);
          op.overlay_id = update.id;
          op.version = layer.version;
        }
        return now;
      }
      return now;
    }
    Overlay& overlay = overlays_[update.id];
    if (kind == Command::Kind::kOverlaySetSource) {
      seen_sources_.insert(update.item_id);
      Source& source = overlay.sources[update.item_id];
      bool json_changed = source.version == 0 ||
                          source.kind != update.source_kind ||
                          source.json != update.json;
      if (json_changed) {
        source.kind = update.source_kind;
        source.json = std::move(update.json);
        source.version = ++next_version_;
        if (source.kind != SourceKind::kGeoJson) source.data = nullptr;
        Changed(overlay);
      }
      if (update.data && source.kind == SourceKind::kGeoJson) {
        source.data = std::move(update.data);
        source.data_version = ++next_version_;
        auto installed = installed_sources_.find(update.item_id);
        if (installed != installed_sources_.end() &&
            installed->second.version == source.version) {
          installed->second.data_version = source.data_version;
          SetSourceData(now, update.id, update.item_id, source);
        } else {
          dirty_ = true;
        }
      }
      return now;
    }
    if (kind == Command::Kind::kOverlaySetImage) {
      Image& image = overlay.images[update.item_id];
      image.image = std::move(update.image);
      image.version = ++next_version_;
      overlay.change = image.version;
      auto installed = installed_images_.find(update.item_id);
      if (installed != installed_images_.end() &&
          installed->second.overlay == update.id) {
        installed->second.version = image.version;
        SetImage(now, update.id, update.item_id, image);
      } else {
        dirty_ = true;
      }
      return now;
    }
    // kOverlaySetLayers. A layer whose JSON is unchanged keeps its version,
    // so that it is moved, not added again.
    std::vector<Layer> layers;
    bool changed = update.layers.size() != overlay.layers.size();
    for (size_t i = 0; i < update.layers.size(); ++i) {
      Layer layer;
      for (const Layer& old : overlay.layers) {
        if (old.spec == update.layers[i]) layer.version = old.version;
      }
      if (layer.version == 0) layer.version = ++next_version_;
      layer.spec = std::move(update.layers[i]);
      changed = changed || overlay.layers[i].version != layer.version;
      layers.push_back(std::move(layer));
    }
    overlay.layers = std::move(layers);
    if (changed) Changed(overlay);
    overlay.placement = std::move(update.placement);
    overlay.order = update.order;
    dirty_ = true;
    return now;
  }

  // A style loaded, which removed every source, layer and image that the map
  // added.
  void StyleLoaded() {
    style_loaded_ = true;
    reported_.clear();
    seen_sources_.clear();
    image_checks_.clear();
    installed_sources_.clear();
    installed_layers_.clear();
    installed_images_.clear();
    for (auto& [id, overlay] : overlays_) {
      overlay.rejected = 0;
      for (const auto& [source_id, source] : overlay.sources) {
        seen_sources_.insert(source_id);
      }
    }
    dirty_ = true;
  }

  // Whether the style's sprites have loaded or failed; while they haven't,
  // the images of overlays aren't checked against them (design D334).
  void SetSpritesSettled(bool settled) {
    if (settled == sprites_settled_) return;
    sprites_settled_ = settled;
    dirty_ = true;
  }

  // The IDs of the overlays' images to look up in the style with
  // mln_map_get_style_image(), each returned once per style load.
  std::vector<std::string> TakeImagesToCheck() {
    std::vector<std::string> ids;
    if (!style_loaded_ || !sprites_settled_) return ids;
    for (const auto& [overlay_id, overlay] : overlays_) {
      for (const auto& [id, image] : overlay.images) {
        if (installed_images_.count(id) > 0) continue;
        if (image_checks_.emplace(id, ImageCheck::kPending).second) {
          ids.push_back(id);
        }
      }
    }
    return ids;
  }

  // The style has an image `id` that no overlay added, or has none.
  void ImageChecked(const std::string& id, bool in_style) {
    auto it = image_checks_.find(id);
    if (it == image_checks_.end()) return;
    it->second = in_style ? ImageCheck::kTaken : ImageCheck::kFree;
    dirty_ = true;
  }

  // MapLibre rejected the source, layer or image `item_id` of the overlay
  // `id` at the version `version`, since the last style load. Returns whether
  // to report it: once for each change of the overlay.
  bool Rejected(int64_t id, const std::string& item_id, uint64_t version) {
    auto it = overlays_.find(id);
    if (it == overlays_.end()) return false;
    Overlay& overlay = it->second;
    bool current = false;
    auto source = overlay.sources.find(item_id);
    current = source != overlay.sources.end() &&
              source->second.version == version;
    auto image = overlay.images.find(item_id);
    current = current || (image != overlay.images.end() &&
                          image->second.version == version);
    for (const Layer& layer : overlay.layers) {
      current = current ||
                (layer.spec.id == item_id && layer.version == version);
    }
    if (!current || overlay.rejected == overlay.change) return false;
    overlay.rejected = overlay.change;
    dirty_ = true;
    return true;
  }

  // The style's lists arrived from before a style change, so the overlays
  // need others.
  void MarkDirty() { dirty_ = true; }

  // Whether the overlays changed since the style's lists were last queried, a
  // style has loaded to place them in, and there is something to install or
  // remove. dirty_ stays set while there is nothing.
  bool NeedsStyleLists() const {
    bool work = !overlays_.empty() || !installed_sources_.empty() ||
                !installed_layers_.empty() || !installed_images_.empty();
    return dirty_ && style_loaded_ && work;
  }

  // The style's lists were queried.
  void StyleListsRequested() { dirty_ = false; }

  // The kind of each source of every overlay, by its ID.
  std::map<std::string, SourceKind> SourceKinds() const {
    std::map<std::string, SourceKind> kinds;
    for (const auto& [id, overlay] : overlays_) {
      for (const auto& [source_id, source] : overlay.sources) {
        kinds[source_id] = source.kind;
      }
    }
    return kinds;
  }

  // The operations that install the overlays in the style `style`. Updates
  // the installed state as if each operation succeeds; Rejected() reports a
  // rejection.
  OverlayPlan Plan(const StyleSnapshot& style) {
    OverlayPlan plan;

    // The overlays that the style has room for (design D334).
    std::set<int64_t> eligible;
    for (auto& [id, overlay] : overlays_) {
      if (overlay.rejected != 0 && overlay.rejected == overlay.change) continue;
      if (const std::string* conflict = Conflict(overlay, style)) {
        Report(plan, OverlayFailure::kIdConflict, *conflict);
        continue;
      }
      if (AwaitsImageCheck(overlay) && !HasInstalled(id)) continue;
      eligible.insert(id);
    }

    // The sources and images to have, and the layers of the overlays whose
    // sources exist (design D336).
    std::map<std::string, std::pair<int64_t, const Source*>> want_sources;
    std::map<std::string, std::pair<int64_t, const Image*>> want_images;
    for (int64_t id : eligible) {
      const Overlay& overlay = overlays_.at(id);
      for (const auto& [source_id, source] : overlay.sources) {
        want_sources[source_id] = {id, &source};
      }
      for (const auto& [image_id, image] : overlay.images) {
        auto check = image_checks_.find(image_id);
        // An installed image was free when it was checked.
        if (check != image_checks_.end() &&
            check->second == ImageCheck::kFree) {
          want_images[image_id] = {id, &image};
        }
      }
    }
    std::map<std::string, std::pair<int64_t, const Layer*>> want_layers;
    std::vector<OverlayLayout> layouts;
    for (int64_t id : eligible) {
      const Overlay& overlay = overlays_.at(id);
      const std::string* missing = nullptr;
      for (const Layer& layer : overlay.layers) {
        const std::string& source = layer.spec.source;
        bool exists = source.empty() || want_sources.count(source) > 0 ||
                      (style.sources.count(source) > 0 &&
                       installed_sources_.count(source) == 0);
        if (!exists && missing == nullptr) missing = &source;
      }
      if (missing != nullptr) {
        if (seen_sources_.count(*missing) == 0) {
          Report(plan, OverlayFailure::kSourceMissing, *missing);
        }
        continue;
      }
      if (overlay.layers.empty()) continue;
      OverlayLayout layout{id, overlay.order, overlay.placement, {}};
      for (const Layer& layer : overlay.layers) {
        want_layers[layer.spec.id] = {id, &layer};
        layout.layer_ids.push_back(layer.spec.id);
      }
      layouts.push_back(std::move(layout));
    }

    // Layers first: a source with a layer can't be removed. A layer leaves
    // when no overlay has it at its version, and when its source is replaced.
    auto source_stays = [&](const std::string& id) {
      auto installed = installed_sources_.find(id);
      if (installed == installed_sources_.end()) return true;
      auto want = want_sources.find(id);
      return want != want_sources.end() &&
             want->second.second->version == installed->second.version;
    };
    std::set<std::string> removed_layers;
    for (auto it = installed_layers_.begin(); it != installed_layers_.end();) {
      auto want = want_layers.find(it->first);
      bool stays = want != want_layers.end() &&
                   want->second.second->version == it->second.version &&
                   source_stays(it->second.source);
      if (stays) {
        ++it;
        continue;
      }
      Add(plan.ops, OverlayOp::Kind::kRemoveLayer, it->first);
      removed_layers.insert(it->first);
      it = installed_layers_.erase(it);
    }
    for (auto it = installed_sources_.begin(); it != installed_sources_.end();) {
      if (source_stays(it->first)) {
        ++it;
        continue;
      }
      Add(plan.ops, OverlayOp::Kind::kRemoveSource, it->first);
      it = installed_sources_.erase(it);
    }
    for (auto it = installed_images_.begin(); it != installed_images_.end();) {
      if (want_images.count(it->first) > 0) {
        ++it;
        continue;
      }
      Add(plan.ops, OverlayOp::Kind::kRemoveImage, it->first);
      it = installed_images_.erase(it);
    }

    std::vector<StyleLayer> current;
    std::set<std::string> overlay_layers;
    for (const StyleLayer& layer : style.layers) {
      if (removed_layers.count(layer.id) > 0) continue;
      current.push_back(layer);
      if (installed_layers_.count(layer.id) > 0) overlay_layers.insert(layer.id);
    }
    LayerPlan layer_plan = PlanLayers(current, overlay_layers, layouts);
    for (const std::string& id : layer_plan.missing_layer_ids) {
      Report(plan, OverlayFailure::kAnchorMissing, id);
    }

    // Images, then sources, then the layers that name them.
    for (const auto& [id, want] : want_images) {
      auto installed = installed_images_.find(id);
      if (installed != installed_images_.end() &&
          installed->second.version == want.second->version) {
        continue;
      }
      installed_images_[id] = {want.first, want.second->version};
      SetImage(plan.ops, want.first, id, *want.second);
    }
    for (const auto& [id, want] : want_sources) {
      const Source& source = *want.second;
      auto installed = installed_sources_.find(id);
      if (installed == installed_sources_.end()) {
        OverlayOp& op = Add(plan.ops, OverlayOp::Kind::kAddSource, id);
        op.json = source.json;
        op.overlay_id = want.first;
        op.version = source.version;
        installed_sources_[id] = {want.first, source.version, 0};
        installed = installed_sources_.find(id);
        Add(plan.ops, OverlayOp::Kind::kRestoreFeatureState, id);
      }
      if (source.data && installed->second.data_version != source.data_version) {
        installed->second.data_version = source.data_version;
        SetSourceData(plan.ops, want.first, id, source);
      }
    }
    for (const LayerStep& step : layer_plan.steps) {
      bool add = step.action == LayerStep::Action::kAdd;
      OverlayOp& op = Add(
          plan.ops, add ? OverlayOp::Kind::kAddLayer : OverlayOp::Kind::kMoveLayer,
          step.id);
      op.before = step.before;
      if (!add) continue;
      const Layer& layer = overlays_.at(step.overlay).layers[step.index];
      op.json = layer.spec.json;
      op.overlay_id = step.overlay;
      op.version = layer.version;
      installed_layers_[step.id] = {step.overlay, layer.version,
                                    layer.spec.source};
    }
    return plan;
  }

 private:
  enum class ImageCheck { kPending, kFree, kTaken };
  struct InstalledSource {
    int64_t overlay = 0;
    uint64_t version = 0;
    uint64_t data_version = 0;
  };
  struct InstalledLayer {
    int64_t overlay = 0;
    uint64_t version = 0;
    std::string source;
  };
  struct InstalledImage {
    int64_t overlay = 0;
    uint64_t version = 0;
  };

  static OverlayOp& Add(std::vector<OverlayOp>& ops, OverlayOp::Kind kind,
                        std::string id) {
    OverlayOp& op = ops.emplace_back();
    op.kind = kind;
    op.id = std::move(id);
    return op;
  }

  static void SetSourceData(std::vector<OverlayOp>& ops, int64_t overlay_id,
                            const std::string& id, const Source& source) {
    OverlayOp& op = Add(ops, OverlayOp::Kind::kSetSourceData, id);
    op.data = source.data;
    op.overlay_id = overlay_id;
    op.version = source.version;
  }

  static void SetImage(std::vector<OverlayOp>& ops, int64_t overlay_id,
                       const std::string& id, const Image& image) {
    OverlayOp& op = Add(ops, OverlayOp::Kind::kSetImage, id);
    op.image = image.image;
    op.overlay_id = overlay_id;
    op.version = image.version;
  }

  void Changed(Overlay& overlay) {
    overlay.change = ++next_version_;
    dirty_ = true;
  }

  // Reports `failure` for `id` once per style load.
  void Report(OverlayPlan& plan, OverlayFailure failure, const std::string& id) {
    if (!reported_.emplace(failure, id).second) return;
    Add(plan.ops, OverlayOp::Kind::kReport, id).failure = failure;
  }

  // The ID of a layer, source or image of `overlay` that the style has and no
  // overlay added, or null.
  const std::string* Conflict(const Overlay& overlay,
                              const StyleSnapshot& style) const {
    for (const Layer& layer : overlay.layers) {
      if (installed_layers_.count(layer.spec.id) > 0) continue;
      for (const StyleLayer& in_style : style.layers) {
        if (in_style.id == layer.spec.id) return &layer.spec.id;
      }
    }
    for (const auto& [id, source] : overlay.sources) {
      if (style.sources.count(id) > 0 && installed_sources_.count(id) == 0) {
        return &id;
      }
    }
    for (const auto& [id, image] : overlay.images) {
      auto check = image_checks_.find(id);
      if (check != image_checks_.end() &&
          check->second == ImageCheck::kTaken) {
        return &id;
      }
    }
    return nullptr;
  }

  bool AwaitsImageCheck(const Overlay& overlay) const {
    for (const auto& [id, image] : overlay.images) {
      if (installed_images_.count(id) > 0) continue;
      auto check = image_checks_.find(id);
      if (check == image_checks_.end() ||
          check->second == ImageCheck::kPending) {
        return true;
      }
    }
    return false;
  }

  bool HasInstalled(int64_t id) const {
    for (const auto& [key, installed] : installed_sources_) {
      if (installed.overlay == id) return true;
    }
    for (const auto& [key, installed] : installed_layers_) {
      if (installed.overlay == id) return true;
    }
    for (const auto& [key, installed] : installed_images_) {
      if (installed.overlay == id) return true;
    }
    return false;
  }

  std::map<int64_t, Overlay> overlays_;
  // What the map thread submitted to the style since the last style load.
  std::map<std::string, InstalledSource> installed_sources_;
  std::map<std::string, InstalledLayer> installed_layers_;
  std::map<std::string, InstalledImage> installed_images_;
  // Whether the style has an image with the ID of an overlay's image, looked
  // up once per style load.
  std::map<std::string, ImageCheck> image_checks_;
  bool sprites_settled_ = true;
  uint64_t next_version_ = 0;
  // Whether the overlays changed since the style's lists were last queried.
  bool dirty_ = false;
  // Whether a style has loaded; before that, there is nothing to place the
  // overlays in.
  bool style_loaded_ = false;
  // The failures reported since the last style load.
  std::set<std::pair<OverlayFailure, std::string>> reported_;
  // The IDs of the sources that overlays had since the last style load. A
  // layer that names one waits without a report after the source's overlay
  // removed it (design D336).
  std::set<std::string> seen_sources_;
};

}  // namespace map_texture
