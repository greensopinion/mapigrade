import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import '../../tool/elevation.dart';

/// A tile whose pixel (x, y) has the elevation that [elevation] returns, to
/// 1/256 m.
img.Image _tile(double Function(int x, int y) elevation) {
  final tile = img.Image(width: elevationTileSize, height: elevationTileSize);
  for (var y = 0; y < elevationTileSize; y++) {
    for (var x = 0; x < elevationTileSize; x++) {
      final v = ((elevation(x, y) + 32768) * 256).round();
      tile.setPixelRgb(x, y, v >> 16, (v >> 8) & 0xff, v & 0xff);
    }
  }
  return tile;
}

void main() {
  test('a Terrarium pixel decodes to its elevation', () {
    expect(terrariumElevation(128, 0, 0), 0);
    expect(terrariumElevation(135, 118, 128), 1910.5);
    expect(terrariumElevation(127, 255, 0), -1);
  });

  test('a coordinate maps to its pixel among the tiles of a zoom', () {
    final (x, y) = elevationPixel(0, 0, 1);
    expect(x, 512);
    expect(y, closeTo(512, 1e-9));
    final (west, north) = elevationPixel(-180, 85.0511287798, 0);
    expect(west, 0);
    expect(north, closeTo(0, 1e-6));
  });

  test('the elevation is interpolated between pixel centers', () async {
    // At zoom 0 the one tile covers the world. The elevation is 10 m per
    // pixel to the east and 100 m per pixel to the south.
    final loads = <(int, int, int)>[];
    final tiles = ElevationTiles((z, x, y) async {
      loads.add((z, x, y));
      return _tile((x, y) => x * 10.0 + y * 100.0);
    }, zoom: 0);
    // Longitude 0 and latitude 0 are the corner of the pixels 255 and 256.
    expect(await tiles.at(0, 0), closeTo(255.5 * 10 + 255.5 * 100, 0.01));
    // A quarter of a pixel east of the center of pixel 256.
    final lon = 0.75 * 360 / elevationTileSize;
    expect(await tiles.at(lon, 0), closeTo(256.25 * 10 + 255.5 * 100, 0.01));
    expect(loads, [(0, 0, 0)], reason: 'the tile is read once');
  });

  test('pixels on both sides of a tile edge are read', () async {
    final loads = <(int, int)>{};
    final tiles = ElevationTiles((z, x, y) async {
      loads.add((x, y));
      return _tile((_, _) => x * 1000.0 + y * 100.0);
    }, zoom: 1);
    // The corner of the four tiles of zoom 1.
    expect(await tiles.at(0, 0), closeTo((0 + 1000 + 100 + 1100) / 4, 0.01));
    expect(loads, {(0, 0), (1, 0), (0, 1), (1, 1)});
  });
}
