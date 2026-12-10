// Shared setup of the Chrome tests of the web controller. test/web/modules
// links to assets/web/, which scripts/fetch_web_ffi.sh fills, because the
// test server serves only the test directory and the package's lib/.
//
// The browser module works in real time, so the tests run its calls in
// WidgetTester.runAsync and pump Flutter frames between them.
import 'dart:async';
import 'dart:js_interop';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/texture/map_texture_controller.dart';
import 'package:mapigrade/src/texture/web/web_runtime.dart';
import 'package:web/web.dart' as web;

/// A style with only a background layer of [color].
String backgroundStyle([String color = '#2060a0']) =>
    '{"version":8,"sources":{},"layers":[{"id":"background",'
    '"type":"background","paint":{"background-color":"$color"}}]}';

/// Serves the browser modules from test/web/modules.
void setUpWebTests() {
  // The test page's own scripts fill the default buffer of 250 entries.
  web.window.performance
    ..clearResourceTimings()
    ..setResourceTimingBufferSize(100000);
  moduleDirectoryOverride = (backend) =>
      Uri.base.resolve('/web/modules/${backend.name}/').toString();
}

/// Creates a map at [size].
Future<MapTextureController> createMap(
  WidgetTester tester, {
  Size size = const Size(300, 200),
  double pixelRatio = 2,
  NativeCamera? initialCamera,
  NativeLimits? limits,
  List<HeaderRule> httpHeaders = const [],
}) async {
  final map = (await tester.runAsync(
    () => MapTextureController.create(
      pixelRatio: pixelRatio,
      initialCamera: initialCamera,
      limits: limits,
      httpHeaders: httpHeaders,
    ),
  ))!;
  map.resize(size, pixelRatio);
  return map;
}

/// Pumps Flutter frames, with 16 ms of real time before each, until
/// [condition] holds; fails after [timeout].
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 20),
  String reason = 'condition',
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('$reason not met', timeout);
    }
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 16)),
    );
    await tester.pump();
  }
}

/// Pumps frames for [duration] of real time.
Future<void> pumpFor(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  await pumpUntil(tester, () => DateTime.now().isAfter(end));
}

/// Collects the events of [map].
List<MapEvent> recordEvents(MapTextureController map) {
  final events = <MapEvent>[];
  map.events.listen(events.add);
  return events;
}

/// Pumps until [map] has rendered a frame that Dart hasn't chosen, and
/// chooses it, as the view does in a build.
Future<FrameCamera> pumpChosenFrame(
  WidgetTester tester,
  MapTextureController map, {
  bool Function(FrameCamera frame)? where,
}) async {
  FrameCamera? chosen;
  await pumpUntil(tester, () {
    final frame = map.selectNewest();
    if (frame != null && (where == null || where(frame))) chosen = frame;
    return chosen != null;
  }, reason: 'a chosen frame');
  return chosen!;
}

/// The URLs of the resources that the page has loaded.
List<String> loadedResources() => [
  for (final entry
      in web.window.performance.getEntriesByType('resource').toDart)
    entry.name,
];
