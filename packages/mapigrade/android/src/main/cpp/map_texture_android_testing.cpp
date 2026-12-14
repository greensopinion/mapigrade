#include <cstdint>

#include "map_texture_api.h"

extern "C" {

void map_texture_hide_for_testing(int32_t) {}

int32_t map_texture_memory_census_for_testing(int64_t*, int64_t*) {
  return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
}

void map_texture_background_census_for_testing(int64_t) {}

char* map_texture_memory_census_breakdown_for_testing(void) { return nullptr; }

char* map_texture_background_census_breakdown_for_testing(void) {
  return nullptr;
}

int32_t map_texture_background_census_result_for_testing(int64_t*, int64_t*) {
  return MAP_TEXTURE_ERROR_INVALID_ARGUMENT;
}

// The plugin owns no display buffers on Android.
int32_t map_texture_released_buffers_alive_for_testing(int64_t* out_bytes) {
  if (out_bytes != nullptr) *out_bytes = 0;
  return 0;
}

int32_t map_texture_released_buffers_for_testing(int32_t reset) { return 0; }

void map_texture_set_texture_read_delay_for_testing(int64_t) {}

int32_t map_texture_texture_registrations_for_testing(void) { return 0; }

}  // extern "C"
