// Tests of mapigrade's compatibility with a device, run by run.sh. Every test
// follows the rules against flaky tests in CONTRIBUTING.md.
import 'dart:async';
import 'dart:typed_data';

import 'package:device_tests/device_test_support.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart';

// Smaller than every phone screen in both orientations.
const _size = Size(300, 300);

MapigradeMap _map(
  DeviceMap map,
  String style, {
  Key? key,
  MapigradeCamera initialCamera = camera,
  List<Widget> children = const [],
}) => MapigradeMap(
  key: key,
  style: StyleSource.json(style),
  initialCamera: initialCamera,
  onError: map.errors.add,
  children: children,
);

/// A symbol layer that draws a square of [side] logical pixels at [center].
Future<Widget> _squareIcon(Offset center, int side, Color color) async {
  const scale = 4;
  final bytes = await png(side * scale, side * scale, color);
  return MapigradeStyleOverlay(
    sources: {
      'icon': OverlaySource.geoJsonMap({
        'type': 'Feature',
        'properties': <String, Object>{},
        'geometry': {'type': 'Point', 'coordinates': position(center)},
      }),
    },
    images: {
      'square': OverlayStyleImage(
        MemoryImage(Uint8List.fromList(bytes), scale: scale.toDouble()),
      ),
    },
    layers: const [
      {
        'id': 'icon',
        'type': 'symbol',
        'source': 'icon',
        'layout': {
          'icon-image': 'square',
          'icon-allow-overlap': true,
          'icon-ignore-placement': true,
        },
      },
    ],
  );
}

const _terrainTarget = LatLng(0.004, 0);
const _terrainCamera = MapigradeCamera(
  center: LatLng(0, 0),
  zoom: 13,
  pitch: 60,
);

/// A style with ground at an altitude of 3,000 m and a red circle on it at
/// [_terrainTarget].
Future<String> _terrainStyle() async {
  // In terrarium encoding.
  const altitude = 3000 + 32768;
  final tile = await png(
    256,
    256,
    const Color.fromARGB(255, altitude ~/ 256, altitude % 256, 0),
  );
  return style(
    white,
    sources: {
      'dem': {
        'type': 'raster-dem',
        'encoding': 'terrarium',
        'tiles': [writeTile('dem', tile)],
        'tileSize': 256,
        'maxzoom': 0,
      },
      'target': {
        'type': 'geojson',
        'data': {
          'type': 'Point',
          'coordinates': [_terrainTarget.longitude, _terrainTarget.latitude],
        },
      },
    },
    layers: [
      {
        'id': 'target',
        'type': 'circle',
        'source': 'target',
        'paint': {
          'circle-radius': 8,
          'circle-color': hex(red),
          'circle-pitch-alignment': 'map',
        },
      },
    ],
    properties: {
      'terrain': {'source': 'dem', 'exaggeration': 1},
    },
  );
}

