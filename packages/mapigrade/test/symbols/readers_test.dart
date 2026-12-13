import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/symbols/archives.dart';
import 'package:mapigrade/src/symbols/eh_frame.dart';
import 'package:mapigrade/src/symbols/elf.dart';
import 'package:mapigrade/src/symbols/function_matching.dart';
import 'package:mapigrade/src/symbols/sha256.dart';

import 'test_files.dart';

Matcher throwsFormatException(Object message) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', message),
);

void main() {
  group('readTar', () {
    final tar = buildTar({
      'package/a': Uint8List.fromList([1, 2, 3]),
      'package/b': Uint8List(600),
    });

    test('returns the regular files', () {
      final files = readTar(tar, 'x.tar');
      expect(files.keys, ['package/a', 'package/b']);
      expect(files['package/a'], [1, 2, 3]);
      expect(files['package/b'], hasLength(600));
    });

    test('names a truncated file', () {
      for (var length = 0; length < tar.length - 512; length += 100) {
        expect(
          () => readTar(Uint8List.sublistView(tar, 0, length), 'x.tar'),
          throwsFormatException(startsWith('x.tar is truncated')),
          reason: 'length $length',
        );
      }
    });
  });

  group('readArObjects', () {
    final object = buildObject([
      function('f', [1]),
    ]);
    final archive = buildAr([object, object]);

    test('returns the ELF members', () {
      expect(readArObjects(archive, 'x.a'), [object, object]);
    });

    test('names a file that is truncated or of another type', () {
      expect(
        () => readArObjects(
          Uint8List.sublistView(archive, 0, archive.length - 10),
          'x.a',
        ),
        throwsFormatException(startsWith('x.a is truncated')),
      );
      expect(
        () => readArObjects(object, 'x.a'),
        throwsFormatException('x.a is not a static archive'),
      );
    });
  });

  group('ElfFile', () {
    for (final extendedIndexes in [false, true]) {
      test('reads the functions of an object, '
          'extended section indexes: $extendedIndexes', () {
        final functions = readArchiveFunctions(
          ElfFile(
            buildObject([
              function('first', [1, 2, 3], relocated: {0, 2}),
              function('second', [4]),
            ], extendedIndexes: extendedIndexes),
            'x.o',
          ),
        );
        expect(functions.map((f) => f.name), ['first', 'second']);
        expect(functions[0].code, [1, 2, 3]);
        expect(functions[0].relocated, {0, 2});
        expect(functions[1].code, [4]);
        expect(functions[1].relocated, isEmpty);
      });
    }

    test('reads the functions and the exports of a library', () {
      final library = ElfFile(
        buildLibrary(
          [
            [1, 2],
            [3],
          ],
          exports: {1: 'mln_second'},
        ),
        'x.so',
      );
      final functions = readLibraryFunctions(library);
      expect(functions.map((f) => f.address), [textAddress, textAddress + 8]);
      expect(functions.map((f) => f.code), [
        [1, 2],
        [3],
      ]);
      final export = library
          .definedSymbols(ElfSection.dynamicSymbolTable)
          .single;
      expect(export.name, 'mln_second');
      expect(export.value, textAddress + 8);
    });

    test('names a truncated file', () {
      final files = {
        'x.so': buildLibrary([
          [1, 2],
        ]),
        'x.o': buildObject([
          function('f', [1]),
        ], extendedIndexes: true),
      };
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        for (var length = 0; length < bytes.length; length++) {
          expect(
            () => ElfFile(Uint8List.sublistView(bytes, 0, length), name),
            throwsFormatException(startsWith(name)),
            reason: '$name, length $length',
          );
        }
      }
    });

    test('names a file whose tables point outside it', () {
      final bytes = buildLibrary([
        [1, 2],
      ]);
      final table = ElfFile(bytes, 'x.so').sectionNamed('.eh_frame_hdr');
      ByteData.sublistView(bytes)
          .setUint32(table.offset + 8, 0xffffff, Endian.little);
      expect(
        () => readFunctionRanges(ElfFile(bytes, 'x.so')),
        throwsFormatException(startsWith('x.so is truncated')),
      );
    });

    test('refuses other pointer encodings', () {
      final library = buildLibrary([
        [1],
      ], pointerEncoding: 0);
      expect(
        () => readFunctionRanges(ElfFile(library, 'x.so')),
        throwsFormatException('x.so has an unsupported .eh_frame'),
      );
    });
  });

  test('elfArchitecture names the architecture', () {
    final library = buildLibrary([
      [1],
    ], machine: 62);
    expect(elfArchitecture(library, 'x.so'), 'x86_64');
    expect(
      () => elfArchitecture(Uint8List(100), 'x.so'),
      throwsFormatException('x.so is not an ELF file'),
    );
  });

  test('sha256Hex returns the published values', () {
    String hash(String text) => sha256Hex(utf8.encode(text));
    expect(
      hash(''),
      'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
    );
    expect(
      hash('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );
    expect(
      hash('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq'),
      '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
    );
    expect(
      hash('a' * 1000000),
      'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0',
    );
  });
}
