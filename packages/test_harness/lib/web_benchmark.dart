// The benchmark of MapigradeMap in a browser (D457 of the add-web-map change),
// ported from the web spikes' benchmark. Build and serve:
//
//   flutter build web --release --dart-define=WEB_BENCHMARK=true [--wasm]
//   python3 -I tool/web/serve.py build/web 8080 [--isolated] [--report=<file>]
//
// tool/web/run_chrome.sh, run_safari.sh and run_firefox.sh run the matrix.
// Query parameters:
//
//   backend=webgpu|webgl   the backend; the browser's default without it
//   scenario=pitch0|pitch60|terrain|globe|empty   default pitch0; `empty`
//                          shows no map and measures the display rate
//   seconds=<s>            the length of the warm-up and measured pans
//                          (default 30)
//   markers=<n>            markers that Flutter draws (default 100)
//   hz=<rate>              the display rate, for missed frames
//   align=1                the map draws a magenta dot and Flutter a green
//                          ring at each marker's coordinate, for
//                          tool/web/align.py
//   matrix=<i>             run the i-th backend and scenario, then load the
//                          page for the next one, in the same tab
//
// The camera moves east by 500 logical pixels per second, one jump per Flutter
// frame, once to load the area and once to measure. The page prints each log
// line and a WEB_BENCHMARK_RESULT line, and posts them to /report.
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:http/http.dart' as http;
import 'package:mapigrade/mapigrade.dart';
import 'package:mapigrade/src/testing.dart';

import 'process.dart';

const webBenchmarkEnabled = bool.fromEnvironment('WEB_BENCHMARK');

const _liberty = 'https://tiles.openfreemap.org/styles/liberty';
const _pxPerSecond = 500.0;
const _alignSource = 'web-benchmark-align';

/// The backends and scenarios that `matrix=<i>` runs in turn.
final _matrix = [
  for (final backend in ['webgpu', 'webgl'])
    for (final scenario in ['pitch0', 'pitch60', 'terrain', 'globe'])
      (backend, scenario),
];

class _Scenario {
  const _Scenario(this.camera, {this.terrain = false, this.globe = false});

  final MapigradeCamera camera;
  final bool terrain;
  final bool globe;
}

const _scenarios = {
  'pitch0': _Scenario(
    MapigradeCamera(center: LatLng(51.5115, -0.14), zoom: 14),
  ),
  'pitch60': _Scenario(
    MapigradeCamera(center: LatLng(51.5115, -0.14), zoom: 14, pitch: 60),
  ),
  'terrain': _Scenario(
    MapigradeCamera(center: LatLng(51.5115, -0.14), zoom: 14, pitch: 60),
    terrain: true,
  ),
  'globe': _Scenario(
    MapigradeCamera(center: LatLng(51.5115, -0.14), zoom: 3),
    globe: true,
  ),
};

/// [count] coordinates spread over the area that [scenario]'s pan shows.
List<LatLng> _coordinates(_Scenario scenario, int count) {
  final random = math.Random(1);
  final center = scenario.camera.center!;
  return [
    for (var i = 0; i < count; ++i)
      scenario.globe
          ? LatLng(
              random.nextDouble() * 140 - 70,
              random.nextDouble() * 360 - 180,
            )
          : LatLng(
              center.latitude + (random.nextDouble() - 0.5) * 0.04,
              center.longitude + random.nextDouble() * 0.2 - 0.03,
            ),
  ];
}

/// Liberty, with Mapterhorn's terrain or the globe projection, and with a
/// magenta dot at each of [dots].
Future<String> _style(_Scenario scenario, List<LatLng> dots) async {
  final response = await http.get(Uri.parse(_liberty));
  final style =
      jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  final sources = style['sources'] as Map<String, dynamic>;
  if (scenario.terrain) {
    sources['terrain'] = {
      'type': 'raster-dem',
      'url': 'https://tiles.mapterhorn.com/tilejson.json',
    };
    style['terrain'] = {'source': 'terrain', 'exaggeration': 1.3};
  }
  if (scenario.globe) style['projection'] = {'type': 'globe'};
  if (dots.isNotEmpty) {
    sources[_alignSource] = {
      'type': 'geojson',
      'data': {
        'type': 'FeatureCollection',
        'features': [
          for (final dot in dots)
            {
              'type': 'Feature',
              'properties': <String, Object>{},
              'geometry': {
                'type': 'Point',
                'coordinates': [dot.longitude, dot.latitude],
              },
            },
        ],
      },
    };
    (style['layers'] as List<dynamic>).add({
      'id': _alignSource,
      'type': 'circle',
      'source': _alignSource,
      'paint': {
        'circle-radius': 3,
        'circle-color': '#ff00ff',
        'circle-pitch-alignment': 'viewport',
      },
    });
  }
  return jsonEncode(style);
}

/// The [q] quantile of [values], or null when empty.
double? _quantile(List<double> values, double q) {
  if (values.isEmpty) return null;
  final sorted = [...values]..sort();
  return sorted[((sorted.length - 1) * q).round()];
}

