"""Measures marker alignment in a screen recording of the web benchmark with
align=1 (D448 of the web-canvas-element-spike change).

The map draws each marker as a magenta dot, and Flutter draws a green ring
around the same point. For each recorded frame, this finds the rings and the
dots, pairs each ring with the nearest dot, and takes the median
ring-to-dot distance of the frame, in logical pixels (the recording is at
logical resolution). A frame shown with stale markers moves every ring by the
same distance, so the median shows it, while a single ring cut by the map's
edge or by another ring doesn't.

    python3 -I tool/web/align.py <recording.mkv>

Needs numpy.
"""

import json
import subprocess
import sys

import numpy as np

WIDTH, HEIGHT = 1512, 982
# A ring with fewer pixels than this share of the median ring is cut by the
# map's edge or merged with a dot's label, and is left out.
MIN_RING_SHARE = 0.8
# A ring farther than this from every dot has no dot in view.
MAX_PAIR_DISTANCE = 20.0
# A frame with fewer pairs than this has too few markers in view to measure.
MIN_PAIRS = 3


def components(mask):
    """Connected components of a boolean mask: a list of (ys, xs) arrays."""
    ys, xs = np.nonzero(mask)
    if len(ys) == 0:
        return []
    remaining = set(zip(ys.tolist(), xs.tolist()))
    found = []
    while remaining:
        start = remaining.pop()
        stack = [start]
        members = [start]
        while stack:
            y, x = stack.pop()
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    n = (y + dy, x + dx)
                    if n in remaining:
                        remaining.remove(n)
                        stack.append(n)
                        members.append(n)
        found.append(np.array(members))
    return found


def centers(mask, min_pixels):
    result = []
    for members in components(mask):
        if len(members) >= min_pixels:
            result.append((members[:, 1].mean(), members[:, 0].mean(), len(members)))
    return result


def frame_distances(rgb):
    r = rgb[:, :, 0].astype(np.int16)
    g = rgb[:, :, 1].astype(np.int16)
    b = rgb[:, :, 2].astype(np.int16)
    magenta = (r > 170) & (b > 170) & (g < 110)
    green = (g > 170) & (r < 140) & (b < 140)
    dots = centers(magenta, 4)
    rings = centers(green, 20)
    if not rings or not dots:
        return []
    median = np.median([n for _, _, n in rings])
    dot_xy = np.array([(x, y) for x, y, _ in dots])
    distances = []
    for x, y, n in rings:
        if n < MIN_RING_SHARE * median:
            continue
        d = np.hypot(dot_xy[:, 0] - x, dot_xy[:, 1] - y).min()
        if d <= MAX_PAIR_DISTANCE:
            distances.append(float(d))
    return distances


def main():
    path = sys.argv[1]
    decoder = subprocess.Popen(
        ["ffmpeg", "-loglevel", "error", "-i", path, "-fps_mode", "passthrough", "-f", "rawvideo",
         "-pix_fmt", "rgb24", "-"],
        stdout=subprocess.PIPE,
    )
    size = WIDTH * HEIGHT * 3
    per_frame = []
    pairs = 0
    while True:
        data = decoder.stdout.read(size)
        if len(data) < size:
            break
        rgb = np.frombuffer(data, np.uint8).reshape(HEIGHT, WIDTH, 3)
        distances = frame_distances(rgb)
        if len(distances) < MIN_PAIRS:
            continue
        pairs += len(distances)
        per_frame.append(float(np.median(distances)))
    decoder.wait()
    worst = np.array(per_frame)
    result = {
        "frames": len(per_frame),
        "pairsPerFrame": pairs / max(len(per_frame), 1),
        "medianOffsetPerFrame": {
            "p50": float(np.percentile(worst, 50)) if len(worst) else None,
            "p95": float(np.percentile(worst, 95)) if len(worst) else None,
            "max": float(worst.max()) if len(worst) else None,
        },
        "framesOver1px": int((worst > 1).sum()),
        "framesOver2px": int((worst > 2).sum()),
    }
    print("ALIGN_RESULT " + json.dumps(result))


if __name__ == "__main__":
    main()
