// The window surface that a surface target's session presents through, and
// its window, across a replacement (design D332 of the
// report-failed-target-replacement change).
//
// The class makes no platform call. Finish() and Clear() return the surface
// that the caller destroys, with its window, which the caller releases after
// it. An empty handle is Surface{} or Window{}.
//
// The class also records whether the session was given the current surface
// (design D517 of the fix-adreno-terrain-resize-crash change). The record is
// meaningful only while a session is attached.
//
// The map thread is the only caller.
#pragma once

#include <utility>

#include "target_replacement.h"

namespace map_texture {

template <typename Surface, typename Window>
class WindowSwap {
 public:
  struct Retired {
    Surface surface{};
    Window window{};
  };

  Surface surface() const { return surface_; }
  const Window& window() const { return window_; }
  bool session_has_surface() const { return session_has_surface_; }

  // A session attaches with the current surface.
  void Attached() { session_has_surface_ = true; }

  // `surface` and `window` become current. The pair that was current is the
  // previous pair until Finish().
  void Begin(Surface surface, Window window) {
    previous_.surface = std::exchange(surface_, surface);
    previous_had_session_ = std::exchange(session_has_surface_, false);
    previous_.window = std::exchange(window_, std::move(window));
  }

  // Ends a replacement that no session took part in: returns the previous
  // pair.
  Retired Finish() { return std::exchange(previous_, Retired{}); }

  // Ends a replacement of a session's target: returns the pair that no
  // session uses. After a refused replacement that is the pair given to
  // Begin(), and the previous pair is current again (design D331).
  Retired Finish(TargetReplacement replacement) {
    if (replacement != TargetReplacement::kRefused) {
      session_has_surface_ = replacement == TargetReplacement::kCompleted;
      return Finish();
    }
    session_has_surface_ = previous_had_session_;
    Retired refused{std::exchange(surface_, previous_.surface),
                    std::exchange(window_, std::move(previous_.window))};
    previous_ = Retired{};
    return refused;
  }

  // Returns the current pair, and leaves none.
  Retired Clear() {
    session_has_surface_ = false;
    return {std::exchange(surface_, Surface{}),
            std::exchange(window_, Window{})};
  }

 private:
  Surface surface_{};
  Window window_{};
  Retired previous_;
  bool session_has_surface_ = false;
  bool previous_had_session_ = false;
};

}  // namespace map_texture
