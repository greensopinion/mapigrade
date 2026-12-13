// ignore_for_file: public_member_api_docs
import 'dart:typed_data';

import 'archives.dart';
import 'byte_reader.dart';

/// The architecture of the ELF file [bytes], as Android names its ABI.
///
/// Throws a [FormatException] for a file that isn't an ELF file.
String elfArchitecture(Uint8List bytes, String name) {
  if (!isElf(bytes)) throw FormatException('$name is not an ELF file');
  return switch (ByteReader(bytes, name).uint16(18)) {
    3 => 'x86',
    40 => 'armeabi-v7a',
    62 => 'x86_64',
    183 => 'arm64-v8a',
    final machine => 'ELF machine $machine',
  };
}

/// An entry of an ELF file's section header table.
final class ElfSection {
  ElfSection._(ByteReader reader, this.headerOffset)
    : nameOffset = reader.uint32(headerOffset),
      type = reader.uint32(headerOffset + 4),
      flags = reader.uint64(headerOffset + 8),
      address = reader.uint64(headerOffset + 16),
      offset = reader.uint64(headerOffset + 24),
      size = reader.uint64(headerOffset + 32),
      link = reader.uint32(headerOffset + 40),
      info = reader.uint32(headerOffset + 44);

  static const headerSize = 64;

  static const symbolTable = 2;
  static const stringTable = 3;
  static const relocationsWithAddends = 4;
  static const noBits = 8;
  static const dynamicSymbolTable = 11;
  static const extendedSectionIndexes = 18;

  static const _allocated = 2;

  final int headerOffset;
  final int nameOffset;
  final int type;
  final int flags;
  final int address;
  final int offset;
  final int size;
  final int link;
  final int info;

  bool containsAddress(int value) =>
      flags & _allocated != 0 && value >= address && value < address + size;
}

/// An entry of a symbol table.
typedef ElfSymbol = ({String name, int type, int section, int value, int size});

/// A 64-bit little-endian ELF file.
final class ElfFile {
  /// Throws a [FormatException] for a file that isn't a 64-bit little-endian
  /// ELF file.
  ElfFile(Uint8List bytes, String name) : reader = ByteReader(bytes, name) {
    if (!isElf(bytes) || reader.uint8(4) != 2 || reader.uint8(5) != 1) {
      throw FormatException('$name is not a 64-bit little-endian ELF file');
    }
    final table = reader.uint64(sectionTableOffsetField);
    if (table == 0) throw FormatException('$name has no sections');
    final first = ElfSection._(reader, table);
    final count = reader.uint16(sectionCountField);
    final names = reader.uint16(sectionNamesField);
    // A count or an index that doesn't fit its field is in the first section.
    final sectionCount = count == 0 ? first.size : count;
    reader.range(table, sectionCount * ElfSection.headerSize);
    sections = [
      for (var i = 0; i < sectionCount; i++)
        ElfSection._(reader, table + i * ElfSection.headerSize),
    ];
    sectionNamesIndex = names == _extendedIndex ? first.link : names;
  }

  static const sectionTableOffsetField = 0x28;
  static const sectionCountField = 0x3c;
  static const sectionNamesField = 0x3e;

  static const functionType = 2;

  static const _extendedIndex = 0xffff;
  static const _firstReservedIndex = 0xff00;
  static const _symbolSize = 24;
  static const _relocationSize = 24;

  final ByteReader reader;
  late final List<ElfSection> sections;

  /// The index of the section that has the sections' names.
  late final int sectionNamesIndex;

  /// Whether this file and [other] have the same bytes at the same addresses in
  /// memory, apart from the ELF header's reference to the section header table,
  /// which tools such as `strip` change.
  bool hasLoadedSegmentsOf(ElfFile other) {
    final segments = _loadedSegments();
    final otherSegments = other._loadedSegments();
    if (segments.length != otherSegments.length) return false;
    for (final (i, segment) in segments.indexed) {
      final otherSegment = otherSegments[i];
      if (segment.address != otherSegment.address ||
          segment.memorySize != otherSegment.memorySize ||
          segment.bytes.length != otherSegment.bytes.length) {
        return false;
      }
      for (var j = 0; j < segment.bytes.length; j++) {
        if (segment.bytes[j] != otherSegment.bytes[j] &&
            !_refersToSectionTable(segment.offset + j)) {
          return false;
        }
      }
    }
    return true;
  }

