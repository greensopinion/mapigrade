import 'dart:typed_data';

String? macOSEnvironment(String name) => null;

void writeOut(String line) {}

void writeError(String line) {}

Future<void> flushOut() async {}

Stream<String> inputLines() => const Stream.empty();

Future<String> writeTemporaryFile(String name, Uint8List bytes) =>
    throw UnsupportedError('no files on web');

Never exitProcess(int code) => throw UnsupportedError('no process on web');
