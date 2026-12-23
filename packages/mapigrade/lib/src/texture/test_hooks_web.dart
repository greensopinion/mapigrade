// test_hooks_ffi.dart documents each hook.
// ignore_for_file: public_member_api_docs

import 'hide_for_testing.dart';
import 'web/web_runtime.dart';

Never _unsupported() =>
    throw UnsupportedError('the native test hooks are not available on web');

int processThreadCount() => _unsupported();

List<String> processThreadNamesForTesting() => _unsupported();

bool waitForReleasesForTesting({
  Duration timeout = const Duration(seconds: 30),
}) => _unsupported();

void setRenderingPausedForTesting(bool paused) => _unsupported();

void setAsleepForTesting(bool asleep) => _unsupported();

void hideForTesting(HideForTesting how) => _unsupported();

int closedWindowsForTesting() => _unsupported();

void resetClosedWindowsForTesting() => _unsupported();

void setWindowDelayForTesting(Duration delay) => _unsupported();

int openReadersForTesting() => _unsupported();

int openEventPortsForTesting() => _unsupported();

({int installedWindows, int targetReplacements}) windowCountsForTesting() =>
    _unsupported();

void resetWindowCountsForTesting() => _unsupported();

void setTextureReadDelayForTesting(Duration delay) => _unsupported();

int textureRegistrationsForTesting() => _unsupported();

void reduceMemoryUseForTesting() => _unsupported();

String thermalStateForTesting() => _unsupported();

int memoryFootprintForTesting() => _unsupported();

void armBackgroundCensusForTesting(Duration delay) => _unsupported();

String? backgroundCensusBreakdownForTesting() => _unsupported();

({int released, int alive, int aliveBytes}) releasedBuffersForTesting() =>
    _unsupported();

void resetReleasedBuffersForTesting() => _unsupported();

void setRenderAheadForTesting(bool? always) => _unsupported();

void setWakeFullFrameTimeoutForTesting(Duration? timeout) => _unsupported();

void setTraceForTesting(bool enabled) => _unsupported();

void addTraceForTesting(String event) => _unsupported();

String traceForTesting() => _unsupported();

({int shared, int private})? memoryCensusForTesting() => _unsupported();

({int shared, int private})? backgroundCensusForTesting() => _unsupported();

void setBrowserModulesBundledForTesting(bool? bundled) =>
    browserModulesBundledOverride = bundled;

void setWebBackendForTesting(String? backend) => backendOverride =
    backend == null ? null : WebBackend.values.byName(backend);
