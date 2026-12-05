import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:mapigrade/mapigrade.dart';

import 'flyover.dart';

/// The state of a [FlyoverPlayer].
enum FlyoverPhase {
  stopped,

  /// The pass that loads the tiles before the run.
  warmingUp,

  /// After the warm-up pass, at the flyover's start until [FlyoverPlayer.start]
  /// (design D145).
  waiting,
  playing,
}

/// Plays a [Flyover] on a map: on each tick it moves the camera to the
/// flyover's camera at the time since the start (design D118). Stop it on any
/// input on the map (design D119); the camera stays where it is.
class FlyoverPlayer extends ChangeNotifier {
  /// [jumpTo] moves the map's camera at once, as
  /// `MapigradeCameraController.jumpTo` does, and completes when the map has
  /// moved it.
  FlyoverPlayer({required TickerProvider vsync, required this.jumpTo}) {
    _ticker = vsync.createTicker(_tick);
  }

  final Future<void> Function(MapigradeCamera camera) jumpTo;
  late final Ticker _ticker;

  /// Whether a [jumpTo] hasn't completed. A tick then sends none, so that
  /// commands don't queue up in the map (design D388 of
  /// flyover-terrain-pitch); the camera at a time doesn't depend on which
  /// ticks sent one.
  bool _inFlight = false;

  /// Increases when the player stops or waits, so that a [jumpTo] sent
  /// before doesn't clear [_inFlight] for one sent after.
  int _generation = 0;
  Flyover? _flyover;
  FlyoverPhase _phase = FlyoverPhase.stopped;

  /// The ticker's elapsed time at the start of the current pass.
  Duration _passStart = Duration.zero;

  /// The length of the warm-up pass.
  Duration _warmUp = Duration.zero;
  bool _waitAfterWarmUp = false;

  /// Where the rider is while the flyover follows a route, otherwise null.
  /// Updated on every tick, separately from the other state, so that only the
  /// rider's marker rebuilds.
  final rider = ValueNotifier<LatLng?>(null);

  FlyoverPhase get phase => _phase;

  bool get isActive => _phase != FlyoverPhase.stopped;

  /// The stage the flyover shows, or null when stopped.
  int? get stage => _stage;
  int? _stage;

  /// Plays [flyover] from the start. With [warmUp], first plays a warm-up
  /// pass from the start to [warmUp], or to the end if that is earlier. With
  /// [waitAfterWarmUp], it then waits at the start until [start] is called.
  void play(Flyover flyover, {Duration? warmUp, bool waitAfterWarmUp = false}) {
    _ticker.stop();
    _flyover = flyover;
    _warmUp = warmUp == null || warmUp > flyover.duration
        ? flyover.duration
        : warmUp;
    _waitAfterWarmUp = waitAfterWarmUp;
    _passStart = Duration.zero;
    _phase = warmUp != null ? FlyoverPhase.warmingUp : FlyoverPhase.playing;
    _stage = null;
    _ticker.start();
    notifyListeners();
  }

  /// Starts the run when the player is [FlyoverPhase.waiting].
  void start() {
    if (_phase != FlyoverPhase.waiting) return;
    _passStart = Duration.zero;
    _phase = FlyoverPhase.playing;
    _ticker.start();
    notifyListeners();
  }

  /// Stops the flyover, and leaves the camera where it is.
  void stop() {
    if (!isActive) return;
    _ticker.stop();
    _generation++;
    _inFlight = false;
    _flyover = null;
    _phase = FlyoverPhase.stopped;
    _stage = null;
    rider.value = null;
    notifyListeners();
  }

  void _tick(Duration elapsed) {
    final flyover = _flyover!;
    var t = elapsed - _passStart;
    if (t >= _warmUp && _phase == FlyoverPhase.warmingUp) {
      if (_waitAfterWarmUp) {
        _wait(flyover);
        return;
      }
      // The run starts again from the start of the first stage.
      _passStart = elapsed;
      _phase = FlyoverPhase.playing;
      t = Duration.zero;
      notifyListeners();
    }
    if (!_inFlight) _send(flyover.cameraAt(t));
    rider.value = flyover.riderAt(t);
    final stage = flyover.segmentAt(t).stage;
    if (stage != _stage) {
      _stage = stage;
      notifyListeners();
    }
    if (t >= flyover.duration) stop();
  }

  /// Holds the camera at the flyover's start, without the rider; [start]
  /// restarts the ticker, so the run's time starts from 0.
  void _wait(Flyover flyover) {
    _ticker.stop();
    _phase = FlyoverPhase.waiting;
    // Sent whether or not a jump is in flight: it is the last camera until
    // [start], and the map applies commands in their order.
    _generation++;
    _send(flyover.cameraAt(Duration.zero));
    rider.value = null;
    _stage = flyover.segmentAt(Duration.zero).stage;
    notifyListeners();
  }

  /// Sends [camera]. A change that it causes has the source
  /// `CameraChangeSource.command`, so it doesn't stop the flyover.
  void _send(MapigradeCamera camera) {
    _inFlight = true;
    final generation = _generation;
    void done() {
      if (generation == _generation) _inFlight = false;
    }

    jumpTo(camera).then((_) => done(), onError: (Object _) => done());
  }

  @override
  void dispose() {
    _ticker.dispose();
    rider.dispose();
    super.dispose();
  }
}
