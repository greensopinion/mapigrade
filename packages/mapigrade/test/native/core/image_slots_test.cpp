// Tests of image_slots.h, with integer handles; 0 is the empty handle.
#include <algorithm>
#include <vector>

#include "check.h"
#include "image_slots.h"

using map_texture::ImageSlots;

namespace {

using Slots = ImageSlots<int>;
using Handles = std::vector<int>;

// Whether `closed` has each of `images` exactly once, and nothing else.
bool ClosedOnce(Handles closed, Handles images) {
  std::sort(closed.begin(), closed.end());
  std::sort(images.begin(), images.end());
  return closed == images;
}

TEST(PublishedImageIsDisplayed) {
  Slots slots;
  CHECK(slots.Publish(2, 10).empty());
  Slots::Display display = slots.Displayed(2);
  CHECK(display.deferred.empty());
  CHECK(display.image == 10);
  CHECK(display.kept == 0);
  // The slot keeps its image until it is freed.
  CHECK(slots.Displayed(2).image == 10);
}

TEST(PublishReturnsReplacedImageAfterDeferredImages) {
  Slots slots;
  slots.Publish(2, 10);
  slots.Publish(3, 20);
  CHECK(slots.Freed(3, /*can_close=*/false) == 0);
  CHECK((slots.Publish(2, 11) == Handles{20, 10}));
  CHECK(slots.Displayed(2).image == 11);
  // Each image was returned to close once.
  CHECK(slots.TakeAll() == Handles{11});
}

TEST(SlotWithoutImageDisplaysNothing) {
  Slots slots;
  Slots::Display display = slots.Displayed(1);
  CHECK(display.image == 0);
  CHECK(display.deferred.empty());
  CHECK(display.kept == 0);
}

TEST(FreedSlotReturnsItsImageToClose) {
  Slots slots;
  slots.Publish(0, 10);
  CHECK(slots.Freed(0, true) == 10);
  CHECK(slots.Freed(0, true) == 0);
  CHECK(slots.Displayed(0).image == 0);
  CHECK(slots.TakeAll().empty());
}

TEST(FreedSlotWithoutImageReturnsNothing) {
  Slots slots;
  CHECK(slots.Freed(3, true) == 0);
  CHECK(slots.Freed(3, false) == 0);
  CHECK(slots.TakeDeferred().empty());
}

TEST(ImageFreedWithoutCloseIsDeferred) {
  Slots slots;
  slots.Publish(0, 10);
  slots.Publish(1, 11);
  CHECK(slots.Freed(0, false) == 0);
  CHECK(slots.Freed(1, false) == 0);
  CHECK((slots.TakeDeferred() == Handles{10, 11}));
  CHECK(slots.TakeDeferred().empty());
}

TEST(PublishReturnsDeferredImages) {
  Slots slots;
  slots.Publish(0, 10);
  slots.Freed(0, false);
  CHECK((slots.Publish(1, 11) == Handles{10}));
  CHECK(slots.Publish(2, 12).empty());
}

TEST(DisplayReturnsDeferredImages) {
  Slots slots;
  slots.Publish(0, 10);
  slots.Freed(0, false);
  slots.Publish(1, 11);
  // Publishing returned 10; free another without closing it.
  slots.Freed(1, false);
  Slots::Display display = slots.Displayed(2);
  CHECK((display.deferred == Handles{11}));
  CHECK(display.image == 0);
}

TEST(KeptImageLeavesItsSlot) {
  Slots slots;
  slots.Publish(4, 10);
  slots.KeepLocked(4);
  CHECK(slots.Kept() == 10);
  CHECK(slots.Displayed(4).image == 0);
  CHECK(slots.Freed(4, true) == 0);
  CHECK(slots.TakeKept() == 10);
  CHECK(slots.Kept() == 0);
  CHECK(slots.TakeKept() == 0);
}

TEST(KeepingAnEmptySlotKeepsNothing) {
  Slots slots;
  slots.KeepLocked(0);
  CHECK(slots.Kept() == 0);
  CHECK(slots.TakeDeferred().empty());
}

TEST(SecondKeepDefersTheFirstKeptImage) {
  Slots slots;
  slots.Publish(0, 10);
  slots.KeepLocked(0);
  slots.Publish(1, 11);
  slots.KeepLocked(1);
  CHECK(slots.Kept() == 11);
  CHECK((slots.TakeDeferred() == Handles{10}));
}

TEST(FirstDisplayedImageReplacesKeptImage) {
  Slots slots;
  slots.Publish(0, 10);
  slots.KeepLocked(0);
  // A display of a slot without an image keeps the kept image.
  CHECK(slots.Displayed(1).kept == 0);
  CHECK(slots.Kept() == 10);
  slots.Publish(1, 11);
  Slots::Display display = slots.Displayed(1);
  CHECK(display.image == 11);
  CHECK(display.kept == 10);
  CHECK(slots.Kept() == 0);
  CHECK(slots.Displayed(1).kept == 0);
}

TEST(TakeAllReturnsSlotsThenDeferredThenKept) {
  Slots slots;
  slots.Publish(0, 10);
  slots.KeepLocked(0);
  slots.Publish(1, 11);
  slots.Freed(1, false);
  slots.Publish(5, 15);
  slots.Publish(2, 12);
  slots.TakeDeferred();
  slots.Publish(3, 13);
  slots.Freed(3, false);
  CHECK((slots.TakeAll() == Handles{12, 15, 13, 10}));
  CHECK(slots.TakeAll().empty());
  CHECK(slots.Kept() == 0);
  CHECK(slots.TakeDeferred().empty());
}

// Each published image is returned to close exactly once, by whichever
// operation ends its use.
TEST(EachImageIsReturnedToCloseOnce) {
  Slots slots;
  Handles closed;
  auto close = [&closed](const Handles& images) {
    closed.insert(closed.end(), images.begin(), images.end());
  };
  auto close_one = [&closed](int image) {
    if (image != 0) closed.push_back(image);
  };
  close(slots.Publish(0, 1));
  close(slots.Publish(1, 2));
  close_one(slots.Freed(0, false));
  close(slots.Publish(2, 3));
  Slots::Display display = slots.Displayed(1);
  close(display.deferred);
  close_one(display.kept);
  slots.KeepLocked(1);
  close_one(slots.Freed(1, true));
  close(slots.Publish(3, 4));
  slots.KeepLocked(3);
  close(slots.Publish(4, 5));
  display = slots.Displayed(4);
  close(display.deferred);
  close_one(display.kept);
  close_one(slots.Freed(2, true));
  close(slots.Publish(5, 6));
  close_one(slots.Freed(5, false));
  close(slots.Publish(0, 7));
  close_one(slots.TakeKept());
  close(slots.TakeAll());
  CHECK(ClosedOnce(closed, {1, 2, 3, 4, 5, 6, 7}));
}

}  // namespace
