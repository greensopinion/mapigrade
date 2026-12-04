// Runs every test that a TEST in a core/*_test.cpp file registered.
#include <cstdio>
#include <cstdlib>

#include "check.h"

int main() {
  for (const core_test::Test& test : core_test::Tests()) {
    int before = core_test::failures;
    test.run();
    std::printf("%s %s\n", core_test::failures == before ? "PASS" : "FAIL",
                test.name);
  }
  std::printf("%d failure(s)\n", core_test::failures);
  return core_test::failures == 0 ? EXIT_SUCCESS : EXIT_FAILURE;
}
