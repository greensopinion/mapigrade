import 'dart:convert';

enum _Kind { literal, one, segment, any }

/// Whether [pattern] matches all of [url], byte by byte in UTF-8: `*` matches
/// any bytes except `/`, `**` any bytes, `?` one byte except `/`, and `\`
/// makes the next byte literal.
///
/// The time is at most proportional to the product of both lengths.
/// `src/core/url_pattern.h` has the same function, and
/// `test/url_pattern_cases.txt` tests both.
bool matchesUrlPattern(String pattern, String url) {
  const star = 0x2a, question = 0x3f, backslash = 0x5c, slash = 0x2f;
  final bytes = utf8.encode(pattern);
  final tokens = <(_Kind, int)>[];
  for (var i = 0; i < bytes.length; i++) {
    if (bytes[i] == star) {
      final start = i;
      while (i + 1 < bytes.length && bytes[i + 1] == star) {
        i++;
      }
      tokens.add((i == start ? _Kind.segment : _Kind.any, 0));
    } else if (bytes[i] == question) {
      tokens.add((_Kind.one, 0));
    } else {
      if (bytes[i] == backslash && i + 1 < bytes.length) i++;
      tokens.add((_Kind.literal, bytes[i]));
    }
  }

  // matched[i]: the first i tokens match the bytes read so far.
  final matched = List.filled(tokens.length + 1, false);
  matched[0] = true;
  void skipEmptyWildcards() {
    for (final (i, (kind, _)) in tokens.indexed) {
      if ((kind == _Kind.segment || kind == _Kind.any) && matched[i]) {
        matched[i + 1] = true;
      }
    }
  }

  skipEmptyWildcards();
  for (final byte in utf8.encode(url)) {
    for (var i = tokens.length; i > 0; i--) {
      final (kind, literal) = tokens[i - 1];
      switch (kind) {
        case _Kind.literal:
          matched[i] = matched[i - 1] && byte == literal;
        case _Kind.one:
          matched[i] = matched[i - 1] && byte != slash;
        case _Kind.segment:
          matched[i] = matched[i] && byte != slash;
        case _Kind.any:
          break;
      }
    }
    matched[0] = false;
    skipEmptyWildcards();
  }
  return matched[tokens.length];
}