Map<String, Object?> _summary(List<double> values) => {
  'p50': _quantile(values, 0.5),
  'p95': _quantile(values, 0.95),
  'p99': _quantile(values, 0.99),
  'max': values.isEmpty ? null : values.reduce(math.max),
};

List<double> _intervals(List<double> times) => [
  for (var i = 1; i < times.length; ++i) times[i] - times[i - 1],
];

/// Runs [onFrame] in each Flutter frame's begin-frame callback for [seconds],
/// with the time since the first frame, and returns the frames' timestamps in
/// milliseconds and their numbers.
Future<({List<double> times, Set<int> numbers})> _everyFrame(
  double seconds,
  void Function(double t) onFrame,
) {
  final done = Completer<({List<double> times, Set<int> numbers})>();
  final times = <double>[];
  final numbers = <int>{};
  Duration? first;
  void tick(Duration timestamp) {
    first ??= timestamp;
    final t = (timestamp - first!).inMicroseconds / 1e6;
    if (t >= seconds) {
      done.complete((times: times, numbers: numbers));
      return;
    }
    times.add(timestamp.inMicroseconds / 1000);
    numbers.add(PlatformDispatcher.instance.frameData.frameNumber);
    onFrame(t);
    SchedulerBinding.instance.scheduleFrameCallback(tick);
  }

  SchedulerBinding.instance.scheduleFrameCallback(tick);
  return done.future;
}

class WebBenchmarkPage extends StatefulWidget {
  const WebBenchmarkPage({super.key});

  @override
  State<WebBenchmarkPage> createState() => _WebBenchmarkPageState();
}

class _WebBenchmarkPageState extends State<WebBenchmarkPage> {
  final _query = Uri.base.queryParameters;
  late final Map<String, String> _params = _withMatrix(_query);
  late final String? _backend = _params['backend'];
  late final String _scenarioName = _params['scenario'] ?? 'pitch0';
  late final _Scenario? _scenario = _scenarios[_scenarioName];
  late final double _seconds = double.parse(_params['seconds'] ?? '30');
  late final double? _hz = double.tryParse(_params['hz'] ?? '');
  late final bool _align = _params['align'] == '1';
  late final List<LatLng> _markerCoordinates = _scenario == null
      ? const []
      : _coordinates(_scenario, int.parse(_params['markers'] ?? '100'));
  final _mapKey = GlobalKey();
  final _camera = MapigradeCameraController();
  String? _styleJson;
  int _styles = 0;
  String _status = 'loading';

  MapigradeMapState get _state => _mapKey.currentState! as MapigradeMapState;

  static Map<String, String> _withMatrix(Map<String, String> params) {
    final index = int.tryParse(params['matrix'] ?? '');
    if (index == null || index >= _matrix.length) return params;
    final (backend, scenario) = _matrix[index];
    return {...params, 'backend': backend, 'scenario': scenario};
  }

  @override
  void initState() {
    super.initState();
    setWebBackendForTesting(_backend);
    unawaited(_run());
  }

  void _log(String line) {
    writeOut(line);
    unawaited(
      http
          .post(Uri.base.resolve('/report'), body: line)
          .then((_) {}, onError: (Object _) {}),
    );
    if (mounted) setState(() => _status = line);
  }

