// Design D411 of the add-user-agent change.
import 'package:flutter_test/flutter_test.dart';
import 'package:mapigrade/src/default_user_agent.dart';

void main() {
  test('no value and a valid value pass', () {
    checkDefaultUserAgent(null);
    checkDefaultUserAgent('ExampleApp/1.2 (+https://example.com)');
    checkDefaultUserAgent('ExampleApp/1.2\t(tab)');
    checkDefaultUserAgent(' ~');
  });

  test('an invalid value throws an ArgumentError named defaultUserAgent', () {
    for (final value in [
      '',
      ' ',
      ' \t ',
      'Café/1.0',
      'ExampleApp/1.2\nInjected: 1',
      'ExampleApp/1.2\r',
      'ExampleApp\u007f',
      'ExampleApp\u0000',
    ]) {
      expect(
        () => checkDefaultUserAgent(value),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.name,
            'name',
            'defaultUserAgent',
          ),
        ),
        reason: Uri.encodeComponent(value),
      );
    }
  });
}
