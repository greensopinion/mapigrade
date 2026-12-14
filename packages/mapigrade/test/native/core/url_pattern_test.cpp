#include "url_pattern.h"

#include <fstream>
#include <sstream>
#include <string>

#include "check.h"

TEST(UrlPatternsMatchTheSharedCases) {
  std::ifstream file(URL_PATTERN_CASES);
  CHECK(file.good());
  int cases = 0;
  std::string line;
  while (std::getline(file, line)) {
    if (line.empty() || line[0] == '#') continue;
    std::istringstream fields(line);
    std::string expected, pattern, url;
    fields >> expected >> pattern >> url;
    if (pattern == "\"\"") pattern.clear();
    if (url == "\"\"") url.clear();
    CHECK(expected == "yes" || expected == "no");
    bool matches = MatchesUrlPattern(pattern, url);
    if (matches != (expected == "yes")) {
      std::fprintf(stderr, "wrong result for: %s\n", line.c_str());
    }
    CHECK(matches == (expected == "yes"));
    ++cases;
  }
  CHECK(cases > 0);
}
