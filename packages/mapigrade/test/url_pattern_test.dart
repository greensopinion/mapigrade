import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/url_pattern.dart';

void main() {
  final cases = File('test/url_pattern_cases.txt')
      .readAsLinesSync()
      .where((line) => line.isNotEmpty && !line.startsWith('#'))
      .map((line) => line.split(' '))
      .toList();

  test('the table has cases', () => expect(cases, isNotEmpty));

  for (final line in cases) {
    test(line.join(' '), () {
      final [expected, pattern, url] = [
        for (final field in line) field == '""' ? '' : field,
      ];
      expect(expected, anyOf('yes', 'no'));
      expect(matchesUrlPattern(pattern, url), expected == 'yes');
    });
  }
}
