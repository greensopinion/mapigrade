import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/symbols/android_symbols_command.dart';
import 'package:mapigrade/src/symbols/elf.dart';
import 'package:mapigrade/src/symbols/ffi_package.dart';
import 'package:mapigrade/src/symbols/sha256.dart';

import 'test_files.dart';

const packageName = 'maplibre-native-c-android-arm64.tar.gz';

final library = buildLibrary(
  [
    [1, 2, 3],
    [4, 5, 6],
    for (var i = 0; i < 20; i++) [100 + i, 200 + i],
    [7],
  ],
  exports: {0: 'mln_first'},
);

final staticArchive = buildAr([
  buildObject([
    function('mln_first', [1, 2, 3]),
    function('second', [4, 0, 6], relocated: {1}),
    for (var i = 0; i < 20; i++) function('f$i', [100 + i, 200 + i]),
    function('x', [7]),
    function('y', [7]),
  ]),
]);

String lock({required String url, String? checksum, bool hosted = true}) =>
    '''
MAPLIBRE_FFI_PIN=${hosted ? 'hosted' : 'release'}
MAPLIBRE_FFI_VERSION=${hosted ? '' : '0.1.2'}
MAPLIBRE_FFI_HOSTED_TAG=${hosted ? 'hosted-build' : ''}
MAPLIBRE_FFI_ASSETS_URL=$url
MAPLIBRE_FFI_ANDROID_CHECKSUMS="${hosted ? 'android-arm:00 android-arm64:$checksum' : ''}"
''';

