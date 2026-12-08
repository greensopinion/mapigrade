import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mapigrade/mapigrade.dart';

const red = Color(0xFFFF0000);
const green = Color(0xFF00FF00);
const blue = Color(0xFF0000FF);
const white = Color(0xFFFFFFFF);

const _zoom = 4.0;
const camera = MapigradeCamera(center: LatLng(0, 0), zoom: _zoom);

/// The GeoJSON position that [camera] shows [offset] logical pixels from the
/// center of the map.
List<double> position(Offset offset) {
  final world = 512 * math.pow(2, _zoom);
  final m = -2 * math.pi * offset.dy / world;
  return [
    360 * offset.dx / world,
    180 / math.pi * math.atan((math.exp(m) - math.exp(-m)) / 2),
  ];
}

/// A GeoJSON polygon over [rect], in logical pixels from the center of the map.
Map<String, Object> polygon(Rect rect) => {
  'type': 'Polygon',
  'coordinates': [
    [
      position(rect.topLeft),
      position(rect.bottomLeft),
      position(rect.bottomRight),
      position(rect.topRight),
      position(rect.topLeft),
    ],
  ],
};

String hex(Color c) =>
    '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// A style with a background of [background], and [sources] and [layers] over
/// it.
String style(
  Color background, {
  Map<String, Object> sources = const {},
  List<Map<String, Object>> layers = const [],
  Map<String, Object> properties = const {},
}) => jsonEncode({
  'version': 8,
  'transition': {'duration': 0, 'delay': 0},
  'sources': sources,
  'layers': [
    {
      'id': 'background',
      'type': 'background',
      'paint': {'background-color': hex(background)},
    },
    ...layers,
  ],
  ...properties,
});

/// A PNG of [width] by [height] pixels of [color].
Future<List<int>> png(int width, int height, Color color) async {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawColor(color, BlendMode.src);
  final image = await recorder.endRecording().toImage(width, height);
  return _encode(image);
}

Future<List<int>> _encode(ui.Image image) async {
  final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

/// Writes [png] as the only tile of a tile source, and returns the URL template
/// of the source.
String writeTile(String name, List<int> png) {
  final dir = '${Directory.systemTemp.path}/device-tests/$name';
  File('$dir/0/0/0.png')
    ..createSync(recursive: true)
    ..writeAsBytesSync(png, flush: true);
  return 'file://$dir/{z}/{x}/{y}.png';
}

/// Release builds print an [Offset] as `Instance of 'Offset'`.
String describe(Offset? o) => o == null
    ? 'nowhere'
    : '(${o.dx.toStringAsFixed(1)}, ${o.dy.toStringAsFixed(1)})';

/// The pixels of a map at one time, with one pixel per logical pixel.
class Pixels {
  Pixels(this.width, this.height, this._rgba);

  final int width;
  final int height;
  final ByteData _rgba;

  Size get size => Size(width.toDouble(), height.toDouble());

  /// The color at the column [x] and the row [y].
  List<int> at(int x, int y) => [
    for (var c = 0; c < 3; c++) _rgba.getUint8((y * width + x) * 4 + c),
  ];

  /// Null if the 25 pixels around [center] match [matches], or else the first
  /// one that doesn't.
  List<int>? mismatch(Offset center, bool Function(List<int> rgb) matches) {
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final x = center.dx.floor() + dx;
        final y = center.dy.floor() + dy;
        if (x < 0 || y < 0 || x >= width || y >= height) return const [];
        final rgb = at(x, y);
        if (!matches(rgb)) return rgb;
      }
    }
    return null;
  }

  /// What is wrong with the square around [center], which should have
  /// [color], or null.
  String? problem(String what, Offset center, Color color, {bool hue = false}) {
    final rgb = [
      for (final c in [color.r, color.g, color.b]) (c * 255).round(),
    ];
    final actual = mismatch(center, (actual) {
      for (var c = 0; c < 3; c++) {
        final ok = hue
            ? (rgb[c] > 127 ? actual[c] > 150 : actual[c] < 100)
            : (actual[c] - rgb[c]).abs() <= 8;
        if (!ok) return false;
      }
      return true;
    });
    return actual == null ? null : '$what: expected $rgb, got $actual';
  }
}

/// A map under test.
class DeviceMap {
  DeviceMap(this._tester);

  static const _deadline = Duration(seconds: 20);

  final WidgetTester _tester;
  final boundary = GlobalKey();
  final errors = <MapigradeException>[];
  ui.Image? _last;

  /// [child] with the size [size], in the top left corner of the screen.
  Widget frame(Size size, Widget child) => Align(
    alignment: Alignment.topLeft,
    child: RepaintBoundary(
      key: boundary,
      child: SizedBox.fromSize(size: size, child: child),
    ),
  );

  Future<Pixels?> _read() async {
    final box = boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary) return null;
    final ui.Image image;
    try {
      image = await box.toImage();
    } catch (_) {
      // The boundary isn't painted yet.
      return null;
    }
    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    _last?.dispose();
    _last = image;
    return Pixels(image.width, image.height, rgba);
  }

  /// Reads the map until [problem] returns null, and fails with what it
  /// returned last after 20 seconds, or when the map reports an error.
  Future<void> expectPixels(String? Function(Pixels pixels) problem) =>
      until(() async {
        final pixels = await _read();
        return pixels == null ? 'the map is not painted' : problem(pixels);
      });

  /// Waits as [expectPixels] does, without reading the map.
  Future<void> until(FutureOr<String?> Function() problem) async {
    final watch = Stopwatch()..start();
    while (true) {
      final current = await problem();
      if (errors.isNotEmpty) fail('The map reported $errors');
      if (current == null) return;
      if (watch.elapsed > _deadline) fail(current);
      await _tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> _save(String name) async {
    final image = _last;
    if (image == null) return;
    final bytes = await _encode(image);
    if (Platform.isAndroid) {
      // DeviceTest.java creates the directory.
      try {
        File(
          '/storage/emulated/0/Android/data/'
          'com.greensopinion.mapigrade_device_tests/files/$name.png',
        ).writeAsBytesSync(bytes, flush: true);
      } on FileSystemException catch (e) {
        debugPrint('DEVICE_TEST can not save the image: $e');
      }
    } else {
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      (binding.reportData ??= {})[name] = base64Encode(bytes);
    }
  }
}

/// Defines the test [name]. It saves the last image that the test read.
void deviceTest(
  String name,
  Future<void> Function(WidgetTester tester, DeviceMap map) body,
) {
  testWidgets(name, (tester) async {
    debugPrint('DEVICE_TEST start $name');
    final map = DeviceMap(tester);
    try {
      await body(tester, map);
      debugPrint('DEVICE_TEST passed $name');
    } catch (e) {
      // In a release build the instrumentation's report has no message.
      final message =
          'DEVICE_TEST failed $name: '
          '${e is TestFailure ? e.message : e}';
      debugPrint(message);
      // flutter drive doesn't print the log of a device with iOS 16.
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      ((binding.reportData ??= {})['failures'] ??= <String>[]).add(message);
      rethrow;
    } finally {
      await map._save(name);
    }
  });
}
