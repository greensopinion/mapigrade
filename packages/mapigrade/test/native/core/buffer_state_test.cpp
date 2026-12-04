// Tests of buffer_state.h.
#include <chrono>
#include <cstdint>
#include <thread>
#include <vector>

#include "buffer_state.h"
#include "check.h"

using map_texture::BufferState;
using map_texture::Command;
using map_texture::CommandQueue;
using map_texture::FrameInfo;
using Slot = map_texture::BufferState::Slot;

namespace {

FrameInfo Frame(uint64_t id) {
  FrameInfo info;
  info.frame_id = id;
  return info;
}

int PresentIndex(BufferState& state, int index) {
  return state.Present(index, [](const BufferState::Presented&) {}).index;
}

// Acquires slot `index`, as the map thread does, and publishes frame `id`
// into it. Returns false if the slot wasn't free.
bool PublishAt(BufferState& state, int index, uint64_t id) {
  if (state.AcquireFree(index) != index) return false;
  state.Publish(index, Frame(id));
  return true;
}

TEST(EmptyStateHasNothingToPresent) {
  BufferState state;
  auto presented = state.Present(0, [](const BufferState::Presented&) {});
  CHECK(presented.index == -1);
  CHECK(!presented.is_new);
  CHECK(state.AcquireFree(-1) == 0);
}

TEST(AcquirePrefersCurrentTarget) {
  BufferState state;
  CHECK(state.AcquireFree(2) == 2);
  CHECK(state.slot(2) == Slot::kRendering);
}

TEST(ReleasedSlotIsFree) {
  BufferState state;
  int index = state.AcquireFree(-1);
  state.Release(index);
  CHECK(state.slot(index) == Slot::kFree);
  CHECK(state.AcquireFree(index) == index);
}

TEST(ReadySlotIsNotFree) {
  BufferState state;
  CHECK(state.AcquireFree(0) == 0);
  state.Publish(0, Frame(1));
  CHECK(state.slot(0) == Slot::kReady);
  int next = state.AcquireFree(0);
  CHECK(next != 0);
  CHECK(next >= 0);
}

TEST(ChosenSlotStaysHeldUntilLaterChosenSlotIsPresented) {
  BufferState state;
  // Dart chooses slot 0, then slot 1. Flutter presents 0, then 1.
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.SelectNewest() == 1);
  CHECK(PresentIndex(state, 0) == 0);
  CHECK(state.slot(0) == Slot::kHeld);
  CHECK(state.slot(1) == Slot::kHeld);
  CHECK(PresentIndex(state, 1) == 1);
  CHECK(state.slot(0) == Slot::kFree);
  CHECK(state.slot(1) == Slot::kHeld);
}

TEST(ChosenSlotIsHeldBeforeAnyPresent) {
  BufferState state;
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.SelectNewest() == 1);
  // Neither has been presented, so a raster of either may still run.
  CHECK(state.slot(0) == Slot::kHeld);
  CHECK(state.slot(1) == Slot::kHeld);
}

TEST(PresentedSlotStaysHeldUntilAnotherSlotIsPresented) {
  BufferState state;
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  CHECK(PresentIndex(state, 0) == 0);
  // Presenting it again, or a slot Dart didn't choose, frees nothing.
  CHECK(PresentIndex(state, 0) == 0);
  CHECK(PresentIndex(state, 2) == -1);
  CHECK(state.slot(0) == Slot::kHeld);
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.SelectNewest() == 1);
  CHECK(state.slot(0) == Slot::kHeld);
  CHECK(PresentIndex(state, 1) == 1);
  CHECK(state.slot(0) == Slot::kFree);
}

TEST(ChoiceWithoutNewFrameChangesNothing) {
  BufferState state;
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.SelectNewest() == 1);
  // No newer frame: nothing is chosen, and slot 1 stays the slot chosen last.
  CHECK(state.SelectNewest() == -1);
  CHECK(state.SelectNewest() == -1);
  CHECK(state.slot(1) == Slot::kHeld);
  CHECK(PresentIndex(state, 1) == 1);
  CHECK(state.slot(0) == Slot::kFree);
  CHECK(state.slot(1) == Slot::kHeld);
}

