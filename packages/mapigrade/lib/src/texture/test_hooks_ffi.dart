import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'bindings.dart';
import 'hide_for_testing.dart';

export 'map_texture_controller_ffi.dart' show openEventPortsForTesting;

/// The number of threads in this process, for lifecycle tests.
int processThreadCount() => mapTextureProcessThreadCount();

/// The name of each thread of this process, with an empty name for a thread
/// without one, for lifecycle tests on macOS and iOS. A worker thread of Grand
/// Central Dispatch has the name `(dispatch worker)`. Empty on failure.
List<String> processThreadNamesForTesting() {
  final names = mapTextureProcessThreadNamesForTesting();
  if (names == nullptr) return const [];
  try {
    return names.toDartString().split('\n');
  } finally {
    mapTextureStringFree(names);
  }
}

/// Waits until the release of every disposed map has finished, which happens
/// after dispose returns. Returns false if that takes longer than [timeout].
bool waitForReleasesForTesting({
  Duration timeout = const Duration(seconds: 30),
}) => mapTextureWaitForReleasesForTesting(timeout.inMilliseconds) == 1;

/// Pauses or resumes rendering of every map. Unlike a sleep, a pause keeps
/// the render session and the display buffers.
void setRenderingPausedForTesting(bool paused) =>
    mapTextureSetPausedForTesting(paused ? 1 : 0);

/// Puts every map to sleep or wakes it, as the platform does when the
/// application is hidden or shown again.
void setAsleepForTesting(bool asleep) =>
    mapTextureSetAsleepForTesting(asleep ? 1 : 0);

/// On macOS, minimizes the window of every engine that registered the plugin
/// or hides the application, or with [HideForTesting.none] restores the
/// windows and shows the application. Does nothing on iOS and Android.
void hideForTesting(HideForTesting how) => mapTextureHideForTesting(how.index);

/// On Android, the number of times since the last
/// [resetClosedWindowsForTesting] that a map used the window of a closed image
/// reader.
int closedWindowsForTesting() => mapTextureClosedWindowsForTesting(0);

/// Starts a new count for [closedWindowsForTesting].
void resetClosedWindowsForTesting() => mapTextureClosedWindowsForTesting(1);

/// On Android, makes every map wait for [delay] before it renders into a new
/// window.
void setWindowDelayForTesting(Duration delay) =>
    mapTextureSetWindowDelayForTesting(delay.inMilliseconds);

/// On Android, the number of open image readers of all maps.
int openReadersForTesting() => mapTextureOpenReadersForTesting();

/// On Android, the number of windows that maps made their render sessions
/// present through, and the number of times that maps replaced the target of
/// a render session, since the last [resetWindowCountsForTesting]. A new size
/// of a map whose window is unchanged replaces no target.
({int installedWindows, int targetReplacements}) windowCountsForTesting() => (
  installedWindows: mapTextureInstalledWindowsForTesting(0),
  targetReplacements: mapTextureTargetReplacementsForTesting(0),
);

/// Starts new counts for [windowCountsForTesting].
void resetWindowCountsForTesting() {
  mapTextureInstalledWindowsForTesting(1);
  mapTextureTargetReplacementsForTesting(1);
}

/// On macOS and iOS, makes each read of a map's texture by Flutter take at
/// least [delay]. Does nothing on Android.
void setTextureReadDelayForTesting(Duration delay) =>
    mapTextureSetTextureReadDelayForTesting(delay.inMilliseconds);

/// On macOS, the number of texture registrations of all maps that haven't been
/// released. 0 on iOS and Android.
int textureRegistrationsForTesting() =>
    mapTextureTextureRegistrationsForTesting();

/// Asks every map to release cached renderer resources, as the platform does
/// after a memory warning.
void reduceMemoryUseForTesting() => mapTextureReduceMemoryUseForTesting();

/// The device's thermal state, for measurements: `nominal`, `fair`,
/// `serious`, `critical`, or `unknown`.
String thermalStateForTesting() => switch (mapTextureThermalState()) {
  0 => 'nominal',
  1 => 'fair',
  2 => 'serious',
  3 => 'critical',
  _ => 'unknown',
};