  List<({int address, int memorySize, int offset, Uint8List bytes})>
  _loadedSegments() {
    const loaded = 1;
    const headerSize = 56;
    final table = reader.uint64(0x20);
    return [
      for (var i = 0; i < reader.uint16(0x38); i++)
        if (table + i * headerSize case final header
            when reader.uint32(header) == loaded)
          (
            address: reader.uint64(header + 16),
            memorySize: reader.uint64(header + 40),
            offset: reader.uint64(header + 8),
            bytes: reader.range(
              reader.uint64(header + 8),
              reader.uint64(header + 32),
            ),
          ),
    ];
  }

  static bool _refersToSectionTable(int offset) =>
      (offset >= sectionTableOffsetField &&
          offset < sectionTableOffsetField + 8) ||
      (offset >= sectionCountField && offset < sectionNamesField + 2);

  ElfSection section(int index) {
    if (index < 0 || index >= sections.length) {
      throw FormatException('${reader.name} has no section $index');
    }
    return sections[index];
  }

  ElfSection sectionNamed(String name) {
    final names = section(sectionNamesIndex).offset;
    for (final section in sections) {
      if (reader.string(names + section.nameOffset) == name) return section;
    }
    throw FormatException('${reader.name} has no section $name');
  }

  /// The index of the section that contains [address] in memory.
  int sectionIndexAt(int address) {
    final index = sections.indexWhere((s) => s.containsAddress(address));
    if (index < 0) {
      throw FormatException(
        '${reader.name} has no section at 0x${address.toRadixString(16)}',
      );
    }
    return index;
  }

  /// The file offset of the byte at [address] in memory.
  int offsetOf(int address) {
    final section = sections[sectionIndexAt(address)];
    return section.offset + address - section.address;
  }

  /// The symbols of the first symbol table of [tableType], without those that
  /// the file doesn't define.
  List<ElfSymbol> definedSymbols(int tableType) {
    final tableIndex = sections.indexWhere((s) => s.type == tableType);
    if (tableIndex < 0) {
      throw FormatException('${reader.name} has no symbol table');
    }
    final table = sections[tableIndex];
    final strings = section(table.link).offset;
    final extended = sections
        .where(
          (s) =>
              s.type == ElfSection.extendedSectionIndexes &&
              s.link == tableIndex,
        )
        .firstOrNull;
    final symbols = <ElfSymbol>[];
    for (var i = 0; i < table.size ~/ _symbolSize; i++) {
      final entry = table.offset + i * _symbolSize;
      var sectionIndex = reader.uint16(entry + 6);
      if (sectionIndex == _extendedIndex) {
        if (extended == null) throw reader.truncated(entry);
        sectionIndex = reader.uint32(extended.offset + i * 4);
      } else if (sectionIndex >= _firstReservedIndex) {
        continue;
      }
      if (sectionIndex == 0) continue;
      symbols.add((
        name: reader.string(strings + reader.uint32(entry)),
        type: reader.uint8(entry + 4) & 0xf,
        section: sectionIndex,
        value: reader.uint64(entry + 8),
        size: reader.uint64(entry + 16),
      ));
    }
    return symbols;
  }

  /// The offsets in each section that have a relocation, by section index.
  Map<int, Set<int>> relocatedOffsets() {
    final offsets = <int, Set<int>>{};
    for (final table in sections) {
      if (table.type != ElfSection.relocationsWithAddends) continue;
      final target = offsets[table.info] ??= {};
      for (var i = 0; i < table.size ~/ _relocationSize; i++) {
        target.add(reader.uint64(table.offset + i * _relocationSize));
      }
    }
    return offsets;
  }

  /// The [size] bytes at [offset] as 32-bit instructions.
  Uint32List instructions(int offset, int size) {
    reader.range(offset, size);
    final code = Uint32List(size ~/ 4);
    for (var i = 0; i < code.length; i++) {
      code[i] = reader.uint32(offset + i * 4);
    }
    return code;
  }
}
