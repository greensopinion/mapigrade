import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mapigrade/mapigrade.dart';

import '../common/panel.dart';
import '../common/style_attribution.dart';
import '../common/style_picker.dart';
import '../common/styles.dart';
import '../common/terrain_style.dart';
import 'flyover.dart';
import 'flyover_player.dart';
import 'metrics_panel.dart';
import 'recording.dart';
import 'stage_overlays.dart';
import 'stages.dart';

/// Nice, with the start of stage 9, north up from straight above.
const _initialCamera = MapigradeCamera(
  center: LatLng(43.6975, 7.2700),
  zoom: 11,
  bearing: 0,
  pitch: 0,
);

/// The terrain's exaggeration, at which the map's ground is at the
/// elevations of the stage data (design D386 of flyover-terrain-pitch).
const _exaggeration = 1.0;

/// The flyover showcase: a `MapigradeMap` with Mapterhorn's terrain and a
/// hillshade of it, with the stage overlays, the attribution and the
/// controls above it (design D382 of flyover-terrain-pitch).
class FlyoverScreen extends StatefulWidget {
  const FlyoverScreen({super.key, this.recording});

  /// The recording mode, or null (design D144 of readme-demo-recording).
  final Recording? recording;

  @override
  State<FlyoverScreen> createState() => _FlyoverScreenState();
}

