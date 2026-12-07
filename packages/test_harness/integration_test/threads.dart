import 'dart:io';

import 'package:mapigrade/src/testing.dart';

/// The names of the process's threads, sorted: on Android from
/// /proc/self/task/*/comm, on macOS and iOS from the native census; empty
/// elsewhere.
List<String> threadNames() {
  if (Platform.isMacOS || Platform.isIOS) {
    return [
      for (final name in processThreadNamesForTesting())
        name.isEmpty ? '(unnamed)' : name,
    ]..sort();
  }
  if (!Platform.isAndroid) return const [];
  final names = <String>[];
  for (final task in Directory('/proc/self/task').listSync()) {
    try {
      names.add(File('${task.path}/comm').readAsStringSync().trim());
    } on FileSystemException {
      // The thread exited while the directory was listed.
    }
  }
  return names..sort();
}

/// The elements of [a] that [b] doesn't have, counting repeated names.
List<String> subtractNames(List<String> a, List<String> b) {
  final rest = [...b];
  return [
    for (final name in a)
      if (!rest.remove(name)) name,
  ];
}

/// Whether [name] is a thread of a pool that the Dart VM, Android or Grand
/// Central Dispatch starts and stops on demand, independently of the maps.
bool isPoolThread(String name) =>
    name == 'DartWorker' ||
    name == '(dispatch worker)' ||
    name.startsWith('binder:');

/// The threads of the process at one time, to compare with a later census.
class ThreadCensus {
  ThreadCensus() : names = threadNames(), count = processThreadCount();

  final List<String> names;

  /// The number of threads, which [names] lists on Android, macOS and iOS.
  final int count;

  /// The number of threads that aren't [isPoolThread], or [count] where the
  /// names are unknown.
  int get counted =>
      names.isEmpty ? count : names.where((n) => !isPoolThread(n)).length;

  /// The threads added and removed since [before].
  String changesSince(ThreadCensus before) =>
      'added ${subtractNames(names, before.names)}, '
      'removed ${subtractNames(before.names, names)}';
}
