import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// The value of the environment variable [name] on macOS, otherwise null.
String? macOSEnvironment(String name) =>
    Platform.isMacOS ? Platform.environment[name] : null;

/// Writes [line] to standard output.
void writeOut(String line) => stdout.writeln(line);

/// Writes [line] to standard error.
void writeError(String line) => stderr.writeln(line);

/// Waits until standard output is written.
Future<void> flushOut() => stdout.flush();

/// The lines of standard input.
Stream<String> inputLines() =>
    stdin.transform(utf8.decoder).transform(const LineSplitter());

/// Writes [bytes] to the file [name] in the temporary directory, and
/// returns its path.
Future<String> writeTemporaryFile(String name, Uint8List bytes) async {
  final file = File('${Directory.systemTemp.path}/$name');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// Ends the process with [code].
Never exitProcess(int code) => exit(code);
