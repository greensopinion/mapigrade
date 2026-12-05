// The images of a surface target's display slots (design D323 of the
// android-target-cleanup change): the image of each slot, the images that
// the map thread freed and can't close, and the image a sleep keeps for
// Flutter to display (design D299 of the light-sleep-when-covered change).
//
// The class makes no platform call. Each operation returns the handles that
// the caller closes, in the order in which it closes them; a handle is
// returned to close once. An empty handle is Handle{}.
//
// The slots' images are guarded by the caller's BufferState lock, except in
// TakeAll(), which runs after the map thread has stopped. An internal mutex
// guards the deferred images and the kept image.
#pragma once

#include <mutex>
#include <utility>
#include <vector>

#include "buffer_state.h"

namespace map_texture {

template <typename Handle>
class ImageSlots {
 public:
  struct Display {
    // The deferred images, to close before the image is given to Flutter.
    std::vector<Handle> deferred;
    // The image to give to Flutter, or empty if the slot has none.
    Handle image{};
    // The kept image, which the given image replaces, to close after it.
    Handle kept{};
  };

  // The listener thread, under the BufferState lock: `image` becomes the image
  // of `slot`. Returns the images to close: the deferred images, then the
  // image that the slot had, if any.
  std::vector<Handle> Publish(int slot, Handle image) {
    std::vector<Handle> to_close = TakeDeferred();
    Handle replaced = std::exchange(images_[slot], image);
    if (replaced != Handle{}) to_close.push_back(replaced);
    return to_close;
  }

  // The platform thread, under the BufferState lock: Dart chose the frame in
  // `slot`. The first image given to Flutter after a wake replaces the kept
  // image.
  Display Displayed(int slot) {
    Display display;
    display.deferred = TakeDeferred();
    display.image = images_[slot];
    if (display.image != Handle{}) display.kept = TakeKept();
    return display;
  }

  // The map thread, under the BufferState lock, before a sleep that keeps the
  // displayed frame: the image of `slot` becomes the kept image. A previous
  // kept image is deferred.
  void KeepLocked(int slot) {
    std::lock_guard lock(deferred_mutex_);
    if (kept_ != Handle{}) deferred_.push_back(kept_);
    kept_ = images_[slot];
    images_[slot] = Handle{};
  }

  // Under the BufferState lock, on any thread: `slot` was freed. Returns its
  // image to close, or empty if it has none or `can_close` is false, as on the
  // map thread; the image is then deferred.
  Handle Freed(int slot, bool can_close) {
    Handle image = std::exchange(images_[slot], Handle{});
    if (image == Handle{} || can_close) return image;
    std::lock_guard lock(deferred_mutex_);
    deferred_.push_back(image);
    return Handle{};
  }

  std::vector<Handle> TakeDeferred() {
    std::lock_guard lock(deferred_mutex_);
    return std::exchange(deferred_, {});
  }

  Handle TakeKept() {
    std::lock_guard lock(deferred_mutex_);
    return std::exchange(kept_, Handle{});
  }

  Handle Kept() {
    std::lock_guard lock(deferred_mutex_);
    return kept_;
  }

  // After the map thread has stopped: every image, the slots' images first,
  // then the deferred images and the kept image.
  std::vector<Handle> TakeAll() {
    std::vector<Handle> all;
    for (Handle& image : images_) {
      if (image != Handle{}) all.push_back(std::exchange(image, Handle{}));
    }
    std::lock_guard lock(deferred_mutex_);
    for (Handle image : deferred_) all.push_back(image);
    deferred_.clear();
    if (kept_ != Handle{}) all.push_back(std::exchange(kept_, Handle{}));
    return all;
  }

 private:
  Handle images_[kMaxBufferCount] = {};
  std::mutex deferred_mutex_;
  std::vector<Handle> deferred_;
  Handle kept_{};
};

}  // namespace map_texture
