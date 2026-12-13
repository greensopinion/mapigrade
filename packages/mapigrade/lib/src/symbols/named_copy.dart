import 'dart:convert';
import 'dart:typed_data';

import 'elf.dart';

/// A function's entry in the symbol table of a named copy.
typedef FunctionSymbol = ({
  String name,
  int address,
  int size,
  bool isExported,
});

/// The symbol name of the function at [address] when its name isn't known.
///
/// Symbolizers return the name of a function's neighbor when the function has
/// no symbol.
String unknownFunctionName(int address) =>
    'unknown_0x${address.toRadixString(16)}';

/// A copy of [library] with a symbol table of [functions].
///
/// The tables are after the library's bytes, so no address changes.
Uint8List namedCopy(ElfFile library, List<FunctionSymbol> functions) {
  if (library.sections.any((s) => s.type == ElfSection.symbolTable)) {
    throw FormatException('${library.reader.name} already has a symbol table');
  }
  const symbolSize = 24;
  const alignment = 8;
  const exportedFunction = 0x10 | ElfFile.functionType;

  final symbols = [
    ...functions.where((f) => !f.isExported),
    ...functions.where((f) => f.isExported),
  ];
  final localCount = functions.where((f) => !f.isExported).length;
  final strings = BytesBuilder()..addByte(0);
  final symbolTable = ByteData((symbols.length + 1) * symbolSize);
  for (final (i, symbol) in symbols.indexed) {
    final entry = (i + 1) * symbolSize;
    symbolTable
      ..setUint32(entry, strings.length, Endian.little)
      ..setUint8(
        entry + 4,
        symbol.isExported ? exportedFunction : ElfFile.functionType,
      )
      ..setUint16(
        entry + 6,
        library.sectionIndexAt(symbol.address),
        Endian.little,
      )
      ..setUint64(entry + 8, symbol.address, Endian.little)
      ..setUint64(entry + 16, symbol.size, Endian.little);
    strings
      ..add(latin1.encode(symbol.name))
      ..addByte(0);
  }

  final oldNames = library.section(library.sectionNamesIndex);
  final names = BytesBuilder()
    ..add(library.reader.range(oldNames.offset, oldNames.size));
  int addName(String name) {
    final offset = names.length;
    names
      ..add(latin1.encode(name))
      ..addByte(0);
    return offset;
  }

  final symbolTableName = addName('.symtab');
  final stringTableName = addName('.strtab');

  final output = BytesBuilder()..add(library.reader.bytes);
  int append(Uint8List bytes) {
    output.add(Uint8List(-output.length % alignment));
    final offset = output.length;
    output.add(bytes);
    return offset;
  }

  final symbolTableIndex = library.sections.length;
  final sectionCount = symbolTableIndex + 2;
  final headers = ByteData(sectionCount * ElfSection.headerSize);
  for (final (i, section) in library.sections.indexed) {
    headers.buffer.asUint8List().setAll(
      i * ElfSection.headerSize,
      library.reader.range(section.headerOffset, ElfSection.headerSize),
    );
  }
  void setPlace(int index, int offset, int size) => headers
    ..setUint64(index * ElfSection.headerSize + 24, offset, Endian.little)
    ..setUint64(index * ElfSection.headerSize + 32, size, Endian.little);

  final symbolTableHeader = symbolTableIndex * ElfSection.headerSize;
  headers
    ..setUint32(symbolTableHeader, symbolTableName, Endian.little)
    ..setUint32(symbolTableHeader + 4, ElfSection.symbolTable, Endian.little)
    ..setUint32(symbolTableHeader + 40, symbolTableIndex + 1, Endian.little)
    ..setUint32(symbolTableHeader + 44, localCount + 1, Endian.little)
    ..setUint64(symbolTableHeader + 48, alignment, Endian.little)
    ..setUint64(symbolTableHeader + 56, symbolSize, Endian.little);
  final stringTableHeader = symbolTableHeader + ElfSection.headerSize;
  headers
    ..setUint32(stringTableHeader, stringTableName, Endian.little)
    ..setUint32(stringTableHeader + 4, ElfSection.stringTable, Endian.little)
    ..setUint64(stringTableHeader + 48, 1, Endian.little);

  setPlace(
    symbolTableIndex,
    append(symbolTable.buffer.asUint8List()),
    symbolTable.lengthInBytes,
  );
  setPlace(symbolTableIndex + 1, append(strings.toBytes()), strings.length);
  setPlace(library.sectionNamesIndex, append(names.toBytes()), names.length);
  final headersOffset = append(headers.buffer.asUint8List());

  final copy = output.toBytes();
  ByteData.sublistView(copy)
    ..setUint64(ElfFile.sectionTableOffsetField, headersOffset, Endian.little)
    ..setUint16(ElfFile.sectionCountField, sectionCount, Endian.little);
  return copy;
}
