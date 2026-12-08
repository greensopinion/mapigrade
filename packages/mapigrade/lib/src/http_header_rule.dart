/// HTTP headers that a map widget adds to requests whose URL matches
/// [url]. Each HTTP request that the map sends gets the headers of the first
/// rule whose [url] matches the request's complete URL, and no headers when no
/// rule matches. Requests that the map serves from its cache or from assets
/// don't get the headers.
///
/// [url] is a glob, compared with the URL byte for byte and case-sensitively,
/// after tile URL templates are filled in:
///
/// - `*` matches any characters except `/`, so `https://*.example.com/**`
///   matches `https://a.example.com/x` but not
///   `https://attacker.example/x.example.com/x`.
/// - `**` matches any characters.
/// - `?` matches one character except `/`.
/// - `\` makes the next character literal.
///
/// MapLibre or the platform HTTP client manages these headers, and a rule
/// can't set them: `Accept-Encoding`, `Connection`, `Content-Length`, `Host`,
/// `If-Modified-Since`, `If-None-Match`, `Keep-Alive`, `Proxy-Authorization`,
/// `Proxy-Connection`, `Range`, `TE`, `Trailer`, `Transfer-Encoding` and
/// `Upgrade`, compared case-insensitively.
///
/// A rule's `User-Agent` replaces the map's default `User-Agent` for the
/// requests that the rule matches. A request that the map sends after a
/// redirect to another origin (scheme, host and port) gets none of the rule's
/// headers, and has the default `User-Agent`.
final class HttpHeaderRule {
  /// A rule that keeps a copy of [headers].
  ///
  /// Throws an [ArgumentError] for a header whose name isn't a valid HTTP
  /// field name or is one of the names that MapLibre or the platform HTTP
  /// client manages, or whose value contains a control character other than
  /// horizontal tab. The message names the header and doesn't contain its
  /// value.
  HttpHeaderRule({required this.url, required Map<String, String> headers})
    : headers = Map.unmodifiable(headers) {
    _checkHeaders(this.headers);
  }

  /// The glob that a request URL must match.
  final String url;

  /// Header names and values.
  final Map<String, String> headers;

  @override
  bool operator ==(Object other) =>
      other is HttpHeaderRule &&
      other.url == url &&
      other.headers.length == headers.length &&
      headers.entries.every((e) => other.headers[e.key] == e.value);

  @override
  int get hashCode => Object.hash(
    url,
    Object.hashAllUnordered(
      headers.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() => 'HttpHeaderRule($url, ${headers.keys.toList()})';
}

const _managedNames = {
  'accept-encoding',
  'connection',
  'content-length',
  'host',
  'if-modified-since',
  'if-none-match',
  'keep-alive',
  'proxy-authorization',
  'proxy-connection',
  'range',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
};

// The messages omit the values, which can be secret.
void _checkHeaders(Map<String, String> headers) {
  for (final MapEntry(key: name, :value) in headers.entries) {
    if (name.isEmpty || !name.codeUnits.every(_isTokenChar)) {
      throw ArgumentError('invalid HTTP header name "$name"', 'headers');
    }
    if (_managedNames.contains(name.toLowerCase())) {
      throw ArgumentError(
        'HTTP header "$name" is managed by MapLibre or the platform HTTP '
            'client',
        'headers',
      );
    }
    if (value.codeUnits.any((c) => (c < 0x20 && c != 0x09) || c == 0x7f)) {
      throw ArgumentError(
        'the value of HTTP header "$name" contains a control character',
        'headers',
      );
    }
  }
}

bool _isTokenChar(int c) =>
    (c >= 0x30 && c <= 0x39) || // 0-9
    (c >= 0x41 && c <= 0x5a) || // A-Z
    (c >= 0x61 && c <= 0x7a) || // a-z
    "!#\$%&'*+-.^_`|~".codeUnits.contains(c);