TEST(ReplacedReadyFrameFreesItsSlot) {
  BufferState state;
  CHECK(PublishAt(state, 0, 1));
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.slot(0) == Slot::kFree);
  CHECK(state.slot(1) == Slot::kReady);
  // The newer frame is chosen.
  FrameInfo chosen;
  CHECK(state.SelectNewest([&](int, const FrameInfo& info) {
    chosen = info;
  }) == 1);
  CHECK(chosen.frame_id == 2);
  CHECK(state.slot(0) == Slot::kFree);
  CHECK(state.slot(1) == Slot::kHeld);
}

TEST(NothingToChooseWithoutReadySlot) {
  BufferState state;
  bool called = false;
  CHECK(state.SelectNewest([&](int, const FrameInfo&) { called = true; }) ==
        -1);
  CHECK(!called);
  CHECK(state.slot(0) == Slot::kFree);
  // A frame still rendering, or queued on Android, isn't finished.
  int index = state.AcquireFree(-1);
  CHECK(state.SelectNewest() == -1);
  CHECK(state.slot(index) == Slot::kRendering);
  state.Publish(index, Frame(5));
  CHECK(!state.LatestReadyChosen());
  CHECK(state.SelectNewest() == index);
  CHECK(state.LatestReadyChosen());
}

TEST(PresentReportsNewFramesOnce) {
  BufferState state;
  CHECK(PublishAt(state, 1, 7));
  CHECK(state.SelectNewest() == 1);
  auto first = state.Present(1, [](const BufferState::Presented&) {});
  CHECK(first.index == 1);
  CHECK(first.info.frame_id == 7);
  CHECK(first.is_new);
  auto again = state.Present(1, [](const BufferState::Presented&) {});
  CHECK(again.index == 1);
  CHECK(!again.is_new);
}

TEST(PresentRunsCallbackWithResult) {
  BufferState state;
  CHECK(PublishAt(state, 2, 3));
  CHECK(state.SelectNewest() == 2);
  int seen = -1;
  state.Present(2, [&](const BufferState::Presented& p) { seen = p.index; });
  CHECK(seen == 2);
}

TEST(NewFramesHaveIncreasingDisplayTime) {
  BufferState state;
  int64_t previous = 0;
  for (uint64_t id = 1; id <= 20; ++id) {
    int index = state.AcquireFree(-1);
    CHECK(index >= 0);
    state.Publish(index, Frame(id));
    CHECK(state.SelectNewest() == index);
    int64_t before = map_texture::DisplayClockUs();
    auto presented =
        state.Present(index, [](const BufferState::Presented&) {});
    int64_t after = map_texture::DisplayClockUs();
    CHECK(presented.is_new);
    CHECK(presented.display_time_us >= before);
    CHECK(presented.display_time_us <= after);
    CHECK(presented.display_time_us >= previous);
    previous = presented.display_time_us;
    std::this_thread::sleep_for(std::chrono::microseconds(100));
    auto again = state.Present(index, [](const BufferState::Presented&) {});
    CHECK(!again.is_new);
    CHECK(again.display_time_us == 0);
  }
}

// In each Flutter frame Dart chooses the newest ready frame and the raster
// thread presents the slot chosen in the previous Flutter frame. The map
// renders two frames per Flutter frame, the second ahead of Dart's choice.
TEST(FourSlotsAlwaysHaveAFreeSlot) {
  BufferState state;
  uint64_t next_frame = 1;
  int ready = -1;
  uint64_t ready_frame = 0;
  int chosen_before = -1;
  for (int flutter_frame = 0; flutter_frame < 50; ++flutter_frame) {
    int chosen = -1;
    if (ready >= 0) {
      CHECK(state.SelectNewest() == ready);
      chosen = ready;
      ready = -1;
    }
    if (chosen_before >= 0) PresentIndex(state, chosen_before);
    for (int render = 0; render < 2; ++render) {
      int index = state.AcquireFree(-1);
      CHECK(index >= 0);
      if (index < 0) return;
      ready_frame = next_frame++;
      state.Publish(index, Frame(ready_frame));
      ready = index;
    }
    if (chosen >= 0) chosen_before = chosen;
  }
  CHECK(state.max_in_use() <= 4);
}

