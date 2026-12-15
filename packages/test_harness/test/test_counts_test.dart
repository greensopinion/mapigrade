import 'package:flutter_test/flutter_test.dart';

import '../integration_test/test_counts.dart';

void main() {
  test('every test that ended ran', () {
    expect(testCountsFailure(ended: 3, ran: 3), isNull);
  });

  test('a test that ended without running fails the file', () {
    expect(
      testCountsFailure(ended: 3, ran: 2),
      '3 tests ended, but 2 of them ran; a setUp failed for 1',
    );
  });

  test('a file that ran no test fails', () {
    expect(testCountsFailure(ended: 3, ran: 0), contains('ran no test'));
    expect(testCountsFailure(ended: 0, ran: 0), contains('ran no test'));
  });
}
