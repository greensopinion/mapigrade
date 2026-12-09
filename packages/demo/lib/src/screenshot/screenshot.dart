import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_mapigrade/flutter_mapigrade.dart';

import '../common/map_rest.dart';

/// A scene of the screenshot mode, with the name that selects it.
enum Scene {
  pitchAndMarkers('pitch-and-markers'),
  terrain('terrain'),
  polylines('polylines'),
  flyover('flyover'),
  layerPolylines('layer-polylines'),
  inspect('inspect'),
  globe('globe');

  const Scene(this.name);

  final String name;

  /// The scene called [name], or null.
  static Scene? named(String name) =>
      values.where((scene) => scene.name == name).firstOrNull;
}

/// The logical size at which a scene is laid out and captured.
const sceneSize = Size(390, 844);

/// The pixel ratio of the captured image, and the device pixel ratio that
/// the scene is given, so that the map's texture has the image's resolution
/// on a display of any pixel ratio.
const scenePixelRatio = 2.0;

/// The PNG of what [boundary] paints, at [scenePixelRatio].
Future<Uint8List> pngOf(RenderRepaintBoundary boundary) async {
  final image = await boundary.toImage(pixelRatio: scenePixelRatio);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// The screenshot mode, in which `tool/capture_screenshots.sh` makes the
/// README screenshots (designs D375 to D379 of the readme-screenshots
/// change).
class Screenshot {
  Screenshot._(this.scene);

  /// The screenshot mode when `MAPIGRADE_DEMO_SCREENSHOT` is set on macOS,
  /// otherwise null. Exits for a value that names no scene, and when the
  /// recording mode is selected too.
  static Screenshot? fromEnvironment() {
    if (!Platform.isMacOS) return null;
    final value = Platform.environment[_variable];
    if (value == null) return null;
    final scene = Scene.named(value);
    if (scene == null) {
      fail(
        '$_variable is "$value", which isn\'t a scene; the scenes are '
        '${Scene.values.map((scene) => scene.name).join(', ')}',
      );
    }
    if (Platform.environment.containsKey(_recordingVariable)) {
      fail('$_variable and $_recordingVariable are both set; set one');
    }
    return Screenshot._(scene);
  }

  static const _variable = 'MAPIGRADE_DEMO_SCREENSHOT';
  static const _recordingVariable = 'MAPIGRADE_DEMO_RECORDING_SECONDS';
  static const _rest = Duration(seconds: 1);
  static const _timeout = Duration(seconds: 30);

  final Scene scene;

  /// The key of the `RepaintBoundary` around the scene.
  final boundaryKey = GlobalKey();

  /// The scene gives this to its map, so that the capture can wait for the
  /// map's rest.
  final metrics = MapigradeMetrics();

  bool _started = false;

  /// The scene calls this when its map's style has loaded and the scene has
  /// everything else it shows. The first call waits for the map's rest, runs
  /// [prepare] and waits for the rest again, then captures the scene and
  /// exits. Later calls do nothing, because a style can load twice.
  Future<void> ready({Future<void> Function()? prepare}) async {
    if (_started) return;
    _started = true;
    await _waitForRest();
    if (prepare != null) {
      await prepare();
      await _waitForRest();
    }
    await WidgetsBinding.instance.endOfFrame;
    final boundary =
        boundaryKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
    final file = File('${Directory.systemTemp.path}/${scene.name}.png');
    await file.writeAsBytes(await pngOf(boundary), flush: true);
    stdout.writeln('screenshot ${file.path}');
    await stdout.flush();
    exit(0);
  }

  Future<void> _waitForRest() async {
    if (!await waitForRest(metrics, rest: _rest, timeout: _timeout)) {
      fail('the map wasn\'t at rest within ${_timeout.inSeconds} s');
    }
  }

  /// Writes [reason] to standard error and exits with status 1.
  static Never fail(String reason) {
    stderr.writeln('mapigrade_demo: $reason');
    exit(1);
  }
}
