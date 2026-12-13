import 'elf.dart';

/// The start address and the size in bytes of a function.
typedef FunctionRange = ({int address, int size});

/// The functions that `.eh_frame_hdr` and `.eh_frame` of [library] describe,
/// by ascending address.
///
/// Reads only the pointer encodings that linkers write for 64-bit Android
/// libraries, and throws a [FormatException] for others.
List<FunctionRange> readFunctionRanges(ElfFile library) {
  final reader = library.reader;
  final header = library.sectionNamed('.eh_frame_hdr');
  final offset = header.offset;
  const entrySize = 8;
  if (reader.uint8(offset) != 1 ||
      reader.uint8(offset + 1) != _relative4 ||
      reader.uint8(offset + 2) != _unsigned4 ||
      reader.uint8(offset + 3) != _headerRelative4) {
    throw FormatException('${reader.name} has an unsupported .eh_frame_hdr');
  }
  final count = reader.uint32(offset + 8);
  final table = offset + 12;
  reader.range(table, count * entrySize);
  final supportedCies = <int>{};
  final ranges = <FunctionRange>[];
  for (var i = 0; i < count; i++) {
    final entry = table + i * entrySize;
    final address = header.address + reader.int32(entry);
    final fde = library.offsetOf(header.address + reader.int32(entry + 4));
    final cie = fde + 4 - reader.uint32(fde + 4);
    if (supportedCies.add(cie)) _checkPointerEncoding(library, cie);
    final size = reader.uint32(fde + 12);
    if (size > 0) ranges.add((address: address, size: size));
  }
  return ranges..sort((a, b) => a.address.compareTo(b.address));
}

const _unsigned4 = 0x03;
const _relative4 = 0x1b;
const _headerRelative4 = 0x3b;

/// Checks that the frame descriptions of the common information entry at [cie]
/// have 4-byte addresses and sizes.
void _checkPointerEncoding(ElfFile library, int cie) {
  final reader = library.reader;
  final version = reader.uint8(cie + 8);
  final augmentation = reader.string(cie + 9);
  var offset = cie + 9 + augmentation.length + 1;
  void skipLeb128() {
    while (reader.uint8(offset++) & 0x80 != 0) {}
  }

  skipLeb128();
  skipLeb128();
  if (version == 1) {
    offset++;
  } else {
    skipLeb128();
  }
  if (augmentation.startsWith('z')) {
    skipLeb128();
    for (final letter in augmentation.substring(1).split('')) {
      switch (letter) {
        case 'R':
          if (reader.uint8(offset) == _relative4) return;
        case 'L':
          offset++;
          continue;
        case 'P':
          offset += 1 + _pointerSize(reader.uint8(offset));
          continue;
        case 'S' || 'B' || 'G':
          continue;
      }
      break;
    }
  }
  throw FormatException('${reader.name} has an unsupported .eh_frame');
}

int _pointerSize(int encoding) => switch (encoding & 0xf) {
  0x2 || 0xa => 2,
  0x3 || 0xb => 4,
  _ => 8,
};
