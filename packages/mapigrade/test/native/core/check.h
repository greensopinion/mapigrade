// The CHECK macro and the test registry of core_tests (design D309 of the
// extract-core-units change).
#pragma once

#include <cstdio>
#include <vector>

namespace core_test {

inline int failures = 0;

struct Test {
  const char* name;
  void (*run)();
};

// In registration order: within a file, the order of the tests in the file.
inline std::vector<Test>& Tests() {
  static std::vector<Test> tests;
  return tests;
}

struct Registration {
  Registration(const char* name, void (*run)()) { Tests().push_back({name, run}); }
};

}  // namespace core_test

#define CHECK(condition)                                                 \
  do {                                                                   \
    if (!(condition)) {                                                  \
      std::fprintf(stderr, "%s:%d: CHECK failed: %s\n", __FILE__,        \
                   __LINE__, #condition);                                \
      ++core_test::failures;                                             \
    }                                                                    \
  } while (false)

// Defines the test `name` and adds it to core_test::Tests().
#define TEST(name)                                                       \
  void name();                                                           \
  const core_test::Registration name##_registration(#name, name);        \
  void name()
