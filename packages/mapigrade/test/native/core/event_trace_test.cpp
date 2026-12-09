// Tests of event_trace.h.
#include <string>

#include "check.h"
#include "event_trace.h"

using map_texture::EventTrace;

namespace {

bool EndsWith(const std::string& text, const std::string& end) {
  return text.size() >= end.size() &&
         text.compare(text.size() - end.size(), end.size(), end) == 0;
}

TEST(EventTraceRecordsOnlyWhileEnabled) {
  EventTrace& trace = map_texture::Events();
  trace.Add("before");
  CHECK(!trace.enabled());
  CHECK(trace.Read().empty());
  trace.SetEnabled(true);
  CHECK(trace.enabled());
  trace.Add("first");
  trace.Add("second");
  std::string text = trace.Read();
  size_t line = text.find('\n');
  CHECK(line != std::string::npos);
  CHECK(EndsWith(text.substr(0, line), " first"));
  CHECK(EndsWith(text, " second"));
  trace.SetEnabled(false);
  CHECK(trace.Read().empty());
}

TEST(EventTraceKeepsTheLastEvents) {
  EventTrace trace;
  trace.SetEnabled(true);
  for (size_t i = 0; i <= EventTrace::kMaxEvents; ++i) {
    trace.Add("event " + std::to_string(i));
  }
  std::string text = trace.Read();
  CHECK(EndsWith(text.substr(0, text.find('\n')), " event 1"));
  CHECK(EndsWith(text, " event " + std::to_string(EventTrace::kMaxEvents)));
}

}  // namespace