TEST(NoFreeSlotWithoutPresent) {
  BufferState state;
  for (uint64_t frame = 1; frame <= 4; ++frame) {
    int index = state.AcquireFree(-1);
    CHECK(index >= 0);
    state.Publish(index, Frame(frame));
    CHECK(state.SelectNewest() == index);
    CHECK(state.LatestReadyChosen());
  }
  CHECK(state.AcquireFree(-1) == -1);
  CHECK(state.max_in_use() == 4);
}

// Android's release rule (design D133): Dart chooses A, B, C and D in order.
TEST(HeldUntilThreeLaterChoices) {
  BufferState state(map_texture::kChoiceReleasedBufferCount,
                    BufferState::ReleaseRule::kLaterChoices);
  for (int slot = 0; slot < 4; ++slot) {
    CHECK(PublishAt(state, slot, slot + 1));
    CHECK(state.SelectNewest() == slot);
    CHECK(state.slot(0) == (slot < 3 ? Slot::kHeld : Slot::kFree));
  }
  CHECK(state.slot(1) == Slot::kHeld);
  CHECK(state.slot(2) == Slot::kHeld);
  CHECK(state.slot(3) == Slot::kHeld);
}

TEST(ChoiceWithoutNewFrameDoesNotCountWithLaterChoices) {
  BufferState state(map_texture::kChoiceReleasedBufferCount,
                    BufferState::ReleaseRule::kLaterChoices);
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.SelectNewest() == 1);
  CHECK(PublishAt(state, 2, 3));
  CHECK(state.SelectNewest() == 2);
  for (int i = 0; i < 5; ++i) CHECK(state.SelectNewest() == -1);
  CHECK(state.slot(0) == Slot::kHeld);
  CHECK(PublishAt(state, 3, 4));
  CHECK(state.SelectNewest() == 3);
  CHECK(state.slot(0) == Slot::kFree);
  CHECK(state.slot(1) == Slot::kHeld);
}

TEST(PresentFreesNothingWithLaterChoices) {
  BufferState state(map_texture::kChoiceReleasedBufferCount,
                    BufferState::ReleaseRule::kLaterChoices);
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  CHECK(PublishAt(state, 1, 2));
  CHECK(state.SelectNewest() == 1);
  CHECK(PresentIndex(state, 1) == 1);
  CHECK(state.slot(0) == Slot::kHeld);
}

// Android (design D133): in each Flutter frame Dart chooses the newest ready
// frame. The map, paced by its own clock, renders two frames in some Flutter
// frames, and each frame's image arrives only after the next render has
// started. Then three slots are held, one is ready, one queued and one
// rendering.
TEST(SixSlotsAlwaysHaveAFreeSlotWithLaterChoices) {
  BufferState state(map_texture::kChoiceReleasedBufferCount,
                    BufferState::ReleaseRule::kLaterChoices);
  uint64_t next_frame = 1;
  uint64_t queued_frame = 0;
  for (int flutter_frame = 0; flutter_frame < 50; ++flutter_frame) {
    int renders = flutter_frame % 2 == 0 ? 2 : 1;
    for (int render = 0; render < renders; ++render) {
      int index = state.AcquireFree(-1);
      CHECK(index >= 0);
      if (index < 0) return;
      uint64_t frame = next_frame++;
      state.Expect(index, frame);
      CHECK(!state.Queue(index, Frame(frame)));
      // The image of the frame queued before arrives.
      if (queued_frame != 0) {
        int published = -1;
        FrameInfo info;
        bool known = false;
        CHECK(state.OnImage(queued_frame, &published, &info, &known,
                            [](int) {}) ==
              BufferState::ImageResult::kPublished);
      }
      queued_frame = frame;
    }
    // Dart chooses the newest ready frame, the one published last.
    for (int i = 0; i < map_texture::kChoiceReleasedBufferCount; ++i) {
      if (state.slot(i) == Slot::kReady) {
        CHECK(state.SelectNewest() == i);
      }
    }
  }
  CHECK(state.max_in_use() == 6);
}

