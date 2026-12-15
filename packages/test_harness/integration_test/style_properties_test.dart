// Integration tests of the style-properties spec (task 3.2 of the
// add-style-properties change): MapigradeStyle changes the loaded style of a
// MapigradeMap and of a MapigradeLayer, and the map draws the changes. The
// style is lib/style_properties_style.dart.
//
//   cd packages/test_harness && flutter test integration_test/style_properties_test.dart -d macos
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_map/flutter_map.dart' as fm;
import 'package:flutter_mapigrade/flutter_mapigrade.dart' show MapigradeLayer;
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart' show MapigradeMapState;
import 'package:test_harness/style_properties_style.dart';

import 'map_events.dart';
import 'test_counts.dart';
import 'web_skips.dart';

const _size = Size(360, 280);
const _initial = MapigradeCamera(center: LatLng(0, 0), zoom: 11);

class _Map {
  final controller = MapigradeController();
  final boundary = GlobalKey();
  final errors = <MapigradeException>[];
  int stylesLoaded = 0;

  /// Called after each style load, after [stylesLoaded] is counted.
  void Function()? onStyleLoaded;

  void styleLoaded() {
    ++stylesLoaded;
    onStyleLoaded?.call();
  }

  MapigradeStyle get style => controller.style;

  /// The color of the pixel at the logical position [p].
  Future<List<int>> pixelAt(Offset p) async {
    final box =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await box.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final o = (p.dy.floor() * image.width + p.dx.floor()) * 4;
    return [bytes.getUint8(o), bytes.getUint8(o + 1), bytes.getUint8(o + 2)];
  }
}

Widget _frame(_Map map, Widget child) => MaterialApp(
  home: Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: map.boundary,
      child: SizedBox.fromSize(size: _size, child: child),
    ),
  ),
);

Widget _mapApp(_Map map, {required StyleSource style}) => _frame(
  map,
  MapigradeMap(
    style: style,
    initialCamera: _initial,
    controller: map.controller,
    onError: map.errors.add,
    onStyleLoaded: map.styleLoaded,
  ),
);

/// A flutter_map map with a MapigradeLayer at the camera of [_initial]; a
/// flutter_map zoom is one more than a MapLibre zoom.
Widget _layerApp(_Map map, String styleJson) => _frame(
  map,
  fm.FlutterMap(
    options: fm.MapOptions(
      initialCenter: _initial.center!,
      initialZoom: _initial.zoom! + 1,
    ),
    children: [
      MapigradeLayer(
        style: StyleSource.json(styleJson),
        controller: map.controller,
        onError: map.errors.add,
        onStyleLoaded: map.styleLoaded,
      ),
    ],
  ),
);

/// Where a map at [_initial] draws [point]: at pitch 0, the map is a Web
/// Mercator projection around the center.
Offset _at(LatLng point) {
  const pxPerDegree = 512 * 2048 / 360;
  return _size.center(Offset.zero) +
      Offset(point.longitude * pxPerDegree, -point.latitude * pxPerDegree);
}

bool _near(List<int> a, List<int> b) {
  for (var i = 0; i < 3; ++i) {
    if ((a[i] - b[i]).abs() > 8) return false;
  }
  return true;
}

/// Pumps until [condition] holds, for at most 20 seconds.
Future<void> _until(
  WidgetTester tester,
  FutureOr<bool> Function() condition,
  String what,
) async {
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (!await condition()) {
    if (DateTime.now().isAfter(deadline)) failTimedOut(what);
    await tester.pump(const Duration(milliseconds: 20));
  }
}

/// Pumps until the map draws [color] at [point].
Future<void> _untilColor(
  WidgetTester tester,
  _Map map,
  LatLng point,
  List<int> color,
  String what,
) async {
  List<int>? last;
  try {
    await _until(tester, () async {
      last = await map.pixelAt(_at(point));
      return _near(last!, color);
    }, what);
  } on TestFailure catch (e) {
    fail('the pixel is $last, not $color: ${e.message}');
  }
}

