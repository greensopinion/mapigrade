import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/symbols/function_matching.dart';

List<String?> match(
  List<List<int>> library,
  List<(String, List<int>)> archive, {
  Map<String, Set<int>> relocated = const {},
  Map<int, String> exports = const {},
}) => matchFunctions(
  [
    for (final (i, code) in library.indexed)
      LibraryFunction(address: i * 100, code: Uint32List.fromList(code)),
  ],
  [
    for (final (name, code) in archive)
      ArchiveFunction(
        name: name,
        code: Uint32List.fromList(code),
        relocated: relocated[name] ?? const {},
      ),
  ],
  exports: exports,
);

void main() {
  test('names a function whose code matches one function', () {
    expect(
      match(
        [
          [1, 2],
          [3, 4],
        ],
        [
          ('a', [1, 2]),
          ('longer', [1, 2, 3]),
          ('other', [1, 5]),
        ],
      ),
      ['a', null],
    );
  });

  test('ignores only the instructions that have a relocation', () {
    final archive = [
      ('a', [1, 0, 3]),
    ];
    const relocated = {
      'a': {1},
    };
    expect(
      match(
        [
          [1, 99, 3],
        ],
        archive,
        relocated: relocated,
      ),
      ['a'],
    );
    expect(
      match(
        [
          [1, 99, 4],
        ],
        archive,
        relocated: relocated,
      ),
      [null],
    );
  });

  test('names functions with the same code that the order identifies', () {
    expect(
      match(
        [
          [7],
          [1],
          [7],
          [2],
          [7],
        ],
        [
          ('x', [7]),
          ('a', [1]),
          ('y', [7]),
          ('b', [2]),
          ('z', [7]),
        ],
      ),
      ['x', 'a', 'y', 'b', 'z'],
    );
  });

  test('gives no name to functions that the order does not identify', () {
    expect(
      match(
        [
          [1],
          [7],
          [2],
        ],
        [
          ('a', [1]),
          ('x', [7]),
          ('y', [7]),
          ('b', [2]),
        ],
      ),
      ['a', null, 'b'],
    );
  });

  test('gives no name when the order excludes every match', () {
    expect(
      match(
        [
          [1],
          [7],
          [2],
        ],
        [
          ('x', [7]),
          ('a', [1]),
          ('b', [2]),
          ('y', [7]),
        ],
      ),
      ['a', null, 'b'],
    );
  });

  test('names a function whose matches have the same name', () {
    expect(
      match(
        [
          [7],
        ],
        [
          ('x', [7]),
          ('x', [7]),
        ],
      ),
      ['x'],
    );
  });

  test('an anchor out of order keeps its name and is no position', () {
    expect(
      match(
        [
          [9],
          [1],
          [7],
          [2],
          [3],
        ],
        [
          ('a', [1]),
          ('x', [7]),
          ('b', [2]),
          ('y', [7]),
          ('c', [3]),
          ('moved', [9]),
        ],
      ),
      ['moved', 'a', 'x', 'b', 'c'],
    );
  });

  test('gives an exported function its exported name', () {
    expect(
      match(
        [
          [7],
          [7],
        ],
        [
          ('x', [7]),
          ('y', [7]),
        ],
        exports: {100: 'mln_y'},
      ),
      [null, 'mln_y'],
    );
  });
}
