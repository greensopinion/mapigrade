// Tests of window_swap.h, with integer surfaces, of which 0 is the empty
// handle, and shared pointers as windows.
#include <memory>

#include "check.h"
#include "window_swap.h"

namespace {

using Window = std::shared_ptr<int>;
using Swap = map_texture::WindowSwap<int, Window>;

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

}  // namespace