/// The problem if [pixels] don't show the circle of [_terrainStyle] where
/// the displayed frame of [state] projects it onto the raised ground.
String? _circleOffTerrain(Pixels pixels, MapigradeMapState state) {
  var sum = Offset.zero;
  var count = 0;
  for (var y = 0; y < pixels.height; y++) {
    for (var x = 0; x < pixels.width; x++) {
      final [r, g, b] = pixels.at(x, y);
      if (r > 150 && g < 100 && b < 100) {
        sum += Offset(x + 0.5, y + 0.5);
        count++;
      }
    }
  }
  final frame = state.displayedFrame;
  if (count == 0 || frame == null) return 'no circle on the terrain';
  final circle = sum / count.toDouble();
  final raised = frame.project(_terrainTarget);
  final flat = frame.positionOfClip(frame.clipOf(_terrainTarget));
  debugPrint(
    'DEVICE_TEST circle ${describe(circle)}, terrain ${describe(raised)}, '
    'flat ${describe(flat)}',
  );
  if (raised == null || (circle - raised).distance > 12) {
    return 'circle at ${describe(circle)}, expected on the terrain at '
        '${describe(raised)}';
  }
  if ((circle - flat).distance < 24) {
    return 'circle at ${describe(circle)}, as without terrain '
        '${describe(flat)}';
  }
  return null;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  deviceTest('colors', (tester, map) async {
    const background = Color(0xFF3366CC);
    const fill = Color(0xFFE6B31A);
    final json = style(
      background,
      sources: {
        'west': {
          'type': 'geojson',
          'data': polygon(const Rect.fromLTRB(-300, -300, 0, 300)),
        },
      },
      layers: [
        {
          'id': 'west',
          'type': 'fill',
          'source': 'west',
          'paint': {'fill-color': hex(fill)},
        },
      ],
    );
    await tester.pumpWidget(
      MaterialApp(home: map.frame(_size, _map(map, json))),
    );
    await map.expectPixels(
      (pixels) =>
          pixels.problem('fill', const Offset(75, 150), fill) ??
          pixels.problem('background', const Offset(225, 150), background),
    );
  });

  deviceTest('layer_types', (tester, map) async {
    // The middle of each layer's cell, in logical pixels from the center of
    // the map. The raster layer covers the map, under the other layers.
    const cells = {
      'fill': Offset(-100, -75),
      'line': Offset(0, -75),
      'circle': Offset(100, -75),
      'symbol': Offset(-100, 75),
      'fill-extrusion': Offset(0, 75),
      'raster': Offset(100, 75),
    };
    Rect cell(String type) =>
        Rect.fromCenter(center: cells[type]!, width: 80, height: 80);
    Map<String, Object> source(Map<String, Object> geometry) => {
      'type': 'geojson',
      'data': geometry,
    };
    final color = hex(red);
    final json = style(
      white,
      sources: {
        'raster': {
          'type': 'raster',
          'tiles': [writeTile('raster', await png(256, 256, green))],
          'tileSize': 256,
          'maxzoom': 0,
        },
        'fill': source(polygon(cell('fill'))),
        'line': source({
          'type': 'LineString',
          'coordinates': [
            position(cell('line').centerLeft),
            position(cell('line').centerRight),
          ],
        }),
        'circle': source({
          'type': 'Point',
          'coordinates': position(cells['circle']!),
        }),
        'fill-extrusion': source(polygon(cell('fill-extrusion'))),
      },
      layers: [
        {
          'id': 'raster',
          'type': 'raster',
          'source': 'raster',
          'paint': {'raster-fade-duration': 0},
        },
        {
          'id': 'fill',
          'type': 'fill',
          'source': 'fill',
          'paint': {'fill-color': color},
        },
        {
          'id': 'line',
          'type': 'line',
          'source': 'line',
          'paint': {'line-color': color, 'line-width': 40},
        },
        {
          'id': 'circle',
          'type': 'circle',
          'source': 'circle',
          'paint': {'circle-color': color, 'circle-radius': 40},
        },
        {
          'id': 'fill-extrusion',
          'type': 'fill-extrusion',
          'source': 'fill-extrusion',
          'paint': {
            'fill-extrusion-color': color,
            'fill-extrusion-height': 10000,
          },
        },
      ],
    );
    final icon = await _squareIcon(cells['symbol']!, 60, red);
    await tester.pumpWidget(
      MaterialApp(home: map.frame(_size, _map(map, json, children: [icon]))),
    );
    await map.expectPixels((pixels) {
      final problems = [
        for (final MapEntry(key: type, value: offset) in cells.entries)
          pixels.problem(
            type,
            _size.center(offset),
            type == 'raster' ? green : red,
            hue: true,
          ),
      ].nonNulls;
      return problems.isEmpty ? null : problems.join('; ');
    });
  });

  deviceTest('terrain', (tester, map) async {
    await tester.pumpWidget(
      MaterialApp(
        home: map.frame(
          _size,
          _map(map, await _terrainStyle(), initialCamera: _terrainCamera),
        ),
      ),
    );
    final state = tester.state<MapigradeMapState>(find.byType(MapigradeMap));
    await map.expectPixels((pixels) => _circleOffTerrain(pixels, state));
  });

  // A new size in each Flutter frame made an Adreno driver crash while the
  // map drew terrain (design D516 of the fix-adreno-terrain-resize-crash
  // change). The device has animations turned off, so the test sets each
  // size.
  deviceTest('terrain_resize', (tester, map) async {
    const small = Size(300, 150);
    const large = Size(300, 300);
    final size = ValueNotifier(small);
    addTearDown(size.dispose);
    final json = await _terrainStyle();
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: size,
          builder: (context, value, _) =>
              map.frame(value, _map(map, json, initialCamera: _terrainCamera)),
        ),
      ),
    );
    final state = tester.state<MapigradeMapState>(find.byType(MapigradeMap));
    Future<void> expectTerrain(Size expected) => map.expectPixels(
      (pixels) => pixels.size != expected
          ? 'size ${pixels.width} x ${pixels.height}'
          : _circleOffTerrain(pixels, state),
    );
    Future<void> animate(Size from, Size to) async {
      const duration = Duration(milliseconds: 320);
      final watch = Stopwatch()..start();
      while (watch.elapsed < duration) {
        size.value = Size.lerp(
          from,
          to,
          watch.elapsedMicroseconds / duration.inMicroseconds,
        )!;
        await tester.pump();
      }
      size.value = to;
      await tester.pump();
    }

    await expectTerrain(small);
    for (var i = 0; i < 5; i++) {
      await animate(small, large);
      await animate(large, small);
    }
    await expectTerrain(small);
    // The first size isn't the last, so a map that keeps a frame of its first
    // size fails.
    await animate(small, large);
    await expectTerrain(large);
  });

  deviceTest('enlarge', (tester, map) async {
    const side = 40;
    final icon = await _squareIcon(Offset.zero, side, red);
    final json = style(blue);
    final size = ValueNotifier(const Size(120, 120));
    addTearDown(size.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: size,
          builder: (context, value, _) =>
              map.frame(value, _map(map, json, children: [icon])),
        ),
      ),
    );
    for (final next in const [Size(120, 120), Size(120, 240), Size(240, 240)]) {
      size.value = next;
      await map.expectPixels((pixels) {
        final expected = '${next.width} x ${next.height}';
        if (pixels.size != next) {
          return 'size ${pixels.width} x ${pixels.height}, expected $expected';
        }
        final center = next.center(Offset.zero);
        const outside = side / 2 + 10;
        final problems = [
          pixels.problem('center', center, red, hue: true),
          for (final offset in const [
            Offset(-outside, 0),
            Offset(outside, 0),
            Offset(0, -outside),
            Offset(0, outside),
          ])
            pixels.problem(
              '${describe(offset)} from the center',
              center + offset,
              blue,
            ),
          for (final corner in [
            const Offset(5, 5),
            Offset(next.width - 5, 5),
            Offset(5, next.height - 5),
            Offset(next.width - 5, next.height - 5),
          ])
            pixels.problem('corner ${describe(corner)}', corner, blue),
        ].nonNulls;
        return problems.isEmpty ? null : '$expected: ${problems.join('; ')}';
      });
    }
  });

  deviceTest('lifecycle', (tester, map) async {
    final content = ValueNotifier((0, red));
    addTearDown(content.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder(
          valueListenable: content,
          builder: (context, value, _) => map.frame(
            _size,
            _map(map, style(value.$2), key: ValueKey(value.$1)),
          ),
        ),
      ),
    );
    Future<void> expectColor(String when) => map.expectPixels(
      (pixels) =>
          pixels.problem(when, _size.center(Offset.zero), content.value.$2),
    );
    await expectColor('created');

    final texture = tester
        .state<MapigradeMapState>(find.byType(MapigradeMap))
        .map!;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const ColoredBox(color: Colors.black),
        ),
      ),
    );
    await map.until(
      () => texture.stats().sleeps > 0 ? null : 'the covered map is awake',
    );
    content.value = (0, green);
    await tester.pump();
    navigator.pop();
    await expectColor('uncovered');

    for (final (i, color) in [blue, red, green].indexed) {
      content.value = (i + 1, color);
      await expectColor('created again');
    }
  });
}