TEST(FreedSlotsAreReported) {
  BufferState state(map_texture::kChoiceReleasedBufferCount,
                    BufferState::ReleaseRule::kLaterChoices);
  std::vector<int> freed;
  state.set_on_freed([&](int slot) { freed.push_back(slot); });
  // A ready frame replaced by a newer one.
  CHECK(PublishAt(state, 0, 1));
  CHECK(PublishAt(state, 1, 2));
  CHECK((freed == std::vector<int>{0}));
  // The release rule.
  CHECK(state.SelectNewest() == 1);
  for (int slot = 2; slot < 5; ++slot) {
    CHECK(PublishAt(state, slot, slot + 1));
    CHECK(state.SelectNewest() == slot);
  }
  CHECK((freed == std::vector<int>{0, 1}));
  // A render that published nothing.
  CHECK(state.AcquireFree(0) == 0);
  state.Release(0);
  CHECK((freed == std::vector<int>{0, 1, 0}));
  // A reset reports each slot in use.
  state.WithLock([&](int) { state.ResetLocked(); });
  CHECK((freed == std::vector<int>{0, 1, 0, 2, 3, 4}));
}

TEST(LatestReadyChosenPacesRendering) {
  BufferState state;
  CHECK(state.LatestReadyChosen());  // No frame yet.
  CHECK(PublishAt(state, 0, 1));
  CHECK(!state.LatestReadyChosen());
  CHECK(state.SelectNewest() == 0);
  CHECK(state.LatestReadyChosen());
  CHECK(PublishAt(state, 1, 2));
  CHECK(!state.LatestReadyChosen());
}

TEST(ResetFreesAllSlots) {
  BufferState state;
  CHECK(PublishAt(state, 0, 1));
  CHECK(state.SelectNewest() == 0);
  PresentIndex(state, 0);
  CHECK(PublishAt(state, 1, 2));
  int chosen_seen = -2;
  state.WithLock([&](int chosen) {
    chosen_seen = chosen;
    state.ResetLocked();
  });
  CHECK(chosen_seen == 0);
  for (int i = 0; i < map_texture::kBufferCount; ++i) {
    CHECK(state.slot(i) == Slot::kFree);
  }
  CHECK(PresentIndex(state, 0) == -1);
  CHECK(state.SelectNewest() == -1);
  CHECK(state.LatestReadyChosen());
  int none_seen = -2;
  state.WithLock([&](int chosen) { none_seen = chosen; });
  CHECK(none_seen == -1);
}

TEST(ReduceMemoryUseKeepsOrder) {
  CommandQueue queue;
  queue.Push(Command::StyleUrl("a"));
  queue.Push(Command::ReduceMemoryUse());
  queue.Push(Command::Resize({100, 100, 2}));
  queue.Push(Command::ReduceMemoryUse());
  queue.Push(Command::Resize({200, 100, 2}));
  auto commands = queue.TakeAll();
  CHECK(commands.size() == 5);
  CHECK(commands[0].kind == Command::Kind::kStyleUrl);
  CHECK(commands[1].kind == Command::Kind::kReduceMemoryUse);
  CHECK(commands[2].kind == Command::Kind::kResize);
  CHECK(commands[3].kind == Command::Kind::kReduceMemoryUse);
  CHECK(commands[4].viewport.logical_width == 200);
}

}  // namespace