/// Pumps until a query at [point] finds a feature of the layer [layerId], or
/// with [drawn] false finds none. On web, where a capture has no map pixels,
/// the tests check with it what the map draws.
Future<void> _untilDrawn(
  WidgetTester tester,
  _Map map,
  LatLng point,
  String layerId,
  String what, {
  bool drawn = true,
}) => _until(tester, () async {
  final features = await map.controller.queryRenderedFeatures(
    _at(point),
    radius: 2,
    layerIds: [layerId],
  );
  return features.isNotEmpty == drawn;
}, what);

/// Completes [future] while pumping, so that the map's results arrive.
Future<T> _await<T>(WidgetTester tester, Future<T> future, String what) async {
  T? value;
  Object? error;
  StackTrace? stack;
  var done = false;
  unawaited(
    future.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e, StackTrace s) {
        error = e;
        stack = s;
        done = true;
      },
    ),
  );
  await _until(tester, () => done, what);
  if (error != null) Error.throwWithStackTrace(error!, stack!);
  return value as T;
}

/// The failure of [future], which must complete with a
/// MapigradeStyleException.
Future<MapigradeStyleException> _failure(
  WidgetTester tester,
  Future<Object?> future,
  String what,
) async {
  try {
    await _await(tester, future, what);
  } on MapigradeStyleException catch (e) {
    return e;
  }
  fail('$what completed without a MapigradeStyleException');
}

String _style({List<int> background = backgroundColor}) =>
    stylePropertiesStyle(flatDemTiles, background: background);

/// Shows a MapigradeMap with the style and waits until it draws the water.
Future<_Map> _show(WidgetTester tester) async {
  final map = _Map();
  await tester.pumpWidget(_mapApp(map, style: StyleSource.json(_style())));
  await _until(tester, () => map.stylesLoaded > 0, 'the style');
  await _until(
    tester,
    () =>
        tester
            .state<MapigradeMapState>(find.byType(MapigradeMap))
            .displayedFrame !=
        null,
    'a displayed frame',
  );
  if (kIsWeb) {
    await _untilDrawn(tester, map, waterPoint, 'water', 'the water');
  } else {
    await _untilColor(tester, map, waterPoint, waterColor, 'the water');
  }
  return map;
}