class _FlyoverScreenState extends State<FlyoverScreen>
    with SingleTickerProviderStateMixin {
  final _camera = MapigradeCameraController();
  StreamSubscription<CameraChange>? _changes;

  /// One metrics object for the life of the screen (design D115).
  final _metrics = MapigradeMetrics();
  late final FlyoverPlayer _player;

  /// Updated on every camera change; only the readout listens, so a camera
  /// change doesn't rebuild the panel.
  final _shown = ValueNotifier<MapigradeCamera>(_initialCamera);

  List<Stage>? _stages;
  DemoStyle _style = demoStyles.first;

  /// The JSON of the style that the map shows: [_style] with the terrain,
  /// or the style chosen before it while [_style] is fetched.
  String? _styleJson;
  Object? _styleError;
  Size _mapSize = Size.zero;
  bool _showStages = true;
  bool _warmUp = false;

  late final _recording = widget.recording;
  late bool _settingsOpen = _recording == null;
  bool _styleLoaded = false;
  bool _recordingStarted = false;
  bool _autoStarted = false;
  bool _readyWritten = false;

  @override
  void initState() {
    super.initState();
    _player = FlyoverPlayer(vsync: this, jumpTo: _camera.jumpTo)
      ..addListener(_onPlayerChanged);
    _changes = _camera.cameraChanges.listen(_onCameraChange);
    _fetchStyle(_style);
    loadStages(rootBundle).then((stages) {
      if (!mounted) return;
      setState(() => _stages = stages);
      _start();
    });
  }

  /// Fetches [style] with the terrain and shows it, unless another style was
  /// chosen meanwhile. The map keeps the style it shows until then.
  Future<void> _fetchStyle(DemoStyle style) async {
    try {
      final json = await fetchTerrainStyle(style, exaggeration: _exaggeration);
      if (!mounted || style != _style) return;
      setState(() {
        _styleJson = json;
        _styleError = null;
      });
    } on Exception catch (error) {
      final message = 'The style ${style.name} failed to load: $error';
      if (_recording != null) Recording.fail(message);
      if (!mounted || style != _style) return;
      setState(() => _styleError = message);
      _showMessage(message);
    }
  }

  void _onPlayerChanged() {
    setState(() {});
    final recording = _recording;
    if (recording != null &&
        _player.phase == FlyoverPhase.waiting &&
        !_readyWritten) {
      _readyWritten = true;
      recording.ready(_metrics).then((_) {
        if (mounted) _player.start();
      });
    }
  }

  void _onStyleLoaded() {
    _styleLoaded = true;
    _start();
  }

  /// Starts the flyover once, when the style and the stages have loaded.
  void _start() {
    if (_recording != null) {
      _startRecording();
    } else if (!_autoStarted && _styleLoaded && _stages != null) {
      _autoStarted = true;
      _playOrStop();
    }
  }

  /// In the recording mode, plays the warm-up pass and waits at the start
  /// once the style and the stages have loaded (design D145).
  void _startRecording() {
    final recording = _recording;
    final stages = _stages;
    if (recording == null || _recordingStarted) return;
    if (!_styleLoaded || stages == null) return;
    _recordingStarted = true;
    recording.log(
      'warm-up ${recording.warmUp.inSeconds} s, viewport '
      '${_mapSize.width.round()} x ${_mapSize.height.round()}',
    );
    _player.play(
      Flyover.build(stages, viewport: _mapSize),
      warmUp: recording.warmUp,
      waitAfterWarmUp: true,
    );
  }

  @override
  void dispose() {
    _changes?.cancel();
    _player.dispose();
    _shown.dispose();
    super.dispose();
  }

  /// A touch, click or scroll on the map stops the flyover (design D119),
  /// also one that doesn't move the camera.
  void _onPointer(PointerEvent event) => _player.stop();

  /// Called for every displayed frame with another camera. A gesture's
  /// change stops the flyover; the flyover's own changes are commands
  /// (design D388 of flyover-terrain-pitch).
  void _onCameraChange(CameraChange change) {
    _shown.value = change.camera;
    if (change.source == CameraChangeSource.gesture) _player.stop();
  }

  /// Shows a failure of the map.
  void _showError(MapigradeException exception) {
    if (_recording != null) Recording.fail(exception.message);
    _showMessage(exception.message);
  }

  /// Shows [message] after the frame, because the map can report a failure
  /// while it builds.
  void _showMessage(String message) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    });
  }

  void _playOrStop() {
    final stages = _stages;
    if (_player.isActive || stages == null || _mapSize.isEmpty) {
      _player.stop();
    } else {
      final flyover = Flyover.build(stages, viewport: _mapSize);
      _player.play(flyover, warmUp: _warmUp ? flyover.duration : null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final stages = _stages;
    final style = _styleJson;
    return Scaffold(
      body: Stack(
        children: [
          if (style == null)
            Center(
              child: _styleError == null
                  ? const CircularProgressIndicator()
                  : Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text('$_styleError', textAlign: TextAlign.center),
                    ),
            )
          else
            LayoutBuilder(
              builder: (context, constraints) {
                // The flyover is built for the map's size when it starts.
                _mapSize = constraints.biggest;
                return Listener(
                  onPointerDown: _onPointer,
                  onPointerSignal: _onPointer,
                  child: MapigradeMap(
                    style: StyleSource.json(style),
                    initialCamera: _initialCamera,
                    cameraController: _camera,
                    metrics: _metrics,
                    onStyleLoaded: _onStyleLoaded,
                    onError: _showError,
                    // The route, the pins and the rider are the map's
                    // children, so that they stay on the map while the
                    // camera moves.
                    children: [
                      if (_showStages && stages != null) ...[
                        stageRoutes(stages),
                        stagePins(stages),
                      ],
                      RiderMarker(_player.rider),
                    ],
                  ),
                );
              },
            ),
          Positioned(
            left: 4,
            right: 4,
            bottom: 4,
            child: SafeArea(
              child: Align(
                alignment: Alignment.bottomRight,
                child: StyleAttribution(_style, terrain: true),
              ),
            ),
          ),
          _panel(context),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final theme = Theme.of(context);
    final player = _player;
    return DemoPanel(
      title: 'Mapigrade demo',
      actions: [
        IconButton(
          tooltip: player.isActive ? 'Stop flyover' : 'Play flyover',
          icon: Icon(player.isActive ? Icons.stop : Icons.play_arrow),
          onPressed: _stages == null ? null : _playOrStop,
        ),
        IconButton(
          tooltip: _settingsOpen ? 'Hide settings' : 'Show settings',
          icon: Icon(_settingsOpen ? Icons.expand_less : Icons.tune),
          onPressed: () => setState(() => _settingsOpen = !_settingsOpen),
        ),
      ],
      children: [
        if (player.isActive)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              switch (player.phase) {
                FlyoverPhase.warmingUp =>
                  'Warming up: loading tiles'
                      '${player.stage == null ? '' : ' (stage ${player.stage})'}',
                FlyoverPhase.waiting => 'Waiting to start',
                _ => 'Flyover: stage ${player.stage ?? ''}',
              },
              style: theme.textTheme.bodySmall!.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        _CameraReadout(_shown),
        const SizedBox(height: 4),
        MetricsPanel(metrics: _metrics),
        if (_showStages)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Tour de France Femmes 2026 routes are approximate.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        if (_settingsOpen) ..._settings(theme),
      ],
    );
  }

  List<Widget> _settings(ThemeData theme) => [
    const Divider(),
    StylePicker(
      value: _style,
      onChanged: (style) {
        setState(() => _style = style);
        _fetchStyle(style);
      },
    ),
    SwitchListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: const Text('Stage overlays'),
      value: _showStages,
      onChanged: (value) => setState(() => _showStages = value),
    ),
    CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      title: const Text('Warm-up pass before the flyover'),
      value: _warmUp,
      onChanged: _player.isActive
          ? null
          : (value) => setState(() => _warmUp = value!),
    ),
  ];
}

/// The map's center, in degrees to 5 decimals (about 1 m), its zoom of
/// 512-pixel tiles, and its bearing and pitch.
class _CameraReadout extends StatelessWidget {
  const _CameraReadout(this.camera);

  final ValueListenable<MapigradeCamera> camera;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!
        .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return ValueListenableBuilder(
      valueListenable: camera,
      builder: (context, c, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Center: ${c.center!.latitude.toStringAsFixed(5)}, '
            '${c.center!.longitude.toStringAsFixed(5)}',
            style: style,
          ),
          Text(
            'Zoom: ${c.zoom!.toStringAsFixed(2)}  '
            'Bearing: ${c.bearing!.toStringAsFixed(1)}°  '
            'Pitch: ${c.pitch!.toStringAsFixed(1)}°',
            style: style,
          ),
        ],
      ),
    );
  }
}
