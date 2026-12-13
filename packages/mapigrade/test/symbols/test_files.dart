// Small ELF, ar and tar files for the tests of lib/src/symbols/.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

const textAddress = 0x2000;

typedef TestFunction = ({String name, List<int> code, Set<int> relocated});

TestFunction function(
  String name,
  List<int> code, {
  Set<int> relocated = const {},
}) => (name: name, code: code, relocated: relocated);

Uint8List words(List<int> values) {
  final data = ByteData(values.length * 4);
  for (final (i, value) in values.indexed) {
    data.setUint32(i * 4, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

Uint8List _int64s(List<int> values) {
  final data = ByteData(values.length * 8);
  for (final (i, value) in values.indexed) {
    data.setUint64(i * 8, value, Endian.little);
  }
  return data.buffer.asUint8List();
}

final class _Section {
  _Section(
    this.name,
    this.type,
    this.bytes, {
    this.flags = 0,
    this.address = 0,
    this.link = 0,
    this.info = 0,
  });

  final String name;
  final int type;
  final Uint8List bytes;
  final int flags;

  /// Also the section's file offset, if it isn't 0.
  final int address;
  final int link;
  final int info;
}

final class _Strings {
  final BytesBuilder _bytes = BytesBuilder()..addByte(0);

  int add(String value) {
    final offset = _bytes.length;
    _bytes
      ..add(latin1.encode(value))
      ..addByte(0);
    return offset;
  }

  Uint8List get bytes => _bytes.toBytes();
}

Uint8List _symbol(int name, int info, int section, int value, int size) =>
    Uint8List.fromList([
      ...words([name]),
      info,
      0,
      section & 0xff,
      section >> 8,
      ..._int64s([value, size]),
    ]);

Uint8List _elf(
  List<_Section> sections, {
  required int type,
  required int machine,
  int loadedSize = 0,
  bool extendedIndexes = false,
}) {
  final names = _Strings();
  final nameOffsets = [for (final s in sections) names.add(s.name)];
  final namesName = names.add('.shstrtab');
  final all = [...sections, _Section('.shstrtab', 3, names.bytes)];
  nameOffsets.add(namesName);

  final file = BytesBuilder()..add(Uint8List(64));
  if (loadedSize > 0) {
    file
      ..add(words([1, 5]))
      ..add(_int64s([0, 0, 0, loadedSize, loadedSize, 0x1000]));
  }
  void padTo(int offset) => file.add(Uint8List(offset - file.length));
  final headers = BytesBuilder();
  headers
    ..add(Uint8List(32))
    ..add(_int64s([extendedIndexes ? all.length + 1 : 0]))
    ..add(words([extendedIndexes ? all.length : 0, 0]))
    ..add(Uint8List(16));
  for (final (i, section) in all.indexed) {
    padTo(section.address != 0 ? section.address : (file.length + 7) & ~7);
    headers
      ..add(words([nameOffsets[i], section.type]))
      ..add(
        _int64s([
          section.flags,
          section.address,
          file.length,
          section.bytes.length,
        ]),
      )
      ..add(words([section.link, section.info]))
      ..add(_int64s([8, 0]));
    file.add(section.bytes);
  }
  padTo((file.length + 7) & ~7);
  final tableOffset = file.length;
  file.add(headers.toBytes());

  final bytes = file.toBytes();
  bytes.setAll(0, [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]);
  ByteData.sublistView(bytes)
    ..setUint16(16, type, Endian.little)
    ..setUint16(18, machine, Endian.little)
    ..setUint64(32, loadedSize > 0 ? 64 : 0, Endian.little)
    ..setUint64(40, tableOffset, Endian.little)
    ..setUint16(54, 56, Endian.little)
    ..setUint16(56, loadedSize > 0 ? 1 : 0, Endian.little)
    ..setUint16(58, 64, Endian.little)
    ..setUint16(60, extendedIndexes ? 0 : all.length + 1, Endian.little)
    ..setUint16(62, extendedIndexes ? 0xffff : all.length, Endian.little);
  return bytes;
}

/// A stripped shared library with the functions [codes] from [textAddress],
/// of which [exports] names some by index.
Uint8List buildLibrary(
  List<List<int>> codes, {
  Map<int, String> exports = const {},
  int machine = 183,
  int pointerEncoding = 0x1b,
}) {
  const symbolsAddress = 0x200;
  const stringsAddress = 0x600;
  const headerAddress = 0x800;
  const framesAddress = 0x1000;

  final frames = BytesBuilder()
    ..add(words([28, 0]))
    ..add([1, ...latin1.encode('zPLR'), 0, 1, 0x78, 30, 7])
    ..add([0x1b, 0, 0, 0, 0, 0x1b, pointerEncoding])
    ..add(Uint8List(7));
  final table = <int>[];
  final symbols = BytesBuilder()..add(Uint8List(24));
  final strings = _Strings();
  var address = textAddress;
  for (final (i, code) in codes.indexed) {
    final frame = frames.length;
    frames
      ..add(
        words([
          20,
          frame + 4,
          address - (framesAddress + frame + 8),
          code.length * 4,
        ]),
      )
      ..add([4, 0, 0, 0, 0, 0, 0, 0]);
    table.addAll([
      address - headerAddress,
      framesAddress + frame - headerAddress,
    ]);
    if (exports[i] case final name?) {
      symbols.add(
        _symbol(strings.add(name), 0x12, 5, address, code.length * 4),
      );
    }
    address += code.length * 4;
  }
  return _elf(
    [
      _Section(
        '.dynsym',
        11,
        symbols.toBytes(),
        flags: 2,
        address: symbolsAddress,
        link: 2,
      ),
      _Section('.dynstr', 3, strings.bytes, flags: 2, address: stringsAddress),
      _Section(
        '.eh_frame_hdr',
        1,
        Uint8List.fromList([
          ...[1, 0x1b, 3, 0x3b],
          ...words([framesAddress - headerAddress - 4, codes.length, ...table]),
        ]),
        flags: 2,
        address: headerAddress,
      ),
      _Section(
        '.eh_frame',
        1,
        frames.toBytes(),
        flags: 2,
        address: framesAddress,
      ),
      _Section(
        '.text',
        1,
        words([for (final code in codes) ...code]),
        flags: 6,
        address: textAddress,
      ),
    ],
    type: 3,
    machine: machine,
    loadedSize: address,
  );
}

/// A copy of the ELF file [bytes] with its section header table 8 bytes later.
Uint8List withMovedSectionTable(Uint8List bytes) {
  const offsetField = 40;
  final table = ByteData.sublistView(bytes)
      .getUint64(offsetField, Endian.little);
  final moved = Uint8List.fromList([
    ...bytes.sublist(0, table),
    ...Uint8List(8),
    ...bytes.sublist(table),
  ]);
  ByteData.sublistView(moved).setUint64(offsetField, table + 8, Endian.little);
  return moved;
}

/// A relocatable object with a section for each of [functions].
Uint8List buildObject(
  List<TestFunction> functions, {
  bool extendedIndexes = false,
}) {
  final strings = _Strings();
  final symbols = BytesBuilder()..add(Uint8List(24));
  final indexes = [0];
  final symbolTable = functions.length * 2 + 1;
  final sections = <_Section>[];
  for (final (i, function) in functions.indexed) {
    final index = i * 2 + 1;
    sections
      ..add(
        _Section('.text.${function.name}', 1, words(function.code), flags: 6),
      )
      ..add(
        _Section(
          '.rela.text.${function.name}',
          4,
          _int64s([
            for (final word in function.relocated) ...[word * 4, 0, 0],
          ]),
          link: symbolTable,
          info: index,
        ),
      );
    symbols.add(
      _symbol(
        strings.add(function.name),
        2,
        extendedIndexes ? 0xffff : index,
        0,
        function.code.length * 4,
      ),
    );
    indexes.add(index);
  }
  sections
    ..add(_Section('.symtab', 2, symbols.toBytes(), link: symbolTable + 1))
    ..add(_Section('.strtab', 3, strings.bytes));
  if (extendedIndexes) {
    sections.add(
      _Section('.symtab_shndx', 18, words(indexes), link: symbolTable),
    );
  }
  return _elf(
    sections,
    type: 1,
    machine: 183,
    extendedIndexes: extendedIndexes,
  );
}

/// A static archive with a table of long names, and [objects].
Uint8List buildAr(List<Uint8List> objects) {
  final bytes = BytesBuilder()..add(latin1.encode('!<arch>\n'));
  void add(String name, Uint8List contents) {
    final header =
        '${name.padRight(16)}${'0'.padRight(12)}${'0'.padRight(6)}'
        '${'0'.padRight(6)}${'644'.padRight(8)}'
        '${'${contents.length}'.padRight(10)}`\n';
    bytes
      ..add(latin1.encode(header))
      ..add(contents)
      ..add(Uint8List(contents.length % 2));
  }

  add('//', latin1.encode('a-long-object-name.o/'));
  for (final object in objects) {
    add('/0', object);
  }
  return bytes.toBytes();
}

Uint8List buildTar(Map<String, Uint8List> files) {
  final bytes = BytesBuilder();
  void add(String path, Uint8List contents, String type) {
    bytes
      ..add(
        Uint8List(512)
          ..setAll(0, latin1.encode(path))
          ..setAll(
            124,
            latin1.encode(contents.length.toRadixString(8).padLeft(11, '0')),
          )
          ..setAll(156, latin1.encode(type)),
      )
      ..add(contents)
      ..add(Uint8List(-contents.length % 512));
  }

  add('package/lib/', Uint8List(0), '5');
  files.forEach((path, contents) => add(path, contents, '0'));
  bytes.add(Uint8List(1024));
  return bytes.toBytes();
}

/// An FFI package; leaves out the static archive when it is null.
Uint8List buildPackage(Uint8List library, Uint8List? staticArchive) =>
    Uint8List.fromList(
      gzip.encode(
        buildTar({
          'package/lib/libmaplibre-native-c.so': library,
          'package/lib/libmaplibre-native-c.a': ?staticArchive,
          'package/share/maplibre-native-c/artifact.json': utf8.encode(
            '{"commit": "abc123"}',
          ),
        }),
      ),
    );
