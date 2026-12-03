// The memory that iOS's freezer counts while the application is in the
// background with one full-screen map (design D295 of the
// sleep-maps-when-hidden change). Not part of the integration test suite; run
// it on its own on an iPhone, and press the Home button or swipe up when the
// log says so:
//
//   flutter drive --profile -d <iPhone id> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/background_memory_measurement.dart
//
// Shows the map full screen with the OpenFreeMap Liberty style over San
// Francisco at zoom 14, waits until it is idle, and arms a census 12 s after
// the application enters the background. After the return to the foreground
// it prints the census and whether it passes the freezer's two checks: dirty
// shared memory under 76 MB, and dirty private memory at least twice the
// shared memory.
//
// Android has no census. There the test waits until the activity stops and
// starts again; scripts/android_background_memory.sh presses the Home button,
// reads `dumpsys meminfo` 12 s later, and opens the app again.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mapigrade/src/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const libertyStyleUrl = 'https://tiles.openfreemap.org/styles/liberty';
const freezeSharedCapBytes = 76 * 1000 * 1000;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('memory census 12 s into the background', (tester) async {
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(MapTextureView(controller: controller));

    final idle = controller.events
        .firstWhere((e) => e is MapIdle)
        .timeout(const Duration(seconds: 30), onTimeout: () => const MapIdle());
    controller.loadStyleUrl(libertyStyleUrl);
    controller.setCamera(
      const MapCamera(latitude: 37.7749, longitude: -122.4194, zoom: 14),
    );
    await idle;
    await Future<void>.delayed(const Duration(seconds: 2));
    final census = memoryCensusForTesting();
    if (census == null) {
      await _waitForStopAndStart(controller);
      return;
    }
    final foreground = census;

    armBackgroundCensusForTesting(const Duration(seconds: 12));
    debugPrint(
      'BACKGROUND_MEASUREMENT: press the Home button or swipe up now, wait '
      '15 s, and open the app again',
    );
    final deadline = DateTime.now().add(const Duration(minutes: 30));
    ({int shared, int private})? background;
    while ((background = backgroundCensusForTesting()) == null) {
      if (DateTime.now().isAfter(deadline)) {
        fail('the application did not go to the background and come back');
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final result = background!;
    debugPrint(
      'BACKGROUND_CENSUS_BY_TAG\n${backgroundCensusBreakdownForTesting()}',
    );

    double mb(int bytes) => bytes / 1e6;
    final ratio = result.private / result.shared;
    debugPrint(
      'BACKGROUND_MEMORY_RESULT ${jsonEncode({'foreground_shared_mb': mb(foreground.shared), 'foreground_private_mb': mb(foreground.private), 'background_shared_mb': mb(result.shared), 'background_private_mb': mb(result.private), 'private_per_shared': ratio, 'shared_under_cap': result.shared < freezeSharedCapBytes, 'private_at_least_twice_shared': ratio >= 2, 'stats': controller.stats().toString()})}',
    );
  });
}

Future<void> _waitForStopAndStart(MapTextureController controller) async {
  var stopped = false;
  final started = Completer<void>();
  final listener = AppLifecycleListener(
    onHide: () => stopped = true,
    onShow: () {
      if (stopped && !started.isCompleted) started.complete();
    },
  );
  debugPrint('BACKGROUND_MEASUREMENT_READY');
  await started.future.timeout(const Duration(minutes: 30));
  listener.dispose();
  await Future<void>.delayed(const Duration(seconds: 2));
  debugPrint('BACKGROUND_MEMORY_RESULT ${controller.stats()}');
}