void main() {
  late Directory directory;
  late String libraryPath;
  late String outputPath;
  late String archivePath;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('android_symbols');
    addTearDown(() => directory.deleteSync(recursive: true));
    libraryPath = '${directory.path}/lib.so';
    outputPath = '${directory.path}/named.so';
    archivePath = '${directory.path}/$packageName';
    File(libraryPath).writeAsBytesSync(library);
    File(archivePath).writeAsBytesSync(buildPackage(library, staticArchive));
  });

  Future<({int status, String output, String errors})> run(
    List<String> arguments, {
    String? lock,
  }) async {
    final output = StringBuffer();
    final errors = StringBuffer();
    final status = await runAndroidSymbols(
      arguments,
      readLock: () => lock ?? fail('read the lock'),
      output: output,
      errors: errors,
    );
    return (status: status, output: '$output', errors: '$errors');
  }

  Future<void> expectFailure(
    List<String> arguments,
    Object message, {
    String? lock,
    int status = 1,
  }) async {
    final before = directory.listSync().map((e) => e.path).toSet();
    final result = await run(arguments, lock: lock);
    expect(result.errors, message);
    expect(result.status, status);
    expect(result.output, isEmpty);
    expect(directory.listSync().map((e) => e.path).toSet(), before);
  }

  List<String> files({String? library, String? output, String? archive}) => [
    ...['--library', library ?? libraryPath],
    ...['--output', output ?? outputPath],
    if (archive != null) ...['--archive', archive],
  ];

  test('prints the usage', () async {
    final result = await run(['--help']);
    expect(result.status, 0);
    for (final option in ['--library', '--output', '--archive', '--help']) {
      expect(result.output, contains(option));
    }
  });

  test('writes a named copy with the names of the given package', () async {
    final result = await run(files(archive: archivePath));
    expect(result.errors, isEmpty);
    expect(result.status, 0);
    // 46 of the 47 instructions.
    expect(result.output, contains('Named 22 of 23 functions, 97.8%'));
    final symbols = ElfFile(
      File(outputPath).readAsBytesSync(),
      outputPath,
    ).definedSymbols(ElfSection.symbolTable);
    expect(
      symbols.map((s) => s.name),
      unorderedEquals([
        'mln_first',
        'second',
        for (var i = 0; i < 20; i++) 'f$i',
        'unknown_0x${(textAddress + 46 * 4).toRadixString(16)}',
      ]),
    );
    expect(File(libraryPath).readAsBytesSync(), library);
  });

  test('accepts a library that the application build stripped again', () async {
    final stripped = withMovedSectionTable(library);
    expect(stripped, isNot(library));
    File(libraryPath).writeAsBytesSync(stripped);
    final result = await run(files(archive: archivePath));
    expect(result.errors, isEmpty);
    expect(result.status, 0);
    expect(result.output, contains('Named 22 of 23 functions'));
  });

  group('fails for', () {
    test('a missing argument', () async {
      await expectFailure(
        ['--output', outputPath],
        contains('Missing argument --library'),
        status: 64,
      );
      await expectFailure(
        ['--library', libraryPath],
        contains('Missing argument --output'),
        status: 64,
      );
      await expectFailure(
        ['--output', outputPath, '--library'],
        contains('--library needs a file'),
        status: 64,
      );
    });

    test('an unknown argument', () async {
      await expectFailure(
        [...files(), '--abi', 'x86_64'],
        contains('Unknown argument --abi'),
        status: 64,
      );
    });

    test('a file that it cannot read', () async {
      await expectFailure(
        files(library: '${directory.path}/none.so'),
        contains('${directory.path}/none.so'),
      );
      await expectFailure(
        files(archive: '${directory.path}/none.tar.gz'),
        contains('${directory.path}/none.tar.gz'),
      );
    });

    test('a file that it cannot write', () async {
      await expectFailure(
        files(output: '${directory.path}/none/named.so', archive: archivePath),
        contains('${directory.path}/none/named.so'),
      );
    });

    test('an output that is one of the inputs', () async {
      await expectFailure(
        files(output: libraryPath, archive: archivePath),
        contains('--output names the same file as --library'),
      );
      await expectFailure(
        files(output: archivePath, archive: archivePath),
        contains('--output names the same file as --archive'),
      );
      expect(File(libraryPath).readAsBytesSync(), library);
    });

    test('a library of another architecture', () async {
      File(libraryPath).writeAsBytesSync(
        buildLibrary([
          [1],
        ], machine: 62),
      );
      await expectFailure(
        files(archive: archivePath),
        allOf(contains('x86_64'), contains('supports arm64-v8a only')),
      );
    });

    test('a file that is not a library', () async {
      File(libraryPath).writeAsStringSync('text');
      await expectFailure(
        files(archive: archivePath),
        contains('$libraryPath is not an ELF file'),
      );
    });

    test('a library that is not the one in the given package', () async {
      File(libraryPath).writeAsBytesSync(
        buildLibrary([
          [1],
        ]),
      );
      await expectFailure(
        files(archive: archivePath),
        allOf(contains('commit abc123'), contains('--archive')),
      );
    });

    test('a package that is not a gzip file', () async {
      File(archivePath).writeAsStringSync('text');
      await expectFailure(
        files(archive: archivePath),
        contains('$archivePath is not a gzip file'),
      );
    });

    test('a truncated package', () async {
      final package = File(archivePath).readAsBytesSync();
      File(archivePath)
          .writeAsBytesSync(package.sublist(0, package.length ~/ 2));
      await expectFailure(files(archive: archivePath), contains(archivePath));
    });

    test('a package without a static archive', () async {
      File(archivePath).writeAsBytesSync(buildPackage(library, null));
      await expectFailure(
        files(archive: archivePath),
        contains('has no static archive'),
      );
    });

    test('a static archive that matches less than 95% of the code', () async {
      File(archivePath).writeAsBytesSync(
        buildPackage(
          library,
          buildAr([
            buildObject([
              function('second', [4, 5, 6]),
            ]),
          ]),
        ),
      );
      await expectFailure(
        files(archive: archivePath),
        // The exported function and the matching one: 6 of 47 instructions.
        contains('matches 12.7% of the code'),
      );
    });
  });

  group('gets the package of', () {
    late HttpServer server;
    late String url;
    late Uint8List package;

    setUp(() async {
      package = File(archivePath).readAsBytesSync();
      File(archivePath).deleteSync();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      url = 'http://127.0.0.1:${server.port}';
      server.listen((request) async {
        final response = request.response;
        switch (request.uri.path) {
          case '/release/$packageName':
            response.add(package);
          case '/redirect/$packageName':
            await response.redirect(Uri.parse('$url/release/$packageName'));
            return;
          default:
            response.statusCode = HttpStatus.notFound;
        }
        await response.close();
      });
    });

    test('a hosted pin', () async {
      final result = await run(
        files(),
        lock: lock(url: '$url/release', checksum: sha256Hex(package)),
      );
      expect(result.errors, isEmpty);
      expect(result.status, 0);
      expect(File(outputPath).existsSync(), isTrue);
    });

    test('a release pin, through a redirect', () async {
      final result = await run(
        files(),
        lock: lock(url: '$url/redirect', hosted: false),
      );
      expect(result.errors, isEmpty);
      expect(result.status, 0);
      expect(File(outputPath).existsSync(), isTrue);
    });

    test('a hosted pin, and refuses one with another checksum', () async {
      await expectFailure(
        files(),
        allOf(contains('$url/release/$packageName'), contains('expects 1234')),
        lock: lock(url: '$url/release', checksum: '1234'),
      );
    });

    test('a pin, and names its URL when the file is missing', () async {
      await expectFailure(
        files(),
        allOf(contains('$url/none/$packageName'), contains('404')),
        lock: lock(url: '$url/none', hosted: false),
      );
    });

    test('a pin, and names its URL when the server is not reachable', () async {
      await server.close(force: true);
      await expectFailure(
        files(),
        contains('$url/release/$packageName'),
        lock: lock(url: '$url/release', hosted: false),
      );
    });

    test('a pin, and refuses a library of another build', () async {
      File(libraryPath).writeAsBytesSync(
        buildLibrary([
          [1],
        ]),
      );
      await expectFailure(
        files(),
        allOf(contains('hosted-build'), contains('--archive')),
        lock: lock(url: '$url/release', checksum: sha256Hex(package)),
      );
      await expectFailure(
        files(),
        allOf(contains('v0.1.2'), contains('--archive')),
        lock: lock(url: '$url/release', hosted: false),
      );
    });
  });

  test('reads the pin in the lock of the package', () {
    final build = PinnedBuild.read(
      File('maplibre_ffi.lock').readAsStringSync(),
    );
    expect(build.url.path, endsWith('/${build.name}/$packageName'));
  });
}
