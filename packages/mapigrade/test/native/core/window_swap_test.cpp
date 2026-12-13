// Tests of window_swap.h, with integer surfaces, of which 0 is the empty
// handle, and shared pointers as windows.
#include <memory>

#include "check.h"
#include "window_swap.h"

namespace {

using Window = std::shared_ptr<int>;
using Swap = map_texture::WindowSwap<int, Window>;
using map_texture::TargetReplacement;

Window NewWindow() { return std::make_shared<int>(0); }

TEST(NewSwapHasNoSurface) {
  Swap swap;
  CHECK(swap.surface() == 0);
  CHECK(swap.window() == nullptr);
}

TEST(FirstReplacementRetiresNothing) {
  Swap swap;
  Window window = NewWindow();
  swap.Begin(1, window);
  CHECK(swap.surface() == 1);
  CHECK(swap.window() == window);
  Swap::Retired retired = swap.Finish();
  CHECK(retired.surface == 0);
  CHECK(retired.window == nullptr);
  CHECK(swap.surface() == 1);
  CHECK(swap.window() == window);
}

TEST(ReplacementRetiresPreviousPair) {
  Swap swap;
  Window first = NewWindow();
  Window second = NewWindow();
  swap.Begin(1, first);
  swap.Finish();
  swap.Begin(2, second);
  CHECK(swap.surface() == 2);
  CHECK(swap.window() == second);
  {
    Swap::Retired retired = swap.Finish();
    CHECK(retired.surface == 1);
    CHECK(retired.window == first);
    // The caller's `retired` has the swap's only reference to the window.
    CHECK(first.use_count() == 2);
  }
  CHECK(first.use_count() == 1);
  CHECK(swap.surface() == 2);
  // A second Finish() retires nothing.
  CHECK(swap.Finish().surface == 0);
}

TEST(ClearRetiresCurrentPair) {
  Swap swap;
  Window window = NewWindow();
  swap.Begin(1, window);
  swap.Finish();
  {
    Swap::Retired retired = swap.Clear();
    CHECK(retired.surface == 1);
    CHECK(retired.window == window);
  }
  CHECK(window.use_count() == 1);
  CHECK(swap.surface() == 0);
  CHECK(swap.window() == nullptr);
  CHECK(swap.Clear().surface == 0);
}

// Design D331: after a completed replacement and after one that ended the
// session, no session uses the previous pair.
TEST(CompletedAndEndedReplacementsRetirePreviousPair) {
  for (TargetReplacement replacement :
       {TargetReplacement::kCompleted, TargetReplacement::kSessionEnded}) {
    Swap swap;
    Window first = NewWindow();
    Window second = NewWindow();
    swap.Begin(1, first);
    swap.Finish();
    swap.Begin(2, second);
    Swap::Retired retired = swap.Finish(replacement);
    CHECK(retired.surface == 1);
    CHECK(retired.window == first);
    CHECK(swap.surface() == 2);
    CHECK(swap.window() == second);
  }
}

// Design D331: a session that refused the replacement presents through the
// previous pair, which is current again.
TEST(RefusedReplacementRetiresNewPair) {
  Swap swap;
  Window first = NewWindow();
  Window second = NewWindow();
  swap.Begin(1, first);
  swap.Finish();
  swap.Begin(2, second);
  {
    Swap::Retired retired = swap.Finish(TargetReplacement::kRefused);
    CHECK(retired.surface == 2);
    CHECK(retired.window == second);
    CHECK(second.use_count() == 2);
  }
  CHECK(second.use_count() == 1);
  CHECK(swap.surface() == 1);
  CHECK(swap.window() == first);
  // The previous pair isn't retired a second time.
  CHECK(swap.Finish().surface == 0);
  CHECK(first.use_count() == 2);
}

// Design D517: only a session that was given the current surface can be
// resized in place.
TEST(SessionHasSurfaceAfterAttachAndCompletedReplacement) {
  Swap swap;
  CHECK(!swap.session_has_surface());
  swap.Begin(1, NewWindow());
  swap.Finish();
  CHECK(!swap.session_has_surface());
  swap.Attached();
  CHECK(swap.session_has_surface());

  swap.Begin(2, NewWindow());
  CHECK(!swap.session_has_surface());
  swap.Finish(TargetReplacement::kCompleted);
  CHECK(swap.session_has_surface());
}

TEST(SessionKeepsPreviousSurfaceAfterRefusedReplacement) {
  Swap swap;
  swap.Begin(1, NewWindow());
  swap.Finish();
  swap.Attached();
  swap.Begin(2, NewWindow());
  swap.Finish(TargetReplacement::kRefused);
  CHECK(swap.surface() == 1);
  CHECK(swap.session_has_surface());
}

TEST(NoSessionHasSurfaceAfterEndedReplacementOrClear) {
  Swap ended;
  ended.Begin(1, NewWindow());
  ended.Finish();
  ended.Attached();
  ended.Begin(2, NewWindow());
  ended.Finish(TargetReplacement::kSessionEnded);
  CHECK(!ended.session_has_surface());

  Swap cleared;
  cleared.Begin(1, NewWindow());
  cleared.Finish();
  cleared.Attached();
  cleared.Clear();
  CHECK(!cleared.session_has_surface());
}

TEST(ReplacementWithoutSessionGivesNoSessionTheSurface) {
  Swap swap;
  swap.Begin(1, NewWindow());
  swap.Finish();
  swap.Attached();
  swap.Begin(2, NewWindow());
  swap.Finish();
  CHECK(!swap.session_has_surface());
}

TEST(RefusedFirstReplacementLeavesNoSurface) {
  Swap swap;
  swap.Begin(1, NewWindow());
  Swap::Retired retired = swap.Finish(TargetReplacement::kRefused);
  CHECK(retired.surface == 1);
  CHECK(swap.surface() == 0);
  CHECK(swap.window() == nullptr);
}

}  // namespace
