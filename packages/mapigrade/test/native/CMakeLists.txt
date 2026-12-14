# Unit tests of the native core.
#   cmake -S test/native -B build/native-tests && cmake --build build/native-tests
#   ctest --test-dir build/native-tests --output-on-failure
#
# core_tests covers the header-only units in src/core/. map_texture_tests runs
# MapTexture on the real MapLibre Native FFI with headless Metal targets, and
# ffi_headless_test checks that the FFI renders headless (design D187 of the
# adopt-ffi-core-executor change). Both link against the macOS slice of the
# FFI framework from a local build (scripts/build_maplibre_ffi.sh), or else
# from the pinned release, which scripts/fetch_ffi_release.sh unpacks.
cmake_minimum_required(VERSION 3.20)
project(map_texture_core_tests CXX OBJCXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_OSX_ARCHITECTURES arm64)

set(CORE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/../../src/core)

set(FFI_REPO_ROOT ${CMAKE_CURRENT_SOURCE_DIR}/../../../..)
# scripts/fetch_ffi_release.sh unpacks the pinned FFI into a directory named
# after the release's version, or for a hosted pin after its tag.
function(read_lock key out)
  file(STRINGS ${CMAKE_CURRENT_SOURCE_DIR}/../../maplibre_ffi.lock line
       REGEX "^${key}=")
  string(REPLACE "${key}=" "" value "${line}")
  set(${out} "${value}" PARENT_SCOPE)
endfunction()
read_lock(MAPLIBRE_FFI_PIN FFI_PIN)
if(FFI_PIN STREQUAL "hosted")
  read_lock(MAPLIBRE_FFI_HOSTED_TAG FFI_RELEASE_NAME)
else()
  read_lock(MAPLIBRE_FFI_VERSION FFI_RELEASE_NAME)
endif()
if(EXISTS ${FFI_REPO_ROOT}/third_party/maplibre-native-ffi/MaplibreNativeC.xcframework)
  set(FFI_XCFRAMEWORK_DEFAULT ${FFI_REPO_ROOT}/third_party/maplibre-native-ffi/MaplibreNativeC.xcframework)
else()
  set(FFI_XCFRAMEWORK_DEFAULT
      ${FFI_REPO_ROOT}/third_party/maplibre-native-ffi-release/${FFI_RELEASE_NAME}/MaplibreNativeC.xcframework)
endif()
set(FFI_XCFRAMEWORK ${FFI_XCFRAMEWORK_DEFAULT} CACHE PATH
    "MaplibreNativeC.xcframework that the tests link against")
if(NOT EXISTS ${FFI_XCFRAMEWORK})
  message(FATAL_ERROR "No MapLibre Native FFI framework at ${FFI_XCFRAMEWORK}; "
                      "run scripts/build_maplibre_ffi.sh, or scripts/fetch_ffi_release.sh")
endif()
# A local build without the macos-x64 preset has a macos-arm64 slice; other
# builds a universal macos-arm64_x86_64 slice.
if(EXISTS ${FFI_XCFRAMEWORK}/macos-arm64)
  set(FFI_FRAMEWORK_DIR ${FFI_XCFRAMEWORK}/macos-arm64)
else()
  set(FFI_FRAMEWORK_DIR ${FFI_XCFRAMEWORK}/macos-arm64_x86_64)
endif()

# core_tests compiles with the FFI's headers and doesn't link the FFI; it
# defines the few FFI functions that its units call (design D311 of the
# extract-core-units change).
add_executable(core_tests
  core/main.cpp
  core/abi_conversion_test.cpp
  core/command_queue_test.cpp
  core/buffer_state_test.cpp
  core/render_gate_test.cpp
  core/projection_test.cpp
  core/overlay_test.cpp
  core/overlay_state_test.cpp
  core/feature_state_test.cpp
  core/feature_state_fence_test.cpp
  core/event_trace_test.cpp
  core/frame_demand_test.cpp
  core/frame_ground_test.cpp
  core/frame_stats_test.cpp
  core/map_registry_test.cpp
  core/image_slots_test.cpp
  core/url_pattern_test.cpp
  core/window_swap_test.cpp
  core/fake_projection.cpp)
target_include_directories(core_tests PRIVATE ${CORE_DIR})
target_compile_definitions(core_tests PRIVATE
  URL_PATTERN_CASES="${CMAKE_CURRENT_SOURCE_DIR}/../url_pattern_cases.txt")
target_compile_options(core_tests PRIVATE -Wall -Wextra -Werror
                       -F${FFI_FRAMEWORK_DIR})

# scripts/native_coverage.sh builds with this option and reads the coverage of
# the header-only units in src/core/.
option(MAPIGRADE_COVERAGE "Build core_tests with source-based coverage" OFF)
if(MAPIGRADE_COVERAGE)
  target_compile_options(core_tests PRIVATE -fprofile-instr-generate
                         -fcoverage-mapping)
  target_link_options(core_tests PRIVATE -fprofile-instr-generate)
endif()

# Compiles and links `target` against the FFI framework and Metal.
function(use_ffi target)
  target_compile_options(${target} PRIVATE -F${FFI_FRAMEWORK_DIR})
  target_link_options(${target} PRIVATE -F${FFI_FRAMEWORK_DIR}
                      -Wl,-rpath,${FFI_FRAMEWORK_DIR})
  target_link_libraries(${target} PRIVATE "-framework MaplibreNativeC"
                        "-framework Metal" "-framework Foundation")
endfunction()

add_executable(map_texture_tests
  map_texture_tests.mm
  ffi_wrappers.mm
  ${CORE_DIR}/map_texture.cpp
  ${CORE_DIR}/map_texture_api.cpp)
target_include_directories(map_texture_tests PRIVATE ${CORE_DIR})
target_compile_options(map_texture_tests PRIVATE -Wall -Wextra -Werror
                       -Wno-unused-parameter -Wno-missing-field-initializers)
set_source_files_properties(map_texture_tests.mm ffi_wrappers.mm PROPERTIES
                            COMPILE_OPTIONS "-fobjc-arc")
# The core's calls to the functions in ffi_redirect.h go to ffi_wrappers.mm.
set_source_files_properties(${CORE_DIR}/map_texture.cpp
                            ${CORE_DIR}/map_texture_api.cpp PROPERTIES
                            COMPILE_OPTIONS "-include;${CMAKE_CURRENT_SOURCE_DIR}/ffi_redirect.h")
use_ffi(map_texture_tests)
target_link_libraries(map_texture_tests PRIVATE "-framework ImageIO"
                      "-framework CoreGraphics")

add_executable(ffi_headless_test ffi_headless_test.mm)
target_compile_options(ffi_headless_test PRIVATE -fobjc-arc -Wall -Wextra -Werror)
use_ffi(ffi_headless_test)

enable_testing()
add_test(NAME core_tests COMMAND core_tests)
add_test(NAME map_texture_tests COMMAND map_texture_tests)
add_test(NAME ffi_headless_test COMMAND ffi_headless_test)
