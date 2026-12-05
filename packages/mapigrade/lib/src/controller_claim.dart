import 'package:flutter/scheduler.dart';

/// Which widget state has a controller (design D350 of api-conventions).
///
/// The newest claim takes the controller at once, because Flutter can mount
/// a widget that a controller moves to before it deactivates the widget the
/// controller moves from. If the widget that had the controller is still
/// active at the end of the frame, the widget that claimed it second gets a
/// [StateError].
final class ControllerClaim {
  /// A claim whose conflicts have the message [_message].
  ControllerClaim(this._message);

  final String _message;
  Object? _owner;
  bool _active = false;
  Object? _displaced;

  /// The state that has the controller, or null.
  Object? get owner => _owner;

  /// Gives the controller to [state]. Returns the state that had it, which the
  /// controller must detach from, or null. Calls [onConflict] after the frame
  /// if that state is still active then and [state] still has the
  /// controller.
  Object? claim(Object state, void Function(StateError error) onConflict) {
    final previous = _owner;
    if (identical(previous, state)) {
      _active = true;
      return null;
    }
    if (previous != null && _active) {
      _displaced = previous;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!identical(_displaced, previous)) return;
        _displaced = null;
        if (identical(_owner, state)) onConflict(StateError(_message));
      });
    }
    _owner = state;
    _active = true;
    return previous;
  }

  /// Tells that [state] is deactivated: another state may claim the
  /// controller until [state] claims it again.
  void deactivate(Object state) {
    if (identical(_owner, state)) _active = false;
    if (identical(_displaced, state)) _displaced = null;
  }

  /// Takes the controller from [state]. Returns whether [state] had it.
  bool release(Object state) {
    if (identical(_displaced, state)) _displaced = null;
    if (!identical(_owner, state)) return false;
    _owner = null;
    _active = false;
    return true;
  }
}