/// The process's memory use in bytes, or -1 if unknown: on macOS and iOS the
/// physical memory footprint, the value Xcode's memory gauge shows; on Android
/// the proportional set size (PSS).
int memoryFootprintForTesting() => mapTextureMemoryFootprint();

/// The process's dirty memory in bytes as iOS's freezer counts it, on macOS
/// and iOS, or null on Android.
({int shared, int private})? memoryCensusForTesting() =>
    _census(mapTextureMemoryCensusForTesting);

/// On iOS, arms a census as [memoryCensusForTesting] takes it, [delay] after
/// the application next enters the background. Does nothing elsewhere.
void armBackgroundCensusForTesting(Duration delay) =>
    mapTextureBackgroundCensusForTesting(delay.inMilliseconds);

/// The result of the census that [armBackgroundCensusForTesting] armed, or
/// null before it was taken.
({int shared, int private})? backgroundCensusForTesting() =>
    _census(mapTextureBackgroundCensusResultForTesting);

/// The census that [armBackgroundCensusForTesting] armed, by VM region tag:
/// one line per tag, `tag shared-bytes private-bytes`, by decreasing
/// shared bytes; null before it was taken.
String? backgroundCensusBreakdownForTesting() {
  final lines = mapTextureBackgroundCensusBreakdownForTesting();
  if (lines == nullptr) return null;
  try {
    return lines.toDartString();
  } finally {
    mapTextureStringFree(lines);
  }
}

({int shared, int private})? _census(
  int Function(Pointer<Int64>, Pointer<Int64>) read,
) {
  final shared = calloc<Int64>();
  final private = calloc<Int64>();
  try {
    if (read(shared, private) != 0) return null;
    return (shared: shared.value, private: private.value);
  } finally {
    calloc.free(shared);
    calloc.free(private);
  }
}

/// Display buffers that the plugin released since the last
/// [resetReleasedBuffersForTesting] and that are still alive, because
/// something other than the plugin keeps them alive.
({int released, int alive, int aliveBytes}) releasedBuffersForTesting() {
  final bytes = calloc<Int64>();
  try {
    final alive = mapTextureReleasedBuffersAliveForTesting(bytes);
    return (
      released: mapTextureReleasedBuffersForTesting(0),
      alive: alive,
      aliveBytes: bytes.value,
    );
  } finally {
    calloc.free(bytes);
  }
}

/// Starts a new count for [releasedBuffersForTesting].
void resetReleasedBuffersForTesting() => mapTextureReleasedBuffersForTesting(1);

/// When maps render without waiting until Flutter has taken the latest frame:
/// `null` while a frame takes longer than a display refresh interval (the
/// default), `false` never, `true` always.
void setRenderAheadForTesting(bool? always) =>
    mapTextureSetRenderAheadForTesting(switch (always) {
      null => 0,
      false => -1,
      true => 1,
    });

/// How long after a wake maps keep frames drawn before their sources finished
/// loading from Flutter at most, or `null` for the default of 2 seconds.
void setWakeFullFrameTimeoutForTesting(Duration? timeout) =>
    mapTextureSetWakeFullFrameTimeoutForTesting(
      timeout == null ? -1 : timeout.inMilliseconds,
    );

/// Starts recording the last events of all maps, or stops it.
void setTraceForTesting(bool enabled) =>
    mapTextureSetTraceForTesting(enabled ? 1 : 0);

/// Adds [event] to the recorded events.
void addTraceForTesting(String event) => using(
  (arena) => mapTextureAddTraceForTesting(event.toNativeUtf8(allocator: arena)),
);

/// The recorded events, one per line, each after its time in milliseconds.
String traceForTesting() {
  final trace = mapTextureTraceForTesting();
  try {
    return trace.toDartString();
  } finally {
    mapTextureStringFree(trace);
  }
}

/// On web, whether the package has browser modules, in place of the pin's
/// value, or null for the pin's value. Has no effect on the other platforms.
void setBrowserModulesBundledForTesting(bool? bundled) {}

/// On web, the backend of the maps that the page creates first: `webgpu`,
/// `webgl`, or null for the browser's default. Has no effect on the other
/// platforms.
void setWebBackendForTesting(String? backend) {}
