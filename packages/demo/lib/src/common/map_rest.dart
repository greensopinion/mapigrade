import 'package:flutter_mapigrade/flutter_mapigrade.dart';

/// Waits until [metrics] reports no rendered frame for [rest]. Returns false
/// when that hasn't happened within [timeout].
Future<bool> waitForRest(
  MapigradeMetrics metrics, {
  required Duration rest,
  required Duration timeout,
}) async {
  final waited = Stopwatch()..start();
  final atRest = Stopwatch()..start();
  var rendered = metrics.snapshot().renderedFrames;
  while (atRest.elapsed < rest) {
    if (waited.elapsed > timeout) return false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final now = metrics.snapshot().renderedFrames;
    if (now != rendered) {
      rendered = now;
      atRest.reset();
    }
  }
  return true;
}
