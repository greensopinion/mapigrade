import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'archives.dart';
import 'elf.dart';
import 'ffi_package.dart';
import 'function_matching.dart';
import 'named_copy.dart';

const _usage = '''
Writes a copy of an application's MapLibre Native FFI library with a symbol
table, which names the library's functions in Android crash reports.

Usage: dart run mapigrade:android_symbols --library <file> --output <file>

--library <file>  The application's libmaplibre-native-c.so for arm64-v8a.
--output <file>   The file to write.
--archive <file>  The maplibre-native-c-android-arm64.tar.gz of the library's
                  FFI build. Without it, the command downloads the package of
                  the build that this version of mapigrade pins.
--help            Print this text.''';

const _supportedArchitecture = 'arm64-v8a';

/// The lowest share of the library's code that the static archive of the same
/// build names. Measured: 98% for the same build, 29% for another.
const _minimumShare = 0.95;

/// Runs the command `android_symbols` and returns its exit status.
///
/// [readLock] returns the contents of `maplibre_ffi.lock`.
Future<int> runAndroidSymbols(
  List<String> arguments, {
  required FutureOr<String> Function() readLock,
  required StringSink output,
  required StringSink errors,
}) async {
  final Map<String, String> options;
  try {
    if (arguments.contains('--help')) {
      output.writeln(_usage);
      return 0;
    }
    options = _parse(arguments);
  } on FormatException catch (error) {
    errors.writeln('${error.message}\n\n$_usage');
    return 64;
  }
  try {
    output.writeln(await _writeNamedCopy(options, readLock));
    return 0;
  } on FormatException catch (error) {
    errors.writeln(error.message);
  } on HttpException catch (error) {
    errors.writeln(error.message);
  } on FileSystemException catch (error) {
    final reason = error.osError?.message;
    errors.writeln(
      '${error.message}: ${error.path}${reason == null ? '' : ' ($reason)'}',
    );
  }
  return 1;
}

Map<String, String> _parse(List<String> arguments) {
  const known = {'--library', '--output', '--archive'};
  final options = <String, String>{};
  for (var i = 0; i < arguments.length; i += 2) {
    final name = arguments[i];
    if (!known.contains(name)) throw FormatException('Unknown argument $name');
    if (i + 1 == arguments.length || arguments[i + 1].startsWith('--')) {
      throw FormatException('$name needs a file');
    }
    options[name] = arguments[i + 1];
  }
  for (final name in const ['--library', '--output']) {
    if (!options.containsKey(name)) {
      throw FormatException('Missing argument $name');
    }
  }
  return options;
}

/// Returns the message for a run that succeeded.
Future<String> _writeNamedCopy(
  Map<String, String> options,
  FutureOr<String> Function() readLock,
) async {
  final libraryPath = options['--library']!;
  final outputPath = options['--output']!;
  final archivePath = options['--archive'];

  final library = File(libraryPath).readAsBytesSync();
  if (File(outputPath).existsSync()) {
    for (final name in const ['--library', '--archive']) {
      final path = options[name];
      if (path != null && FileSystemEntity.identicalSync(path, outputPath)) {
        throw FormatException('--output names the same file as $name');
      }
    }
  }
  final architecture = elfArchitecture(library, libraryPath);
  if (architecture != _supportedArchitecture) {
    throw FormatException(
      '$libraryPath is an $architecture library; '
      'the command supports $_supportedArchitecture only',
    );
  }

  final package = archivePath == null
      ? await PinnedBuild.read(await readLock()).download()
      : FfiPackage.read(File(archivePath).readAsBytesSync(), archivePath);
  final elf = ElfFile(library, libraryPath);
  final packageLibrary = ElfFile(
    package.library,
    'The library of ${package.build}',
  );
  if (!elf.hasLoadedSegmentsOf(packageLibrary)) {
    throw FormatException(
      '$libraryPath is not the library of MapLibre Native FFI build '
      '${package.build}'
      '${archivePath == null ? ', which this version of mapigrade pins' : ''}. '
      'For an application version with another FFI build, pass the '
      'maplibre-native-c-android-arm64.tar.gz of that build with --archive.',
    );
  }

  final functions = _nameFunctions(elf, package.staticArchive, package.build);
  _write(File(outputPath), namedCopy(elf, functions.symbols));
  return 'Named ${functions.namedCount} of ${functions.symbols.length} '
      'functions, ${_percent(functions.share)} of the code, in $outputPath';
}

({List<FunctionSymbol> symbols, int namedCount, double share}) _nameFunctions(
  ElfFile library,
  Uint8List staticArchive,
  String build,
) {
  final exports = {
    for (final symbol in library.definedSymbols(ElfSection.dynamicSymbolTable))
      if (symbol.type == ElfFile.functionType) symbol.value: symbol.name,
  };
  final functions = readLibraryFunctions(library);
  final archiveName = 'The static archive of $build';
  final names = matchFunctions(functions, [
    for (final object in readArObjects(staticArchive, archiveName))
      ...readArchiveFunctions(ElfFile(object, archiveName)),
  ], exports: exports);

  var codeSize = 0;
  var namedSize = 0;
  var namedCount = 0;
  final symbols = <FunctionSymbol>[];
  for (final (i, function) in functions.indexed) {
    final name = names[i];
    codeSize += function.size;
    if (name != null) {
      namedSize += function.size;
      namedCount++;
    }
    symbols.add((
      name: name ?? unknownFunctionName(function.address),
      address: function.address,
      size: function.size,
      isExported: exports.containsKey(function.address),
    ));
  }
  final share = codeSize == 0 ? 0.0 : namedSize / codeSize;
  if (share < _minimumShare) {
    throw FormatException(
      '$archiveName matches ${_percent(share)} of the code of the library, '
      'less than ${_percent(_minimumShare)}',
    );
  }
  return (symbols: symbols, namedCount: namedCount, share: share);
}

void _write(File file, Uint8List bytes) {
  final partial = File('${file.path}.partial');
  try {
    partial
      ..writeAsBytesSync(bytes, flush: true)
      ..renameSync(file.path);
  } on FileSystemException {
    if (partial.existsSync()) partial.deleteSync();
    rethrow;
  }
}

/// Rounds down, so that a share below a limit doesn't read as the limit.
String _percent(double share) =>
    '${((share * 1000).floor() / 10).toStringAsFixed(1)}%';
