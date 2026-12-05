// Elevations from Mapterhorn's tiles (design D385 of flyover-terrain-pitch).
// The tiles are WebP images of 512 pixels in the Terrarium encoding, as
// https://tiles.mapterhorn.com/tilejson.json states.
import 'dart:math' as math;

import 'package:image/image.dart' as img;

const elevationTileUrl = 'https://tiles.mapterhorn.com/{z}/{x}/{y}.webp';
const elevationTileSize = 512;

/// About 14 m per pixel at the latitude of the stages.
const elevationZoom = 12;

/// The elevation in metres of a Terrarium pixel.
double terrariumElevation(num r, num g, num b) =>
    r * 256.0 + g + b / 256.0 - 32768.0;

/// The position of a coordinate in the pixels of all tiles of [zoom].
(double x, double y) elevationPixel(double lon, double lat, int zoom) {
  final size = elevationTileSize * math.pow(2, zoom).toDouble();
  final sinLat = math.sin(lat * math.pi / 180);
  return (
    (lon + 180) / 360 * size,
    (0.5 - math.log((1 + sinLat) / (1 - sinLat)) / (4 * math.pi)) * size,
  );
}

/// Reads elevations from the tiles of [zoom] that [load] returns, and keeps
/// the tiles it has read.
class ElevationTiles {
  ElevationTiles(this.load, {this.zoom = elevationZoom});

  final Future<img.Image> Function(int z, int x, int y) load;
  final int zoom;
  final _tiles = <(int, int), img.Image>{};

  /// The elevation in metres at a coordinate: the bilinear interpolation of
  /// the four pixels whose centers surround it.
  Future<double> at(double lon, double lat) async {
    final (px, py) = elevationPixel(lon, lat, zoom);
    // A pixel's value is the elevation at its center.
    final x = px - 0.5, y = py - 0.5;
    final x0 = x.floor(), y0 = y.floor();
    final fx = x - x0, fy = y - y0;
    final top = _lerp(await _pixel(x0, y0), await _pixel(x0 + 1, y0), fx);
    final bottom = _lerp(
      await _pixel(x0, y0 + 1),
      await _pixel(x0 + 1, y0 + 1),
      fx,
    );
    return _lerp(top, bottom, fy);
  }

  Future<double> _pixel(int x, int y) async {
    final max = elevationTileSize * (1 << zoom) - 1;
    x = x.clamp(0, max);
    y = y.clamp(0, max);
    final key = (x ~/ elevationTileSize, y ~/ elevationTileSize);
    final tile = _tiles[key] ??= await load(zoom, key.$1, key.$2);
    final pixel = tile.getPixel(x % elevationTileSize, y % elevationTileSize);
    return terrariumElevation(pixel.r, pixel.g, pixel.b);
  }
}

double _lerp(double a, double b, double t) => a + (b - a) * t;