  Future<void> _until(bool Function() condition) async {
    while (!condition()) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Waits until the map rendered no frame for 1 s, at most [limit].
  Future<void> _rest(Duration limit) async {
    final clock = Stopwatch()..start();
    var last = clock.elapsed;
    final sub = _state.map!.readyFrames.listen((_) => last = clock.elapsed);
    await _until(
      () =>
          clock.elapsed - last > const Duration(seconds: 1) ||
          clock.elapsed > limit,
    );
    await sub.cancel();
  }

  MapigradeCamera _cameraAt(double t) {
    final start = _scenario!.camera;
    final degreesPerSecond =
        _pxPerSecond / (512 * math.pow(2, start.zoom!)) * 360;
    final longitude =
        (start.center!.longitude + degreesPerSecond * t + 180) % 360 - 180;
    return MapigradeCamera(
      center: LatLng(start.center!.latitude, longitude),
      zoom: start.zoom,
      pitch: start.pitch,
    );
  }

  Future<({List<double> times, Set<int> numbers})> _pan() =>
      _everyFrame(_seconds, (t) => unawaited(_camera.jumpTo(_cameraAt(t))));

  Map<String, Object?> _conditions() => {
    ...browserConditions(),
    'renderer': const bool.fromEnvironment('dart.tool.dart2wasm')
        ? 'skwasm'
        : 'canvaskit',
    'backend': _backend ?? 'default',
    'scenario': _scenarioName,
    'pixelRatio': PlatformDispatcher.instance.views.first.devicePixelRatio,
    'viewport': () {
      final size = PlatformDispatcher.instance.views.first.physicalSize;
      final ratio = PlatformDispatcher.instance.views.first.devicePixelRatio;
      return '${(size.width / ratio).round()}x${(size.height / ratio).round()}';
    }(),
    'displayHz': _hz,
    'seconds': _seconds,
  };

  Map<String, Object?> _flutterFrames(List<double> times) {
    final intervals = _intervals(times);
    return {
      'fps': times.length / _seconds,
      'intervalMs': _summary(intervals),
      // An interval longer than 1.5 display intervals missed a refresh.
      if (_hz != null)
        'missed': intervals.where((ms) => ms > 1.5 * 1000 / _hz).length,
    };
  }

  Future<void> _run() async {
    try {
      final scenario = _scenario;
      if (scenario == null) {
        await Future<void>.delayed(const Duration(seconds: 2));
        final frames = await _everyFrame(_seconds, (_) {});
        _log(
          'WEB_BENCHMARK_RESULT ${jsonEncode({..._conditions(), 'flutterFrames': _flutterFrames(frames.times)})}',
        );
      } else {
        final json = await _style(
          scenario,
          _align ? _markerCoordinates : const [],
        );
        if (mounted) setState(() => _styleJson = json);
        _log('web benchmark: waiting for the style');
        await _until(() => _mapKey.currentState != null);
        await _until(() => _state.map != null && _styles > 0);
        await _rest(const Duration(seconds: 10));
        _log('web benchmark: warm-up pan');
        await _pan();
        await _camera.jumpTo(_cameraAt(0));
        await _rest(const Duration(seconds: 10));
        _log('web benchmark: measured pan');
        _log('WEB_BENCHMARK_RESULT ${jsonEncode(await _measure())}');
      }
    } catch (error) {
      _log('web benchmark: failed: $error');
    }
    // Lets the report's request leave before the page unloads.
    await Future<void>.delayed(const Duration(seconds: 1));
    final index = int.tryParse(_query['matrix'] ?? '');
    if (index != null && index + 1 < _matrix.length) {
      loadPage(
        Uri.base
            .replace(queryParameters: {..._query, 'matrix': '${index + 1}'})
            .toString(),
      );
    }
  }

  Future<Map<String, Object?>> _measure() async {
    final map = _state.map!;
    final mapFrameTimes = <double>[];
    final clock = Stopwatch()..start();
    final ready = map.readyFrames.listen(
      (_) => mapFrameTimes.add(clock.elapsedMicroseconds / 1000),
    );
    final timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> t) => timings.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    final before = map.stats();
    final frames = await _pan();
    final after = map.stats();
    await ready.cancel();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    final measured = [
      for (final t in timings)
        if (frames.numbers.contains(t.frameNumber)) t,
    ];
    double ms(Duration d) => d.inMicroseconds / 1000;
    final mapIntervals = _intervals(mapFrameTimes);
    final medianInterval = _quantile(mapIntervals, 0.5);
    final renders = after.renderUpdateCount - before.renderUpdateCount;
    return {
      ..._conditions(),
      'markers': _markerCoordinates.length,
      'flutterFrames': _flutterFrames(frames.times),
      'mapFps': (after.renderedFrames - before.renderedFrames) / _seconds,
      'mapFpsFromMedianInterval': medianInterval == null || medianInterval == 0
          ? null
          : 1000 / medianInterval,
      'mapFrameIntervalMs': _summary(mapIntervals),
      'renderAheadFrames': after.renderAheadFrames - before.renderAheadFrames,
      'renderMs': renders == 0
          ? null
          : ms(after.renderUpdateTotal - before.renderUpdateTotal) / renders,
      'frameTimingMs': {
        'count': measured.length,
        'build': _summary([for (final t in measured) ms(t.buildDuration)]),
        'raster': _summary([for (final t in measured) ms(t.rasterDuration)]),
      },
    };
  }

  Widget _marker() => _align
      ? DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFF00FF00), width: 2),
          ),
          child: const SizedBox(width: 16, height: 16),
        )
      : const DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xFFE53935),
            borderRadius: BorderRadius.all(Radius.circular(6)),
          ),
          child: SizedBox(width: 12, height: 18),
        );

  @override
  Widget build(BuildContext context) {
    final json = _styleJson;
    return Scaffold(
      body: Stack(
        children: [
          if (json != null)
            Positioned.fill(
              child: MapigradeMap(
                key: _mapKey,
                style: StyleSource.json(json),
                initialCamera: _scenario!.camera,
                cameraController: _camera,
                gestures: const MapigradeGestures(glides: false),
                onStyleLoaded: () => _styles++,
                children: [
                  MapigradeMarkers(
                    markers: [
                      for (final coordinate in _markerCoordinates)
                        MapigradeMarker(
                          coordinate: coordinate,
                          alignment: _align
                              ? Alignment.center
                              : Alignment.bottomCenter,
                          child: _marker(),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            child: ColoredBox(
              color: const Color(0xAAFFFFFF),
              child: Text(_status, style: const TextStyle(fontSize: 11)),
            ),
          ),
        ],
      ),
    );
  }
}
