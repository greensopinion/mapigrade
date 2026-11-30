import 'dart:async';
import 'dart:convert';

import 'map_texture_controller.dart';

/// The style calls of one map that wait for their results. A result completes
/// its call by request id, in any order.
class PendingStyleCalls {
  int _nextId = 0;
  final _pending = <int, Completer<Object?>>{};

  /// Starts a call and returns its request id and its result.
  (int, Future<Object?>) add() {
    final id = ++_nextId;
    final completer = Completer<Object?>();
    _pending[id] = completer;
    return (id, completer.future);
  }

  /// Completes the call [id]: with a native [status] of 0, with the decoded
  /// JSON [message], or null without one; otherwise with a
  /// [MapTextureStyleException].
  void complete(int id, int status, String? message) {
    final completer = _pending.remove(id);
    if (completer == null) return;
    if (status != 0) {
      completer.completeError(MapTextureStyleException(status, message ?? ''));
      return;
    }
    try {
      completer.complete(message == null ? null : jsonDecode(message));
    } on FormatException catch (e, stack) {
      completer.completeError(e, stack);
    }
  }

  /// Completes the call [id] with [error], for a call that the native side
  /// refused.
  void fail(int id, Object error) => _pending.remove(id)?.completeError(error);

  /// Completes every call that has no result yet with [error].
  void failAll(Object error) {
    final pending = [..._pending.values];
    _pending.clear();
    for (final completer in pending) {
      completer.completeError(error);
    }
  }
}
