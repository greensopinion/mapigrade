// Tests of command_queue.h.
#include <thread>
#include <vector>

#include "check.h"
#include "command_queue.h"

using map_texture::Command;
using map_texture::CommandQueue;
using map_texture::Viewport;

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

}  // namespace
