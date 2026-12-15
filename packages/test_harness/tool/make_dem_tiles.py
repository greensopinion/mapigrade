"""Writes the 256 x 256 PNG tiles that the integration tests load with asset://
URLs, so that the map renders them without network access and in a browser,
where the map can't read files or data: URLs:

- assets/transparent_tile.png: transparent, for a raster source
  (attribution_test.dart);
- assets/flat_dem.png: a DEM tile in terrarium encoding, flat at 0 m
  (style_properties_style.dart);
- assets/cone_dem.png: a DEM tile in terrarium encoding, a cone of 3,000 m
  around its center (terrain_test.dart).

  python3 packages/test_harness/tool/make_dem_tiles.py
"""

import math
import pathlib
import struct
import zlib

SIZE = 256


def write_png(path, pixel):
    """Writes the RGBA PNG whose pixel at (x, y) is pixel(x, y)."""
    rows = b"".join(
        b"\x00" + bytes(c for x in range(SIZE) for c in pixel(x, y))
        for y in range(SIZE)
    )

    def chunk(kind, data):
        body = kind + data
        return struct.pack(">I", len(data)) + body + struct.pack(">I", zlib.crc32(body))

    path.write_bytes(
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", SIZE, SIZE, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 9))
        + chunk(b"IEND", b"")
    )


def cone(x, y):
    # Terrarium: elevation = r * 256 + g + b / 256 - 32768.
    r = math.hypot(x + 0.5 - SIZE / 2, y + 0.5 - SIZE / 2)
    v = 3000 * max(0, 1 - r / 100) + 32768
    return (int(v // 256), math.floor(v) % 256, math.floor((v - math.floor(v)) * 256), 255)


assets = pathlib.Path(__file__).resolve().parent.parent / "assets"
write_png(assets / "transparent_tile.png", lambda x, y: (0, 0, 0, 0))
write_png(assets / "flat_dem.png", lambda x, y: (128, 0, 0, 255))
write_png(assets / "cone_dem.png", cone)
