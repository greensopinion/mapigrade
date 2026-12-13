// ignore_for_file: public_member_api_docs
import 'dart:typed_data';

import 'elf.dart';
import 'eh_frame.dart';

/// A function of the stripped library.
final class LibraryFunction {
  LibraryFunction({required this.address, required this.code});

  final int address;

  /// The function's 4-byte instructions.
  final Uint32List code;

  int get size => code.length * 4;
}

/// A function of the static archive.
final class ArchiveFunction {
  ArchiveFunction({
    required this.name,
    required this.code,
    this.relocated = const {},
  });

  final String name;

  /// The function's 4-byte instructions.
  final Uint32List code;

  /// The indexes in [code] of the instructions that the linker can change.
  final Set<int> relocated;

  bool hasCodeOf(LibraryFunction function) {
    final other = function.code;
    if (other.length != code.length) return false;
    for (var i = 0; i < code.length; i++) {
      if (other[i] != code[i] && !relocated.contains(i)) return false;
    }
    return true;
  }
}

List<LibraryFunction> readLibraryFunctions(ElfFile library) => [
  for (final range in readFunctionRanges(library))
    LibraryFunction(
      address: range.address,
      code: library.instructions(library.offsetOf(range.address), range.size),
    ),
];

/// The functions of [object] in the order in which the linker places them.
List<ArchiveFunction> readArchiveFunctions(ElfFile object) {
  final relocated = object.relocatedOffsets();
  final symbols =
      object
          .definedSymbols(ElfSection.symbolTable)
          .where((s) => s.type == ElfFile.functionType && s.size > 0)
          .toList()
        ..sort((a, b) {
          final order = a.section.compareTo(b.section);
          return order != 0 ? order : a.value.compareTo(b.value);
        });
  return [
    for (final symbol in symbols)
      ArchiveFunction(
        name: symbol.name,
        code: object.instructions(
          object.section(symbol.section).offset + symbol.value,
          symbol.size,
        ),
        relocated: {
          if (relocated[symbol.section] case final offsets?)
            for (var i = 0; i < symbol.size ~/ 4; i++)
              if (offsets.contains(symbol.value + i * 4)) i,
        },
      ),
  ];
}

/// The name of each of [library]'s functions, or null for a function that the
/// code and the order of the functions don't identify (design D498 of the
/// name-android-ffi-frames change).
///
/// Both lists are in the linker's order. [exports] has the names of exported
/// functions by address.
List<String?> matchFunctions(
  List<LibraryFunction> library,
  List<ArchiveFunction> archive, {
  Map<int, String> exports = const {},
}) {
  final archiveBySize = <int, List<int>>{};
  for (final (i, function) in archive.indexed) {
    (archiveBySize[function.code.length] ??= []).add(i);
  }
  final matches = [
    for (final function in library)
      [
        for (final i in archiveBySize[function.code.length] ?? const <int>[])
          if (archive[i].hasCodeOf(function)) i,
      ],
  ];
  final anchors = _longestAscending([
    for (final (i, candidates) in matches.indexed)
      if (candidates.length == 1) (index: i, position: candidates.single),
  ]);

  final names = <String?>[];
  var nextAnchor = 0;
  for (final (i, candidates) in matches.indexed) {
    while (nextAnchor < anchors.length && anchors[nextAnchor].index < i) {
      nextAnchor++;
    }
    final after = nextAnchor == 0 ? -1 : anchors[nextAnchor - 1].position;
    final before = nextAnchor == anchors.length
        ? archive.length
        : anchors[nextAnchor].position;
    final possible = candidates.length == 1
        ? candidates
        : candidates.where((c) => c > after && c < before);
    final possibleNames = {for (final c in possible) archive[c].name};
    names.add(
      exports[library[i].address] ??
          (possibleNames.length == 1 ? possibleNames.single : null),
    );
  }
  return names;
}

typedef _Anchor = ({int index, int position});

/// The longest subsequence of [anchors] with ascending positions.
List<_Anchor> _longestAscending(List<_Anchor> anchors) {
  // ends[n] is the index of the anchor with the lowest position that ends an
  // ascending subsequence of n + 1 anchors.
  final ends = <int>[];
  final previous = List<int?>.filled(anchors.length, null);
  for (final (i, anchor) in anchors.indexed) {
    var low = 0;
    var high = ends.length;
    while (low < high) {
      final middle = (low + high) ~/ 2;
      if (anchors[ends[middle]].position < anchor.position) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low > 0) previous[i] = ends[low - 1];
    low == ends.length ? ends.add(i) : ends[low] = i;
  }
  final result = <_Anchor>[];
  for (int? i = ends.lastOrNull; i != null; i = previous[i]) {
    result.add(anchors[i]);
  }
  return result.reversed.toList();
}
