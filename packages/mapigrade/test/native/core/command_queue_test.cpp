// Tests of command_queue.h.
#include <memory>
#include <string>
#include <thread>
#include <vector>

#include "check.h"
#include "command_queue.h"

using map_texture::CameraCommand;
using map_texture::Command;
using map_texture::CommandQueue;
using map_texture::FeatureStateTarget;
using map_texture::Placement;
using map_texture::PlacementKind;
using map_texture::StyleCommand;
using map_texture::Viewport;
using Kind = map_texture::Command::Kind;

namespace {

TEST(CommandsKeepOrder) {
  CommandQueue queue;
  queue.Push(Command::StyleUrl("a"));
  queue.Push(Command::Resize({100, 100, 2}));
  queue.Push(Command::StyleJson("{}"));
  queue.Push(Command::Dispose());

  auto commands = queue.TakeAll();
  CHECK(commands.size() == 4);
  CHECK(commands[0].kind == Command::Kind::kStyleUrl);
  CHECK(commands[0].text == "a");
  CHECK(commands[1].kind == Command::Kind::kResize);
  CHECK(commands[2].kind == Command::Kind::kStyleJson);
  CHECK(commands[2].text == "{}");
  CHECK(commands[3].kind == Command::Kind::kDispose);
  CHECK(queue.TakeAll().empty());
}

TEST(StyleCommandsAreNotCoalesced) {
  CommandQueue queue;
  queue.Push(Command::StyleUrl("a"));
  queue.Push(Command::StyleUrl("b"));
  auto commands = queue.TakeAll();
  CHECK(commands.size() == 2);
  CHECK(commands[0].text == "a");
  CHECK(commands[1].text == "b");
}

TEST(ConsecutiveResizesAreCoalesced) {
  CommandQueue queue;
  queue.Push(Command::Resize({100, 100, 1}));
  queue.Push(Command::Resize({200, 100, 1}));
  queue.Push(Command::Resize({300, 100, 2}));
  auto commands = queue.TakeAll();
  CHECK(commands.size() == 1);
  CHECK((commands[0].viewport == Viewport{300, 100, 2}));
}

TEST(ResizesSeparatedByOtherCommandsAreKept) {
  CommandQueue queue;
  queue.Push(Command::Resize({100, 100, 1}));
  queue.Push(Command::StyleUrl("a"));
  queue.Push(Command::Resize({200, 100, 1}));
  auto commands = queue.TakeAll();
  CHECK(commands.size() == 3);
  CHECK(commands[0].viewport.logical_width == 100);
  CHECK(commands[2].viewport.logical_width == 200);
}

TEST(LatestCameraWins) {
  CommandQueue queue;
  CHECK(!queue.TakeCamera().has_value());
  for (int i = 0; i < 100; ++i) queue.SetCamera({0, 0, double(i), 0}, i);
  auto camera = queue.TakeCamera();
  CHECK(camera.has_value());
  CHECK(camera->camera.zoom == 99);
  CHECK(!queue.TakeCamera().has_value());
}

TEST(CameraFromManyThreadsCoalescesToOne) {
  CommandQueue queue;
  std::vector<std::thread> threads;
  for (int t = 0; t < 4; ++t) {
    threads.emplace_back([&queue, t] {
      for (int i = 0; i < 1000; ++i) queue.SetCamera({double(t), 0, 0, 0}, i);
    });
  }
  for (auto& thread : threads) thread.join();
  CHECK(queue.TakeCamera().has_value());
  CHECK(!queue.TakeCamera().has_value());
}

TEST(LatestCameraKeepsItsSequenceNumber) {
  CommandQueue queue;
  queue.SetCamera({0, 0, 1, 0}, 1);
  queue.SetCamera({0, 0, 2, 0}, 2);
  queue.SetCamera({0, 0, 3, 0}, 3);
  auto camera = queue.TakeCamera();
  CHECK(camera.has_value());
  CHECK(camera->seq == 3);
  CHECK(camera->camera.zoom == 3);
}

TEST(FactoriesSetTheirFields) {
  FeatureStateTarget feature{"s", "l", "1", "k"};
  Command set = Command::SetFeatureState(feature, R"({"a": 1})");
  CHECK(set.kind == Kind::kSetFeatureState);
  CHECK(set.text == R"({"a": 1})");
  CHECK(set.feature.source_id == "s" && set.feature.source_layer_id == "l" &&
        set.feature.feature_id == "1" && set.feature.key == "k");
  Command remove = Command::RemoveFeatureState(feature);
  CHECK(remove.kind == Kind::kRemoveFeatureState);
  CHECK(remove.text.empty() && remove.feature.source_id == "s");

  CHECK(Command::ReduceMemoryUse().kind == Kind::kReduceMemoryUse);
  CHECK(Command::Wake().kind == Kind::kWake);
  Command sleep = Command::Sleep(true);
  CHECK(sleep.kind == Kind::kSleep && sleep.keep_displayed);
  CHECK(!Command::Sleep(false).keep_displayed);

  auto data = std::make_shared<const std::string>("{}");
  Command source = Command::OverlaySetSource(
      7, "route", map_texture::SourceKind::kGeoJson, "{\"type\":\"geojson\"}", data);
  CHECK(source.kind == Kind::kOverlaySetSource);
  CHECK(source.overlay.id == 7 && source.overlay.item_id == "route" &&
        source.overlay.source_kind == map_texture::SourceKind::kGeoJson &&
        source.overlay.json == "{\"type\":\"geojson\"}" &&
        source.overlay.data == data);
  Command remove_source = Command::OverlayRemoveSource(7, "route");
  CHECK(remove_source.kind == Kind::kOverlayRemoveSource);
  CHECK(remove_source.overlay.id == 7 && remove_source.overlay.item_id == "route" &&
        remove_source.overlay.data == nullptr);
  Placement below{PlacementKind::kBelowLayer, "road"};
  Command layers = Command::OverlaySetLayers(
      7, {{"a", "route", "{}"}, {"b", "", "{}"}}, below, {5, 7});
  CHECK(layers.kind == Kind::kOverlaySetLayers);
  CHECK(layers.overlay.id == 7 && layers.overlay.layers.size() == 2 &&
        layers.overlay.layers[0].id == "a" &&
        layers.overlay.layers[0].source == "route");
  CHECK(layers.overlay.placement.kind == PlacementKind::kBelowLayer &&
        layers.overlay.placement.below_layer_id == "road");
  CHECK((layers.overlay.order == map_texture::OrderKey{5, 7}));
  Command properties = Command::OverlaySetLayerProperties(
      7, "a", "{\"id\":\"a\"}", {{"line-width", "2"}});
  CHECK(properties.kind == Kind::kOverlaySetLayerProperties);
  CHECK(properties.overlay.id == 7 && properties.overlay.item_id == "a" &&
        properties.overlay.json == "{\"id\":\"a\"}" &&
        properties.overlay.properties.size() == 1 &&
        properties.overlay.properties[0].first == "line-width");
  map_texture::OverlayImage pin;
  pin.pixels = data;
  pin.width = 2;
  pin.sdf = true;
  Command image = Command::OverlaySetImage(7, "pin", pin);
  CHECK(image.kind == Kind::kOverlaySetImage);
  CHECK(image.overlay.id == 7 && image.overlay.item_id == "pin" &&
        image.overlay.image.pixels == data && image.overlay.image.width == 2 &&
        image.overlay.image.sdf);
  Command remove_image = Command::OverlayRemoveImage(7, "pin");
  CHECK(remove_image.kind == Kind::kOverlayRemoveImage);
  CHECK(remove_image.overlay.id == 7 && remove_image.overlay.item_id == "pin");
  Command remove_overlay = Command::OverlayRemove(7);
  CHECK(remove_overlay.kind == Kind::kOverlayRemove && remove_overlay.overlay.id == 7);

  CameraCommand camera;
  camera.type = CameraCommand::Type::kFit;
  camera.request_id = 4;
  camera.north = 1;
  Command for_camera = Command::ForCamera(camera);
  CHECK(for_camera.kind == Kind::kCamera);
  CHECK(for_camera.camera.type == CameraCommand::Type::kFit &&
        for_camera.camera.request_id == 4 && for_camera.camera.north == 1);
  Command style = Command::ForStyle(Kind::kStyleSet, StyleCommand{3, 1, "road", "line-color", "\"red\""});
  CHECK(style.kind == Kind::kStyleSet);
  CHECK(style.style.request_id == 3 && style.style.target == 1 &&
        style.style.layer_id == "road" && style.style.name == "line-color" &&
        style.style.value == "\"red\"");
  CHECK(Command::ForStyle(Kind::kStyleGet, {}).kind == Kind::kStyleGet);

  int runs = 0;
  Command task = Command::TargetTask([&runs] { ++runs; });
  CHECK(task.kind == Kind::kTargetTask);
  task.task();
  Command probe = Command::RestProbe([&runs] { runs += 10; });
  CHECK(probe.kind == Kind::kRestProbe);
  probe.task();
  CHECK(runs == 11);
}

// Only consecutive resizes are coalesced; two consecutive commands of any
// other kind are both kept.
TEST(OnlyResizesAreCoalesced) {
  auto data = std::make_shared<const std::string>("{}");
  const std::vector<Command> commands = {
      Command::StyleUrl("a"),
      Command::StyleJson("{}"),
      Command::ReduceMemoryUse(),
      Command::SetFeatureState({"s", {}, "1", {}}, "{}"),
      Command::RemoveFeatureState({"s", {}, {}, {}}),
      Command::OverlaySetSource(1, "s", map_texture::SourceKind::kGeoJson, "{}", data),
      Command::OverlayRemoveSource(1, "s"),
      Command::OverlaySetLayers(1, {}, {}, {}),
      Command::OverlaySetLayerProperties(1, "a", "{}", {}),
      Command::OverlaySetImage(1, "i", {}),
      Command::OverlayRemoveImage(1, "i"),
      Command::OverlayRemove(1),
      Command::ForCamera({}),
      Command::ForStyle(Kind::kStyleSet, {}),
      Command::ForStyle(Kind::kStyleGet, {}),
      Command::TargetTask([] {}),
      Command::RestProbe([] {}),
      Command::Sleep(false),
      Command::Wake(),
      Command::Dispose(),
  };
  for (const Command& command : commands) {
    CommandQueue queue;
    queue.Push(command);
    queue.Push(command);
    auto taken = queue.TakeAll();
    CHECK(taken.size() == 2);
    CHECK(taken[0].kind == command.kind && taken[1].kind == command.kind);
  }
}

TEST(DisposeQueuedFindsADisposeAnywhereInTheQueue) {
  CommandQueue queue;
  CHECK(!queue.DisposeQueued());
  queue.Push(Command::StyleUrl("a"));
  CHECK(!queue.DisposeQueued());
  queue.Push(Command::Dispose());
  queue.Push(Command::Wake());
  CHECK(queue.DisposeQueued());
  queue.TakeAll();
  CHECK(!queue.DisposeQueued());
}

TEST(HasWorkWithACommandOrACamera) {
  CommandQueue queue;
  CHECK(!queue.HasWork());
  queue.Push(Command::Wake());
  CHECK(queue.HasWork());
  queue.TakeAll();
  CHECK(!queue.HasWork());
  queue.SetCamera({}, 1, 5);
  CHECK(queue.HasWork());
  auto camera = queue.TakeCamera();
  CHECK(camera && camera->set_at_ns == 5);
  CHECK(!queue.HasWork());
}

}  // namespace
