// The outcome of MapTexture::ReplaceSessionTarget() (design D328 of the
// report-failed-target-replacement change). It tells the caller which target
// no session uses afterwards.
#pragma once

namespace map_texture {

enum class TargetReplacement {
  // The session renders into the new target.
  kCompleted,
  // The session refused the replacement and renders into the previous target.
  kRefused,
  // The session accepted the replacement, which didn't complete successfully.
  // The map has no session, and the map thread attaches a new one.
  kSessionEnded,
};

}  // namespace map_texture
