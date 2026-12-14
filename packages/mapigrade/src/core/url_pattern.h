// The URL patterns of HTTP header rules (design D488 of the
// adopt-ffi-0-202612-3 change).
#pragma once

#include <cstddef>
#include <string_view>
#include <vector>

// Whether `pattern` matches all of `url`, byte by byte: `*` matches any bytes
// except `/`, `**` any bytes, `?` one byte except `/`, and `\` makes the next
// byte literal. The time is at most proportional to the product of both
// lengths. lib/src/url_pattern.dart has the same function, and
// test/url_pattern_cases.txt tests both.
inline bool MatchesUrlPattern(std::string_view pattern, std::string_view url) {
  enum class Kind { kLiteral, kOne, kSegment, kAny };
  struct Token {
    Kind kind;
    char literal;
  };
  std::vector<Token> tokens;
  for (size_t i = 0; i < pattern.size(); ++i) {
    if (pattern[i] == '*') {
      size_t start = i;
      while (i + 1 < pattern.size() && pattern[i + 1] == '*') ++i;
      tokens.push_back({i == start ? Kind::kSegment : Kind::kAny, 0});
    } else if (pattern[i] == '?') {
      tokens.push_back({Kind::kOne, 0});
    } else {
      if (pattern[i] == '\\' && i + 1 < pattern.size()) ++i;
      tokens.push_back({Kind::kLiteral, pattern[i]});
    }
  }

  // matched[i]: the first i tokens match the bytes read so far.
  std::vector<bool> matched(tokens.size() + 1, false);
  matched[0] = true;
  auto skip_empty_wildcards = [&] {
    for (size_t i = 0; i < tokens.size(); ++i) {
      bool wildcard =
          tokens[i].kind == Kind::kSegment || tokens[i].kind == Kind::kAny;
      if (wildcard && matched[i]) matched[i + 1] = true;
    }
  };
  skip_empty_wildcards();
  for (char byte : url) {
    for (size_t i = tokens.size(); i > 0; --i) {
      const Token& token = tokens[i - 1];
      // kAny keeps matching.
      if (token.kind == Kind::kLiteral) {
        matched[i] = matched[i - 1] && byte == token.literal;
      } else if (token.kind == Kind::kOne) {
        matched[i] = matched[i - 1] && byte != '/';
      } else if (token.kind == Kind::kSegment) {
        matched[i] = matched[i] && byte != '/';
      }
    }
    matched[0] = false;
    skip_empty_wildcards();
  }
  return matched[tokens.size()];
}
