// ignore_for_file: public_member_api_docs
import 'dart:convert';
import 'dart:typed_data';

import 'byte_reader.dart';

/// The contents of the regular files of the tar archive [bytes], by path.
///
/// Paths longer than 100 bytes can be cut off.
Map<String, Uint8List> readTar(Uint8List bytes, String name) {
  const blockSize = 512;
  final reader = ByteReader(bytes, name);
  final files = <String, Uint8List>{};
  var offset = 0;
  while (true) {
    final header = reader.range(offset, blockSize);
    if (header.every((byte) => byte == 0)) return files;
    final size = _number(reader, offset + 124, 12, radix: 8);
    final contents = reader.range(offset + blockSize, size);
    final type = header[156];
    if (type == 0 || type == 0x30) {
      files[_field(reader, offset, 100)] = contents;
    }
    offset += blockSize + (size + blockSize - 1) ~/ blockSize * blockSize;
  }
}

/// The contents of the members of the `ar` archive [bytes] that are ELF files,
/// in the archive's order.
List<Uint8List> readArObjects(Uint8List bytes, String name) {
  const magic = '!<arch>\n';
  const headerSize = 60;
  final reader = ByteReader(bytes, name);
  if (latin1.decode(reader.range(0, magic.length)) != magic) {
    throw FormatException('$name is not a static archive');
  }
  final objects = <Uint8List>[];
  var offset = magic.length;
  while (offset < reader.length) {
    final size = _number(reader, offset + 48, 10, radix: 10);
    final contents = reader.range(offset + headerSize, size);
    if (isElf(contents)) objects.add(contents);
    offset += headerSize + size + size % 2;
  }
  return objects;
}

bool isElf(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x7f &&
    bytes[1] == 0x45 &&
    bytes[2] == 0x4c &&
    bytes[3] == 0x46;

String _field(ByteReader reader, int offset, int length) =>
    latin1.decode(reader.range(offset, length)).split('\x00').first.trim();

int _number(ByteReader reader, int offset, int length, {required int radix}) {
  final value = int.tryParse(_field(reader, offset, length), radix: radix);
  if (value == null || value < 0) throw reader.truncated(offset);
  return value;
}
