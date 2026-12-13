// ignore_for_file: public_member_api_docs
import 'dart:convert';
import 'dart:typed_data';

/// Reads little-endian values of a file, and throws a [FormatException] that
/// names the file for a read beyond its end.
final class ByteReader {
  ByteReader(this.bytes, this.name) : _data = ByteData.sublistView(bytes);

  final Uint8List bytes;

  /// The file's name in messages.
  final String name;

  final ByteData _data;

  int get length => bytes.length;

  int uint8(int offset) => _data.getUint8(_checked(offset, 1));

  int uint16(int offset) => _data.getUint16(_checked(offset, 2), Endian.little);

  int uint32(int offset) => _data.getUint32(_checked(offset, 4), Endian.little);

  int int32(int offset) => _data.getInt32(_checked(offset, 4), Endian.little);

  int uint64(int offset) => _data.getUint64(_checked(offset, 8), Endian.little);

  Uint8List range(int offset, int length) {
    _checked(offset, length);
    return Uint8List.sublistView(bytes, offset, offset + length);
  }

  /// The string at [offset], which ends before the next zero byte.
  String string(int offset) {
    _checked(offset, 1);
    final end = bytes.indexOf(0, offset);
    if (end < 0) throw truncated(length);
    return latin1.decode(Uint8List.sublistView(bytes, offset, end));
  }

  FormatException truncated(int offset) =>
      FormatException('$name is truncated or damaged at offset $offset');

  int _checked(int offset, int count) {
    if (offset < 0 || count < 0 || offset > length - count) {
      throw truncated(offset);
    }
    return offset;
  }
}
