// The memory of an application with one full-screen map, with the map shown
// and while an opaque page covers it (task 2.2 of the light-sleep-when-covered
// change). Not part of the integration test suite; on Android run it through
// scripts/android_covered_memory.sh, which reads `dumpsys meminfo` when the
// log says so. On macOS and iOS the test takes the census itself:
//
//   flutter drive --profile -d <iPhone id> \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/covered_memory_measurement.dart
//
// Shows the map with the OpenFreeMap Liberty style over San Francisco at zoom
// 14, waits until it is idle, prints COVERED_MEASUREMENT_SHOWN and waits 10 s,
// then pushes an opaque page, prints COVERED_MEASUREMENT_COVERED 12 s later
// and waits 10 s, and pops the page.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:mapigrade/src/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const libertyStyleUrl = 'https://tiles.openfreemap.org/styles/liberty';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('memory with the map shown and covered', (tester) async {
    final controller = await MapTextureController.create(
      pixelRatio: tester.view.devicePixelRatio,
    );
    addTearDown(controller.dispose);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: navigator,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => MapTextureView(controller: controller),
          ),
        ),
      ),
    );

    final idle = controller.events
        .firstWhere((e) => e is MapIdle)
        .timeout(const Duration(seconds: 30), onTimeout: () => const MapIdle());
    controller.loadStyleUrl(libertyStyleUrl);
    controller.setCamera(
      const MapCamera(latitude: 37.7749, longitude: -122.4194, zoom: 14),
    );
    await idle;
    await Future<void>.delayed(const Duration(seconds: 2));
    final shown = memoryCensusForTesting();
    debugPrint('COVERED_MEASUREMENT_SHOWN');
    await Future<void>.delayed(const Duration(seconds: 10));

    unawaited(
      navigator.currentState!.push(
        PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => const ColoredBox(color: Color(0xff000000)),
        ),
      ),
    );
    await Future<void>.delayed(const Duration(seconds: 12));
    final covered = memoryCensusForTesting();
    debugPrint('COVERED_MEASUREMENT_COVERED');
    await Future<void>.delayed(const Duration(seconds: 10));
    navigator.currentState!.pop();
    await Future<void>.delayed(const Duration(seconds: 2));

    double mb(int bytes) => bytes / 1e6;
    debugPrint(
      'COVERED_MEMORY_RESULT ${jsonEncode({if (shown != null) 'shown_shared_mb': mb(shown.shared), if (shown != null) 'shown_private_mb': mb(shown.private), if (covered != null) 'covered_shared_mb': mb(covered.shared), if (covered != null) 'covered_private_mb': mb(covered.private), 'stats': controller.stats().toString()})}',
    );
  });
}