void main() {
  initializeBinding();
  recordMapEvents();


  testWidgets('hide a layer', (tester) async {
    final map = await _show(tester);
    await _await(
      tester,
      map.style.setLayerProperty('water', 'visibility', 'none'),
      'the set',
    );
    if (kIsWeb) {
      await _untilDrawn(
        tester,
        map,
        waterPoint,
        'water',
        'the hidden water',
        drawn: false,
      );
    } else {
      await _untilColor(
        tester,
        map,
        waterPoint,
        backgroundColor,
        'the hidden water',
      );
    }
    expect(
      await _await(
        tester,
        map.style.layerProperty('water', 'visibility'),
        'the read',
      ),
      'none',
    );
    expect(map.errors, isEmpty);
  });

  testWidgets('change a paint property and reset it', (tester) async {
    if (skipOnWeb(mapPixels)) return;
    final map = await _show(tester);
    await _await(
      tester,
      map.style.setLayerProperty('water', 'fill-color', '#00ff00'),
      'the set',
    );
    await _untilColor(tester, map, waterPoint, [0, 255, 0], 'green water');
    await _await(
      tester,
      map.style.setLayerProperty('water', 'fill-color', null),
      'the reset',
    );
    // A null value resets the property to the style specification's
    // default, black, not to the color that the style sets.
    await _untilColor(tester, map, waterPoint, [0, 0, 0], 'the default color');
    expect(map.errors, isEmpty);
  });

  testWidgets('set a filter', (tester) async {
    final map = await _show(tester);
    if (kIsWeb) {
      await _untilDrawn(tester, map, minorRoadPoint, 'roads', 'the minor road');
      await _await(
        tester,
        map.style.setLayerProperty('roads', 'filter', [
          '==',
          ['get', 'class'],
          'primary',
        ]),
        'the set',
      );
      await _untilDrawn(
        tester,
        map,
        minorRoadPoint,
        'roads',
        'no minor road',
        drawn: false,
      );
      await _untilDrawn(tester, map, primaryRoadPoint, 'roads', 'the road');
      expect(map.errors, isEmpty);
      return;
    }
    await _untilColor(tester, map, minorRoadPoint, roadColor, 'the minor road');
    await _await(
      tester,
      map.style.setLayerProperty('roads', 'filter', [
        '==',
        ['get', 'class'],
        'primary',
      ]),
      'the set',
    );
    await _untilColor(
      tester,
      map,
      minorRoadPoint,
      backgroundColor,
      'no minor road',
    );
    expect(_near(await map.pixelAt(_at(primaryRoadPoint)), roadColor), isTrue);
    expect(map.errors, isEmpty);
  });

  testWidgets('switch a theme', (tester) async {
    if (skipOnWeb(mapPixels)) return;
    final map = await _show(tester);
    await _untilColor(
      tester,
      map,
      themedPoint,
      lightThemeColor,
      'the light theme',
    );
    expect(
      (await _await(tester, map.style.globalState(), 'the state'))['theme'],
      'light',
    );
    await _await(
      tester,
      map.style.setGlobalStateProperty('theme', 'dark'),
      'the set',
    );
    await _untilColor(
      tester,
      map,
      themedPoint,
      darkThemeColor,
      'the dark theme',
    );
    expect(
      (await _await(tester, map.style.globalState(), 'the state'))['theme'],
      'dark',
    );
    expect(map.errors, isEmpty);
  });

  testWidgets('change and remove terrain', (tester) async {
    final map = await _show(tester);
    final loads = map.stylesLoaded;
    // Not awaited one by one: calls take effect in order.
    final first = map.style.setRootProperty('terrain', {
      'source': 'dem',
      'exaggeration': 2,
    });
    final second = map.style.setRootProperty('terrain', {
      'source': 'dem',
      'exaggeration': 3,
    });
    await _await(tester, Future.wait([first, second]), 'the sets');
    final terrain = await _await(
      tester,
      map.style.rootProperty('terrain'),
      'the read',
    );
    expect((terrain! as Map)['exaggeration'], 3);

    await _await(
      tester,
      map.style.setRootProperty('terrain', null),
      'the removal',
    );
    expect(
      await _await(tester, map.style.rootProperty('terrain'), 'the read'),
      isNull,
    );
    expect(map.stylesLoaded, loads);
    expect(map.errors, isEmpty);
  });

  testWidgets('a value reads back in the form MapLibre encodes', (
    tester,
  ) async {
    final map = await _show(tester);
    await _await(
      tester,
      map.style.setRootProperty('sky', {'sky-color': '#ff0000'}),
      'the set',
    );
    final sky = await _await(tester, map.style.rootProperty('sky'), 'the read');
    expect((sky! as Map)['sky-color'], 'rgba(255,0,0,1)');
  });

  testWidgets('each failure kind', (tester) async {
    final map = await _show(tester);
    final notFound = await _failure(
      tester,
      map.style.setLayerProperty('missing', 'visibility', 'none'),
      'the unknown layer',
    );
    expect(notFound.failure, MapigradeStyleFailure.notFound);
    expect(notFound.message, contains('missing'));

    final unsupported = await _failure(
      tester,
      map.style.setRootProperty('sprite', 'https://example.com/sprite'),
      'the sprite',
    );
    expect(unsupported.failure, MapigradeStyleFailure.unsupported);

    final invalid = await _failure(
      tester,
      map.style.setRootProperty('terrain', 'dem'),
      'the invalid terrain',
    );
    expect(invalid.failure, MapigradeStyleFailure.invalidValue);

    await expectLater(
      map.style.setLayerProperty('mapigrade-polyline-1-0', 'visibility', 'none'),
      throwsArgumentError,
    );
    await expectLater(
      map.style.setRootProperty('terrain', DateTime(2026)),
      throwsArgumentError,
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(map.errors, isEmpty);
  });

  testWidgets('properties are discarded by a style change', (tester) async {
    if (skipOnWeb(mapPixels)) return;
    final map = await _show(tester);
    await _await(
      tester,
      map.style.setLayerProperty('water', 'fill-color', '#00ff00'),
      'the set',
    );
    await _untilColor(tester, map, waterPoint, [0, 255, 0], 'green water');

    const otherBackground = [64, 64, 64];
    await tester.pumpWidget(
      _mapApp(
        map,
        style: StyleSource.json(_style(background: otherBackground)),
      ),
    );
    await _until(tester, () => map.stylesLoaded == 2, 'the new style');
    await _untilColor(
      tester,
      map,
      backgroundPoint,
      otherBackground,
      'the new style',
    );
    await _untilColor(tester, map, waterPoint, waterColor, 'blue water');
    expect(
      await _await(
        tester,
        map.style.layerProperty('water', 'fill-color'),
        'the read',
      ),
      isNot('rgba(0,255,0,1)'),
    );
    expect(map.errors, isEmpty);
  });

  testWidgets('properties set again from onStyleLoaded', (tester) async {
    if (skipOnWeb(mapPixels)) return;
    final map = _Map();
    map.onStyleLoaded = () =>
        unawaited(map.style.setLayerProperty('water', 'fill-color', '#00ff00'));
    await tester.pumpWidget(_mapApp(map, style: StyleSource.json(_style())));
    await _until(tester, () => map.stylesLoaded == 1, 'the style');
    await _untilColor(tester, map, waterPoint, [0, 255, 0], 'green water');

    const otherBackground = [64, 64, 64];
    await tester.pumpWidget(
      _mapApp(
        map,
        style: StyleSource.json(_style(background: otherBackground)),
      ),
    );
    await _until(tester, () => map.stylesLoaded == 2, 'the new style');
    await _untilColor(
      tester,
      map,
      backgroundPoint,
      otherBackground,
      'the new style',
    );
    await _untilColor(tester, map, waterPoint, [0, 255, 0], 'green water');
    expect(map.errors, isEmpty);
  });

  testWidgets('a call before the first onStyleLoaded', (tester) async {
    if (skipOnWeb(appServer)) return;
    // A server that holds the style back, so that the map exists without a
    // loaded style.
    final release = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final style = _style();
    server.listen((request) async {
      await release.future;
      request.response
        ..headers.contentType = ContentType.json
        ..write(style);
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));
    addTearDown(() {
      if (!release.isCompleted) release.complete();
    });

    final map = _Map();
    await tester.pumpWidget(
      _mapApp(
        map,
        style: StyleSource.url('http://127.0.0.1:${server.port}/style.json'),
      ),
    );
    // Until the widget has a map, calls fail with a StateError.
    MapigradeStyleException? failure;
    await _until(tester, () async {
      try {
        await _await(
          tester,
          map.style.setRootProperty('terrain', null),
          'the set',
        );
        fail('the set succeeded without a loaded style');
      } on StateError {
        return false;
      } on MapigradeStyleException catch (e) {
        failure = e;
        return true;
      }
    }, 'the map');
    expect(map.stylesLoaded, 0);
    expect(failure!.failure, MapigradeStyleFailure.styleNotLoaded);

    release.complete();
    await _until(tester, () => map.stylesLoaded == 1, 'the style');
    await _await(
      tester,
      map.style.setRootProperty('terrain', null),
      'the set after the load',
    );
    expect(map.errors, isEmpty);
  });

  testWidgets('the controller given to a MapigradeLayer', (tester) async {
    if (skipOnWeb(mapPixels)) return;
    final map = _Map();
    await tester.pumpWidget(_layerApp(map, _style()));
    await _until(tester, () => map.stylesLoaded > 0, 'the style');
    await _untilColor(tester, map, waterPoint, waterColor, 'the water');
    await _await(
      tester,
      map.style.setLayerProperty('water', 'fill-color', '#00ff00'),
      'the set',
    );
    await _untilColor(tester, map, waterPoint, [0, 255, 0], 'green water');
    expect(map.errors, isEmpty);
  });
}
