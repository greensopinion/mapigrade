import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/symbols/elf.dart';
import 'package:mapigrade/src/symbols/named_copy.dart';

import 'test_files.dart';

void main() {
  final library = buildLibrary([
    [1, 2],
    [3],
    [4, 5, 6],
  ]);
  final copy = namedCopy(ElfFile(library, 'x.so'), [
    (name: 'mln_a', address: textAddress, size: 8, isExported: true),
    (
      name: unknownFunctionName(textAddress + 8),
      address: textAddress + 8,
      size: 4,
      isExported: false,
    ),
    (name: 'c', address: textAddress + 12, size: 12, isExported: false),
  ]);
  final elf = ElfFile(copy, 'copy.so');

  test('has the same loaded segments', () {
    final before = ByteData.sublistView(library);
    final after = ByteData.sublistView(copy);
    const programHeader = 64;
    const programHeaderSize = 56;
    expect(after.getUint64(32, Endian.little), programHeader);
    expect(after.getUint16(56, Endian.little), 1);
    expect(before.getUint32(programHeader, Endian.little), 1);
    final offset = before.getUint64(programHeader + 8, Endian.little);
    final size = before.getUint64(programHeader + 32, Endian.little);
    expect(offset, 0);
    expect(size, greaterThan(textAddress));
    // The segment starts with the ELF header, whose reference to the section
    // header table differs.
    const headerSize = 64;
    expect(copy.sublist(headerSize, size), library.sublist(headerSize, size));
    expect(
      copy.sublist(programHeader, programHeader + programHeaderSize),
      library.sublist(programHeader, programHeader + programHeaderSize),
    );
  });

  test('has the loaded segments of the library only', () {
    final original = ElfFile(library, 'x.so');
    expect(elf.hasLoadedSegmentsOf(original), isTrue);
    for (final offset in [7, textAddress]) {
      final changed = Uint8List.fromList(library);
      changed[offset] ^= 1;
      expect(
        elf.hasLoadedSegmentsOf(ElfFile(changed, 'x.so')),
        isFalse,
        reason: 'offset $offset',
      );
    }
  });

  test('has a symbol with the address and the size of each function', () {
    final text = elf.sections.indexOf(elf.sectionNamed('.text'));
    expect(elf.definedSymbols(ElfSection.symbolTable), [
      (
        name: 'unknown_0x2008',
        type: ElfFile.functionType,
        section: text,
        value: textAddress + 8,
        size: 4,
      ),
      (
        name: 'c',
        type: ElfFile.functionType,
        section: text,
        value: textAddress + 12,
        size: 12,
      ),
      (
        name: 'mln_a',
        type: ElfFile.functionType,
        section: text,
        value: textAddress,
        size: 8,
      ),
    ]);
    expect(elf.sectionNamed('.symtab').info, 3, reason: 'first global symbol');
  });

  test('keeps the sections of the library', () {
    for (final name in ['.dynsym', '.eh_frame', '.text']) {
      final before = ElfFile(library, 'x.so').sectionNamed(name);
      final after = elf.sectionNamed(name);
      expect(after.offset, before.offset);
      expect(after.address, before.address);
      expect(after.size, before.size);
    }
  });

  test('refuses a library with a symbol table', () {
    expect(() => namedCopy(elf, const []), throwsFormatException);
  });
}
