// Designs D80 and D82 of the http-headers-and-assets change, D349 of the
// api-conventions change.
import 'package:mapigrade/src/http_header_rule.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('rules are equal by URL and headers', () {
    final rule = HttpHeaderRule(
      url: 'https://tiles.example.com/**',
      headers: {'X-Access-Key': 'k1', 'X-Other': 'o'},
    );
    final same = HttpHeaderRule(
      url: 'https://tiles.example.com/**',
      headers: {'X-Other': 'o', 'X-Access-Key': 'k1'},
    );
    expect(rule, same);
    expect(rule.hashCode, same.hashCode);
    expect(
      rule,
      isNot(
        HttpHeaderRule(
          url: 'https://tiles.example.com/v2/**',
          headers: {'X-Access-Key': 'k1', 'X-Other': 'o'},
        ),
      ),
    );
    expect(
      rule,
      isNot(
        HttpHeaderRule(
          url: 'https://tiles.example.com/**',
          headers: {'X-Access-Key': 'k2', 'X-Other': 'o'},
        ),
      ),
    );
    expect(
      rule,
      isNot(
        HttpHeaderRule(
          url: 'https://tiles.example.com/**',
          headers: {'X-Access-Key': 'k1'},
        ),
      ),
    );
  });

  test('a rule keeps a copy of the headers', () {
    final headers = {'X-Access-Key': 'k1'};
    final rule = HttpHeaderRule(url: 'https://a/**', headers: headers);
    headers['X-Access-Key'] = 'k2';
    expect(rule.headers, {'X-Access-Key': 'k1'});
  });

  Matcher argumentError(Matcher message) => throwsA(
    isA<ArgumentError>()
        .having((e) => e.name, 'name', 'headers')
        .having((e) => e.message.toString(), 'message', message),
  );

  test('an invalid header name throws', () {
    expect(
      () => HttpHeaderRule(url: 'https://a/**', headers: {'X(Key)': 'k'}),
      argumentError(contains('X(Key)')),
    );
    expect(
      () => HttpHeaderRule(url: 'https://a/**', headers: {'': 'k'}),
      argumentError(anything),
    );
  });

  test('a header name with a space throws', () {
    expect(
      () => HttpHeaderRule(url: 'https://a/**', headers: {'X Key': 'k'}),
      argumentError(contains('X Key')),
    );
  });

  test('a managed header name throws without the value', () {
    for (final name in [
      'Accept-Encoding',
      'Connection',
      'Content-Length',
      'Host',
      'If-Modified-Since',
      'If-None-Match',
      'Keep-Alive',
      'Proxy-Authorization',
      'Proxy-Connection',
      'Range',
      'TE',
      'Trailer',
      'TRANSFER-ENCODING',
      'upgrade',
    ]) {
      expect(
        () => HttpHeaderRule(url: 'https://a/**', headers: {name: 'secret'}),
        argumentError(allOf(contains(name), isNot(contains('secret')))),
      );
    }
  });

  test('User-Agent passes in any letter case', () {
    for (final name in ['User-Agent', 'user-agent', 'USER-AGENT']) {
      final rule = HttpHeaderRule(
        url: 'https://a/**',
        headers: {name: 'TilesClient/2.0'},
      );
      expect(rule.headers, {name: 'TilesClient/2.0'});
    }
  });

  test('a value with a line feed throws without the value', () {
    expect(
      () => HttpHeaderRule(
        url: 'https://a/**',
        headers: {'X-Access-Key': 'secret\nInjected: 1'},
      ),
      argumentError(allOf(contains('X-Access-Key'), isNot(contains('secret')))),
    );
  });

  test('a value with a horizontal tab passes', () {
    final rule = HttpHeaderRule(
      url: 'https://a/**',
      headers: {"X-Token!#\$%&'*+-.^_`|~9": 'a\tb'},
    );
    expect(rule.headers.values.single, 'a\tb');
  });
}
